import json
import os
import sqlite3
import tempfile
import unittest
from unittest.mock import Mock, patch

from checker import Checker, INTERVAL, RETRY, SessionExpired, SourceError, metadata
from fcm_sender import FcmError

A = 'a' * 24
B = 'b' * 24
FID = 'd' * 22
TOKEN = 'demo-token-for-test'
DATA = {'registration': FID, 'ids': [A, B], 'token': TOKEN}


class Tests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.now = 1000
        self.fetch = Mock(return_value=100)
        self.sender = Mock()
        self.other = Mock(return_value=100)
        self.start()
        self.worker.sync(DATA)

    def start(self):
        self.worker = Checker(os.path.join(self.temp.name, 'db'), self.fetch, self.sender, lambda: self.now,
                              other_fetch=self.other)
        self.addCleanup(self.worker.db.close)

    def poll(self):
        self.worker.poll(pause=lambda _: None)

    def test_baseline_then_one_notification_for_two_updates(self):
        self.poll()
        self.sender.send.assert_not_called()
        self.fetch.return_value = 110
        self.worker.sync(DATA)
        self.poll()
        self.assertEqual(self.fetch.call_count, 2)
        self.now += INTERVAL
        self.poll()
        self.sender.send.assert_called_once()
        self.assertEqual(self.sender.send.call_args.args[2], 2)
        self.now += INTERVAL
        self.start()
        self.poll()
        self.sender.send.assert_called_once()

    def test_offline_retries_identical_event_across_restart(self):
        self.poll()
        self.now += INTERVAL
        self.fetch.return_value = 120
        self.sender.send.side_effect = FcmError()
        self.poll()
        self.assertEqual(self.worker.status()['pending'], 1)
        self.start()
        self.now += RETRY
        self.sender.send.side_effect = None
        self.poll()
        self.assertEqual(self.sender.send.call_args_list[0], self.sender.send.call_args_list[1])
        self.assertEqual(self.worker.status()['pending'], 0)

    def test_revoke_during_fetch(self):
        self.poll()
        self.now += INTERVAL
        self.fetch.side_effect = lambda *_: (self.worker.unsubscribe(), 130)[1]
        self.poll()
        self.sender.send.assert_not_called()
        self.assertEqual(self.worker.status()['active'], 0)
        self.assertFalse(self.worker.preview())

    def test_unauthorized_pauses_until_new_session(self):
        self.poll()
        self.now += INTERVAL
        self.fetch.side_effect = SessionExpired()
        self.poll()
        self.now += INTERVAL
        self.poll()
        self.sender.session_expired.assert_called_once()
        with self.assertRaises(SessionExpired):
            self.worker.sync(DATA)
        self.worker.sync(dict(DATA, token=TOKEN + '2'))
        self.fetch.side_effect = None
        self.fetch.return_value = 130
        self.poll()
        self.assertFalse(self.worker.status()['expired'])
        self.sender.send.assert_called_once()

    def test_malformed_sync_cannot_replace_subscriptions(self):
        for body in (dict(DATA, ids=[A, A]), dict(DATA, ids=['../']), dict(DATA, url='https://invalid'),
                     dict(DATA, token=TOKEN + '\r\n'), dict(DATA, ids=[B] * 501), dict(DATA, token='')):
            with self.assertRaises(ValueError):
                self.worker.sync(body)
        self.assertEqual(self.worker.status()['active'], 2)
        self.worker.sync(dict(DATA, ids=[], token=''))
        self.assertEqual(self.worker.status()['active'], 0)

    def test_temporary_error_rollback_and_test_notification(self):
        self.poll()
        for result in (SourceError(503), 99, 100):
            self.now += INTERVAL
            self.fetch.side_effect = result if isinstance(result, Exception) else None
            self.fetch.return_value = result
            self.poll()
        self.sender.send.assert_not_called()
        self.assertTrue(self.worker.preview())
        self.assertFalse(self.worker.preview())
        self.assertEqual(self.sender.send.call_args.args[2], 0)

    @patch('checker.HTTPSConnection')
    def test_only_fixed_metadata_url_and_timestamps(self, conn):
        response = conn.return_value.getresponse.return_value.__enter__.return_value
        response.status = 200
        response.read.return_value = json.dumps({'data': {'comic': {
            '_id': A, 'updated_at': '2025-06-01T17:29:00.000Z'}}}).encode()
        config = dict(api='test', signature='test')
        self.assertGreater(metadata(config, A, TOKEN), 0)
        self.assertEqual(conn.call_args.args[0], 'picaapi.picacomic.com')
        self.assertEqual(conn.return_value.request.call_args.args[:2], ('GET', '/comics/' + A))
        response.status = 302
        with self.assertRaises(SourceError):
            metadata(config, A, TOKEN)
        response.status = 401
        with self.assertRaises(SessionExpired):
            metadata(config, A, TOKEN)

    def snapshot(self, **sources):
        return self.worker.sync_v2(dict(registration=FID, sources=sources))

    def test_mixed_round_retry_recounts_after_removal(self):
        pic = dict(ids=[A], token=TOKEN)
        copy = dict(ids=[A, '42'], token='copy+/=')
        bai = dict(ids=['42'], token='')
        result = self.snapshot(picacg=pic, copy_manga=copy, baihehui=bai)
        self.assertEqual(result['active'], 4)
        self.assertEqual(result['sources'], self.worker.status()['sources'])
        self.poll()
        self.fetch.assert_called_once_with(A, TOKEN)
        self.other.assert_any_call('copy_manga', A, 'copy+/=')
        self.other.assert_any_call('baihehui', '42', '')
        self.now += INTERVAL
        self.fetch.return_value = self.other.return_value = 101
        self.sender.send.side_effect = FcmError()
        self.poll()
        self.sender.send.assert_called_once()
        fid, event, count = self.sender.send.call_args.args
        self.assertEqual((fid, count), (FID, 4))
        self.snapshot(picacg=pic, baihehui=bai)
        self.start()
        self.now += RETRY
        self.sender.send.side_effect = None
        self.poll()
        self.sender.send.assert_called_with(FID, event, 2)
        self.assertEqual(self.snapshot(), dict(active=0, sources={}))
        self.assertEqual(self.worker.db.execute('SELECT count(*) FROM sources').fetchone()[0], 0)
        self.assertTrue(self.worker.status()['registered'])

    def test_expired_source_survives_snapshot_and_session_retry(self):
        copy = dict(ids=['a', 'b'], token='copy')
        pic = dict(ids=[A], token=TOKEN)
        self.snapshot(picacg=pic, copy_manga=copy)
        self.other.side_effect = SessionExpired()
        self.sender.session_expired.side_effect = FcmError()
        self.poll()
        self.other.assert_called_once()
        self.fetch.assert_called_once()
        first = self.sender.session_expired.call_args
        result = self.snapshot(picacg=dict(pic, token=TOKEN + 'x'), copy_manga=copy)
        self.assertEqual(result['sources']['copy_manga'], dict(active=2, expired=True, failed=1))
        self.assertFalse(result['sources']['picacg']['expired'])
        self.now += RETRY
        self.start()
        self.poll()
        self.assertEqual(self.sender.session_expired.call_args_list, [first, first])
        self.other.assert_called_once()
        self.snapshot(picacg=pic, copy_manga=dict(copy, token=''))
        self.assertEqual(self.worker.status()['pending'], 0)
        self.other.side_effect = None
        self.poll()
        self.assertEqual(self.worker.status()['initialized'], 3)
        self.assertFalse(self.worker.status()['expired'])

    def test_rate_limit_and_bad_metadata_are_local(self):
        self.snapshot(picacg=dict(ids=[A, B], token=TOKEN),
                      copy_manga=dict(ids=['a'], token=''), baihehui=dict(ids=['1'], token=''))
        self.fetch.side_effect = SourceError(429)
        self.other.side_effect = lambda source, *_: 2**64 if source == 'copy_manga' else 100
        self.poll()
        status = self.worker.status()
        self.assertEqual((status['failed'], status['initialized']), (2, 1))
        self.now += RETRY
        self.other.side_effect = None
        self.poll()
        self.fetch.assert_called_once()
        self.assertEqual(self.worker.status()['failed'], 1)

    def test_revoke_and_readd_during_fetch_discards_stale_result(self):
        entry = dict(ids=['abc'], token='')
        self.snapshot(copy_manga=entry)

        def revoke(*args):
            self.snapshot()
            self.snapshot(copy_manga=entry)
            raise SessionExpired()

        self.other.side_effect = revoke
        self.poll()
        self.assertFalse(self.worker.status()['expired'])
        self.sender.session_expired.assert_not_called()

    def test_public_sources_only_notify_for_advancing_revisions(self):
        jm = dict(ids=['42'], token='')
        eh = dict(ids=['42/abcd123456'], token='')
        self.snapshot(jm=jm, ehentai=eh, baihehui=jm)
        self.poll()
        self.sender.send.assert_not_called()
        self.other.assert_any_call('jm', '42', '')
        self.other.assert_any_call('ehentai', '42/abcd123456', '')
        self.assertEqual(self.worker.status()['initialized'], 3)
        self.assertNotIn('changes', self.snapshot(jm=jm, ehentai=eh, baihehui=jm))
        self.now += INTERVAL
        self.other.side_effect = lambda src, *_: 120 if src in ('jm', 'ehentai') else 100
        self.poll()
        self.sender.send.assert_called_once()
        self.assertEqual(self.sender.send.call_args.args[2], 2)
        changed = self.now
        self.assertNotIn('changes', self.worker.status())
        self.assertEqual(self.snapshot(jm=jm, ehentai=eh)['changes'],
                         {'jm': {'42': changed}, 'ehentai': {'42/abcd123456': changed}})
        self.assertEqual(self.snapshot(jm=jm)['changes'], {'jm': {'42': changed}})
        self.start()
        self.now += INTERVAL
        self.poll()
        self.sender.send.assert_called_once()
        self.assertEqual(list(self.worker.status()['sources']), ['jm'])
        self.assertEqual(self.snapshot(jm=jm)['changes'], {'jm': {'42': changed}})
        self.snapshot()
        self.assertNotIn('changes', self.snapshot(jm=jm))

    def test_public_access_denied_never_expires_a_session(self):
        self.snapshot(jm=dict(ids=['1'], token=''), ehentai=dict(ids=['2/0123456789'], token=''))
        self.other.side_effect = SourceError(401)
        self.poll()
        self.assertEqual(self.worker.status()['failed'], 2)
        self.assertFalse(self.worker.status()['expired'])
        self.sender.session_expired.assert_not_called()
        self.now += RETRY
        self.other.side_effect = None
        self.poll()
        self.assertEqual(self.worker.status()['initialized'], 2)

    def test_invalid_snapshot_is_atomic(self):
        entries = [None, [], {'ids': []}, dict(ids='a', token=''), dict(ids=[1], token=''),
                   dict(ids=['a'], token=False), dict(ids=['a'], token='', extra=True),
                   dict(ids=['a', 'a'], token=''), dict(ids=['a'], token='a\r\n'),
                   dict(ids=['a'], token='中'), dict(ids=['a' * 151], token='')]
        invalid = [dict(copy_manga=entry) for entry in entries]
        invalid.extend([[], None, dict(unknown={}), dict(baihehui=dict(ids=['１'], token='')),
                        dict(jm=dict(ids=['42'], token='secret')),
                        dict(jm=dict(ids=['jm42'], token='')),
                        dict(jm=dict(ids=['00042'], token='')),
                        dict(ehentai=dict(ids=['42/0123456789'], token='secret')),
                        dict(ehentai=dict(ids=['42/0123456789/'], token='')),
                        dict(ehentai=dict(ids=['https://e-hentai.org/g/42/0123456789/'], token='')),
                        dict(baihehui=dict(ids=['1'], token='a')),
                        dict(baihehui=dict(ids=['1' * 13], token='')),
                        dict(copy_manga=dict(ids=[str(i) for i in range(500)], token=''),
                             baihehui=dict(ids=['1'], token=''))])
        before = self.worker.status()
        for sources in invalid:
            with self.assertRaises(ValueError):
                self.worker.sync_v2(dict(registration=FID, sources=sources))
        self.assertEqual(self.worker.status(), before)


class MigrationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = os.path.join(temp.name, 'legacy')
        db = sqlite3.connect(self.path)
        self.addCleanup(db.close)
        db.executescript("""
            CREATE TABLE device (id INTEGER PRIMARY KEY CHECK(id=1), fid TEXT, token TEXT,
                expired INTEGER DEFAULT 0, synced INTEGER, last_sent INTEGER);
            CREATE TABLE books (id TEXT PRIMARY KEY, version INTEGER, due INTEGER DEFAULT 0,
                checked INTEGER, failure INTEGER, pending TEXT);
            CREATE TABLE outbox (event TEXT PRIMARY KEY, kind TEXT, retry INTEGER DEFAULT 0);
            INSERT INTO outbox VALUES('update1','update',900), ('expired1','session',900);
        """)
        with db:
            db.execute('INSERT INTO device VALUES(1,?,?,1,800,700)', (FID, TOKEN))
            db.execute("INSERT INTO books VALUES(?,123,1500,600,401,'update1')", (A,))

    def test_migrate_and_reopen(self):
        sender = Mock()
        for _ in range(2):
            checker = Checker(self.path, Mock(), sender, clock=lambda: 850)
            self.addCleanup(checker.db.close)
            checker.deliver()
            self.assertEqual(checker.status(), dict(
                registered=True, active=1, initialized=1, lastSync=800, lastSent=700,
                expired=True, lastCheck=600, failed=1, nextCheck=1500, lastError=401, pending=2,
                sources=dict(picacg=dict(active=1, failed=1, expired=True))))
            self.assertEqual(checker.db.execute('SELECT version FROM books').fetchone(), (123,))
            with self.assertRaises(SessionExpired):
                checker.sync(DATA)
        sender.send.assert_not_called()
        sender.session_expired.assert_not_called()
        checker.clock = lambda: 900
        checker.deliver()
        sender.send.assert_called_once_with(FID, 'update1', 1)
        sender.session_expired.assert_called_once_with(FID, 'expired1')

    def test_failed_migration_rolls_back_ddl_and_data(self):
        db = sqlite3.connect(self.path)
        self.addCleanup(db.close)
        db.execute('CREATE TABLE sources (unexpected TEXT)')
        with self.assertRaises(sqlite3.DatabaseError):
            Checker(self.path, Mock(), Mock())
        self.assertEqual(db.execute('SELECT expired FROM device').fetchone(), (1,))
        self.assertEqual(db.execute('SELECT version FROM books').fetchone(), (123,))
        self.assertEqual(len(db.execute('PRAGMA table_info(outbox)').fetchall()), 3)
