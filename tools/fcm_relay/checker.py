"""Single paired device, one source metadata fetch at a time. No image downloads."""
from contextlib import contextmanager
from datetime import datetime
from http.client import HTTPSConnection
import hmac
import json
import re
import secrets
import sqlite3
import threading
import time
import uuid

INTERVAL = 30 * 60
RETRY = 5 * 60


class DeviceConflict(Exception):
    pass


class SessionExpired(Exception):
    pass


class SourceError(Exception):
    pass


def metadata(config, comic_id, token):
    # Only the installed source's fixed, HTTPS metadata route is supported.
    path = 'comics/' + comic_id
    nonce = uuid.uuid4().hex
    stamp = str(round(time.time()))
    material = (path + stamp + nonce + 'GET' + config['api']).lower().encode()
    headers = {
        'api-key': config['api'], 'accept': 'application/vnd.picacomic.com.v1+json',
        'app-channel': '3', 'authorization': token, 'time': stamp, 'nonce': nonce,
        'app-version': '2.2.1.3.3.4', 'app-uuid': 'defaultUuid', 'image-quality': 'original',
        'app-platform': 'android', 'app-build-version': '45', 'user-agent': 'okhttp/3.8.1',
        'Content-Type': 'application/json; charset=UTF-8', 'version': 'v1.5.4',
        'signature': hmac.digest(config['signature'].encode(), material, 'sha256').hex(),
        'http_client': 'dart:io',
    }
    conn = HTTPSConnection('picaapi.picacomic.com', timeout=10)
    try:
        conn.request('GET', '/' + path, headers=headers)
        with conn.getresponse() as response:
            if response.status == 401:
                raise SessionExpired()
            if response.status != 200:
                raise SourceError(response.status)
            raw = response.read(524289)
            if len(raw) > 524288:
                raise SourceError(0)
            comic = json.loads(raw)['data']['comic']
    finally:
        conn.close()
    if comic.get('_id') != comic_id:
        raise SourceError(0)
    updated = datetime.fromisoformat(comic['updated_at'].replace('Z', '+00:00'))
    if not updated.tzinfo or updated.year < 2000 or updated.timestamp() > time.time() + 86400:
        raise SourceError(0)
    return int(updated.timestamp() * 1000)


ID_PATTERNS = {
    'picacg': r'[0-9a-f]{24}',
    'copy_manga': r'[A-Za-z0-9_-]{1,150}',
    'baihehui': r'[0-9]{1,12}',
    'jm': r'[1-9][0-9]{0,11}',
    'ehentai': r'[1-9][0-9]{0,11}/[0-9a-f]{10}',
}


def validate(fid, sources):
    if (not isinstance(fid, str) or not re.fullmatch(r'[A-Za-z0-9_-]{22}', fid)
            or not isinstance(sources, dict) or not sources.keys() <= ID_PATTERNS.keys()):
        raise ValueError()
    total = 0
    for source, entry in sources.items():
        if not isinstance(entry, dict) or set(entry) != {'ids', 'token'}:
            raise ValueError()
        ids, token = entry['ids'], entry['token']
        if not isinstance(ids, list) or not isinstance(token, str):
            raise ValueError()
        total += len(ids)
        if (total > 500 or (not ids and token)
                or not all(isinstance(i, str) and re.fullmatch(ID_PATTERNS[source], i) for i in ids)
                or len(set(ids)) != len(ids)):
            raise ValueError()
        if source == 'picacg' and ids and not re.fullmatch(r'[A-Za-z0-9._~-]{16,4096}', token):
            raise ValueError()
        if source == 'copy_manga' and not re.fullmatch(r'[A-Za-z0-9._~+/=-]{0,4096}', token):
            raise ValueError()
        if source not in ('picacg', 'copy_manga') and token:
            raise ValueError()
    return total


class Checker:
    def __init__(self, db_path, fetch, sender, clock=time.time, *, other_fetch=None, single_device=False):
        self.single_device = single_device
        self.fetch = fetch
        self.other_fetch = other_fetch
        self.sender = sender
        self.clock = clock
        self.wake = threading.Event()
        self.lock = threading.RLock()
        self.db = sqlite3.connect(db_path, check_same_thread=False)
        self.db.execute('PRAGMA secure_delete=ON')
        self.db.execute('PRAGMA foreign_keys=ON')
        try:
            self._initialize()
        except Exception:
            self.db.close()
            raise
        self.last_test = -100

    def _initialize(self):
        with self.transaction() as db:
            # Explicit BEGIN includes DDL in the rollback boundary.
            db.execute('BEGIN IMMEDIATE')
            legacy = any(col[1] == 'token' for col in db.execute('PRAGMA table_info(device)'))
            if legacy:
                db.execute('ALTER TABLE device RENAME TO device_v1')
                db.execute('ALTER TABLE books RENAME TO books_v1')
                db.execute('ALTER TABLE outbox ADD COLUMN source TEXT')
                db.execute("UPDATE outbox SET source='picacg' WHERE kind='session'")
            db.execute("""CREATE TABLE IF NOT EXISTS device (
                id INTEGER PRIMARY KEY CHECK(id=1), fid TEXT, synced INTEGER, last_sent INTEGER)""")
            db.execute("""CREATE TABLE IF NOT EXISTS sources (
                source TEXT PRIMARY KEY, token TEXT NOT NULL, expired INTEGER DEFAULT 0)""")
            db.execute("""CREATE TABLE IF NOT EXISTS books (
                job INTEGER PRIMARY KEY AUTOINCREMENT,
                source TEXT NOT NULL REFERENCES sources(source) ON DELETE CASCADE,
                id TEXT NOT NULL, version INTEGER, due INTEGER DEFAULT 0,
                checked INTEGER, failure INTEGER, pending TEXT, changed_at INTEGER, UNIQUE(source,id))""")
            if not any(col[1] == 'changed_at' for col in db.execute('PRAGMA table_info(books)')):
                db.execute('ALTER TABLE books ADD COLUMN changed_at INTEGER')
            db.execute("""CREATE TABLE IF NOT EXISTS outbox (
                event TEXT PRIMARY KEY, kind TEXT, retry INTEGER DEFAULT 0, source TEXT)""")
            if legacy:
                db.execute('INSERT INTO device SELECT id,fid,synced,last_sent FROM device_v1')
                db.execute("""INSERT INTO sources SELECT 'picacg',token,expired FROM device_v1
                    WHERE EXISTS (SELECT 1 FROM books_v1)""")
                db.execute("""INSERT INTO books(source,id,version,due,checked,failure,pending)
                    SELECT 'picacg',id,version,due,checked,failure,pending FROM books_v1""")
                db.execute('DROP TABLE books_v1')
                db.execute('DROP TABLE device_v1')

    @contextmanager
    def transaction(self):
        with self.lock, self.db:
            yield self.db

    def sync(self, body):
        if not isinstance(body, dict) or set(body) != {'registration', 'token', 'ids'}:
            raise ValueError()
        entry = dict(ids=body['ids'], token=body['token'])
        return self._sync(body['registration'], {'picacg': entry}, legacy=True)['active']

    def sync_v2(self, body):
        if not isinstance(body, dict) or set(body) != {'registration', 'sources'}:
            raise ValueError()
        return self._sync(body['registration'], body['sources'])

    def _sync(self, fid, sources, legacy=False):
        total = validate(fid, sources)
        with self.transaction() as db:
            if self.single_device and db.execute(
                    'SELECT 1 FROM device WHERE fid<>?', (fid,)).fetchone():
                raise DeviceConflict()
            db.execute("""INSERT INTO device(id,fid,synced) VALUES(1,?,?)
                ON CONFLICT(id) DO UPDATE SET fid=excluded.fid, synced=excluded.synced""",
                       (fid, self.clock()))
            for source in ID_PATTERNS:
                entry = sources.get(source)
                if not entry or not entry['ids']:
                    db.execute('DELETE FROM sources WHERE source=?', (source,))
                    continue
                ids, token = set(entry['ids']), entry['token']
                old = db.execute('SELECT token,expired FROM sources WHERE source=?', (source,)).fetchone()
                if old and old[0] == token:
                    if legacy and old[1]:
                        raise SessionExpired()
                else:
                    db.execute("""INSERT INTO sources(source,token) VALUES(?,?)
                        ON CONFLICT(source) DO UPDATE SET token=excluded.token, expired=0""",
                               (source, token))
                    db.execute("""UPDATE books SET due=0,failure=NULL
                        WHERE source=? AND failure IS NOT NULL""", (source,))
                existing = {r[0] for r in db.execute('SELECT id FROM books WHERE source=?', (source,))}
                db.executemany('DELETE FROM books WHERE source=? AND id=?',
                               ((source, i) for i in existing - ids))
                db.executemany('INSERT INTO books(source,id) VALUES(?,?)',
                               ((source, i) for i in ids - existing))
            db.execute("""DELETE FROM outbox WHERE
                (kind='update' AND NOT EXISTS (SELECT 1 FROM books WHERE pending=outbox.event))
                OR (kind='session' AND NOT EXISTS
                    (SELECT 1 FROM sources WHERE source=outbox.source AND expired))""")
            result = dict(active=total, sources=self._sources(db))
            if self.sender is None:
                result['issues'] = {key: 'login' for key, info in result['sources'].items()
                                    if info['expired']}
                result['changes'] = {}
            # FCM only needs explicit revision markers for guest adapters.
            # Return markers only to the paired phone, never in FCM or the status view.
            for key, book, changed in db.execute("""SELECT source,id,changed_at FROM books
                    WHERE changed_at IS NOT NULL AND (? OR source IN ('jm','ehentai'))""",
                    (self.sender is None,)):
                result.setdefault('changes', {}).setdefault(key, {})[book] = changed
        self.wake.set()
        return result

    @staticmethod
    def _sources(db):
        return {source: dict(active=count, expired=bool(expired), failed=failed)
                for source, count, expired, failed in db.execute("""
                    SELECT source,count(*),expired,count(failure)
                    FROM books JOIN sources USING(source) GROUP BY source""")}

    def unsubscribe(self):
        with self.transaction() as db:
            for table in ('device', 'sources', 'outbox'):
                db.execute('DELETE FROM ' + table)

    def status(self):
        with self.transaction() as db:
            registered = db.execute('SELECT synced,last_sent FROM device').fetchone()
            sources = self._sources(db)
            active, seen, checked, failed, due = db.execute("""
                SELECT count(*),count(version),max(checked),count(failure),min(due) FROM books
            """).fetchone()
            return dict(active=active, initialized=seen, lastCheck=checked, failed=failed,
                        nextCheck=due, registered=bool(registered), sources=sources,
                        expired=any(item['expired'] for item in sources.values()),
                        lastSync=registered and registered[0], lastSent=registered and registered[1],
                        lastError=db.execute('SELECT max(failure) FROM books').fetchone()[0],
                        pending=db.execute('SELECT count(*) FROM outbox').fetchone()[0])

    def preview(self):
        if self.sender is None:
            return False
        with self.lock:
            target = self.db.execute('SELECT fid FROM device').fetchone()
            if not target or self.clock() - self.last_test < 10:
                return False
            self.last_test = self.clock()
        self.sender.send(target[0], secrets.token_hex(16), 0)
        return True

    def poll(self, pause=time.sleep):
        # Interleave sources so a large backlog cannot consume every slot.
        with self.lock:
            jobs = list(self.db.execute("""SELECT job,source,id,token FROM books JOIN sources USING(source)
                WHERE NOT expired AND due<=? AND pending IS NULL
                ORDER BY row_number() OVER (PARTITION BY source ORDER BY due,job),due,job
                LIMIT 20""", (self.clock(),)))
        event = secrets.token_hex(16)
        # A revoked and re-added book gets a fresh job, even with the same token.
        current = """SELECT version FROM books JOIN sources USING(source)
                     WHERE job=? AND token=? AND NOT expired AND due<=? AND pending IS NULL"""
        paused = set()
        for index, (job, source, comic, token) in enumerate(jobs):
            if source in paused:
                continue
            if index:
                pause(1)
            with self.lock:
                if not self.db.execute(current, (job, token, self.clock())).fetchone():
                    continue
            failure = None
            try:
                if source == 'picacg':
                    version = self.fetch(comic, token)
                else:
                    version = self.other_fetch(source, comic, token)
                if type(version) is not int or not 0 <= version < 2**63:
                    raise SourceError(0)
            except SessionExpired:
                failure = 401
            except SourceError as error:
                code = error.args[0] if error.args else None
                failure = code if type(code) is int and 0 <= code <= 599 else 0
            except Exception:
                failure = 0
            now = int(self.clock())
            with self.transaction() as db:
                row = db.execute(current, (job, token, now)).fetchone()
                if not row:
                    continue
                if failure is not None:
                    db.execute('UPDATE books SET failure=?,due=? WHERE job=?',
                               (failure, now + (INTERVAL if failure == 429 else RETRY), job))
                    if failure == 429 or (failure == 401 and token):
                        paused.add(source)
                    if failure == 401 and token:
                        db.execute('UPDATE sources SET expired=1 WHERE source=?', (source,))
                        if self.sender is None:
                            continue
                        db.execute("INSERT INTO outbox(event,kind,source) VALUES(?,'session',?)",
                                   (secrets.token_hex(16), source))
                    elif failure == 429:
                        db.execute('UPDATE books SET due=max(due,?) WHERE source=?',
                                   (now + INTERVAL, source))
                    continue
                prior = row[0]
                changed = prior is not None and version > prior
                push = changed and self.sender is not None
                mark = changed and (self.sender is None or source in ('jm', 'ehentai'))
                db.execute("""UPDATE books SET checked=?, failure=NULL, version=?, due=?, pending=?,
                    changed_at=coalesce(?,changed_at) WHERE job=?""",
                           (now, max(prior or 0, version), now + INTERVAL, event if push else None,
                            now if mark else None, job))
                if push:
                    db.execute("INSERT OR IGNORE INTO outbox(event,kind) VALUES(?,'update')", (event,))
        self.deliver()

    def deliver(self):
        if self.sender is None:
            return
        with self.lock:
            jobs = list(self.db.execute("""SELECT event,kind,fid FROM outbox CROSS JOIN device
                WHERE retry<=? ORDER BY retry LIMIT 5""", (self.clock(),)))
        for event, kind, fid in jobs:
            with self.transaction() as db:
                if not db.execute('SELECT 1 FROM outbox CROSS JOIN device WHERE event=? AND fid=?',
                                  (event, fid)).fetchone():
                    continue
                count = db.execute('SELECT count(*) FROM books WHERE pending=?', (event,)).fetchone()[0]
                if not count and kind != 'session':
                    db.execute('DELETE FROM outbox WHERE event=?', (event,))
                    continue
            try:
                if kind == 'session':
                    self.sender.session_expired(fid, event)
                else:
                    self.sender.send(fid, event, count)
            except Exception:
                with self.transaction() as db:
                    db.execute('UPDATE outbox SET retry=? WHERE event=?', (self.clock() + RETRY, event))
                continue
            with self.transaction() as db:
                db.execute('DELETE FROM outbox WHERE event=?', (event,))
                db.execute('UPDATE books SET pending=NULL WHERE pending=?', (event,))
                db.execute('UPDATE device SET last_sent=? WHERE fid=?', (self.clock(), fid))

    def run(self):
        while True:
            self.wake.clear()
            self.poll()
            self.wake.wait(15)
