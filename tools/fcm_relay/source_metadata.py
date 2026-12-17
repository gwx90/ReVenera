"""Fixed-route metadata checks. No client-provided URLs or image requests."""
import base64
from datetime import datetime, timedelta, timezone
import hashlib
import hmac
from html.parser import HTMLParser
from http.client import HTTPException, HTTPSConnection
import json
import re
import socket
import subprocess
import time
import zlib

from checker import ID_PATTERNS, SessionExpired, SourceError

_LOCAL = timezone(timedelta(hours=8))
_LIMIT = 1024 * 1024
_WEB = {'User-Agent': 'Mozilla/5.0', 'Accept-Encoding': 'gzip', 'Connection': 'close'}


def _check_status(status, authenticated):
    if status == 401 and authenticated:
        raise SessionExpired()
    if type(status) is not int or not 100 <= status <= 599:
        raise SourceError(0)
    if status != 200:
        raise SourceError(status)


def _get(host, path, headers, authenticated=False):
    conn = HTTPSConnection(host, timeout=10)
    try:
        conn.request('GET', path, headers=headers)
        with conn.getresponse() as response:
            _check_status(response.status, authenticated)
            expected = response.length
            encoding = response.getheader('Content-Encoding', 'identity').strip().lower()
            if encoding not in ('identity', 'gzip') or (expected is not None and expected > _LIMIT):
                raise SourceError(0)
            body = response.read(_LIMIT + 1)
            if len(body) > _LIMIT or (isinstance(expected, int) and len(body) != expected):
                raise SourceError(0)
            if encoding == 'gzip':
                decoder = zlib.decompressobj(16 + zlib.MAX_WBITS)
                body = decoder.decompress(body, _LIMIT + 1)
                if len(body) > _LIMIT or not decoder.eof or decoder.unused_data:
                    raise SourceError(0)
            return body.decode('utf-8-sig')
    finally:
        conn.close()


def _version(value):
    if not re.fullmatch(r'[0-9]{4}-[0-9]{2}-[0-9]{2}(?:[ T][0-9]{2}:[0-9]{2}'
                        r'(?::[0-9]{2}(?:\.[0-9]{1,6})?)?(?:Z|[+-][0-9]{2}:[0-9]{2})?)?', value):
        raise SourceError(0)
    updated = datetime.fromisoformat(value.replace('Z', '+00:00'))
    if updated.tzinfo is None:
        updated = updated.replace(tzinfo=_LOCAL)
    seconds = updated.timestamp()
    if updated.year < 2000 or seconds > time.time() + 86400:
        raise SourceError(0)
    return int(seconds) * 1000 + updated.microsecond // 1000


def _copy_public(config, comic_id, token):
    if token not in (None, '') and not re.fullmatch(r'[A-Za-z0-9._~+/=-]{1,4096}', token):
        raise SourceError(0)
    path = '/comic/' + comic_id
    try:
        page = _get('www.copy20.com', path, _WEB)
    except SourceError as error:
        if not token or error.args != (401,):
            raise
    else:
        page = re.sub(r'<!--.*?(?:-->|\Z)|<(script|style)\b.*?(?:</\1\s*>|\Z)', ' ', page, flags=re.I | re.S)
        if re.search(r'access denied|forbidden|too many requests|拒絕訪問|拒绝访问|無權訪問|无权访问|禁止訪問|禁止访问', page, re.I):
            raise SourceError(0)
        link = r'''<(?:a|link)\b[^<>]*\shref\s*=\s*(["'])''' + path + r'''(?:[/?#][^"'<>]*)?\1[^<>]*>'''
        login = re.search(r'請先登入|請先登錄|请先登录|login required', page, re.I)
        if re.search(link, page):
            prefix = r'最後更新\s*[：:]\s*(?:</?\w[^<>]*>\s*){0,6}'
            date = re.search(prefix + r'(\d{4}-\d{2}-\d{2})(?!\d)', page)
            if date:
                return _version(date[1])
            if not login and re.search(prefix + r'\d', page):
                raise SourceError(0)
        elif not login:
            raise SourceError(0)
        if not token:
            raise SourceError(0)
    return _copy(config['copy_manga'], comic_id, token)


def _copy(settings, comic_id, token):
    key = base64.b64decode(settings['signature'], validate=True)
    umstring = settings['umstring']
    if not key or not re.fullmatch(r'[ -~]{1,4096}', umstring):
        raise SourceError(0)
    stamp = str(int(time.time()))
    # Domain-separated, stable for this server hostname. Never transmit the hostname.
    seed = hmac.digest(key, b'relay-device:' + socket.gethostname().encode(), 'sha256')
    letters = [chr(65 + n % 26) for n in seed[:3]]
    digits = ''.join(str(n % 10) for n in seed[3:13])
    device = f'{letters[0]}{letters[1]}{digits[0]}{letters[2]}.{digits[1:7]}.{digits[7:]}'
    headers = {
        'User-Agent': 'COPY/3.0.9', 'source': 'copyApp', 'platform': '3',
        'referer': 'com.copymanga.app-3.0.9', 'version': '3.0.9', 'region': '0',
        'dt': datetime.fromtimestamp(int(stamp), _LOCAL).strftime('%Y.%m.%d'),
        'device': device, 'pseudoid': seed[-8:].hex(), 'Accept': 'application/json',
        'authorization': 'Token ' + token, 'umstring': umstring,
        'x-auth-timestamp': stamp, 'x-auth-signature': hmac.digest(key, stamp.encode(), 'sha256').hex(),
    }
    path = f'/api/v3/comic2/{comic_id}?in_mainland=false&platform=3'
    data = json.loads(_get('api.copy2000.online', path, headers, True))
    _check_status(data.get('code', 200), True)
    comic = data['results']['comic']
    if comic['path_word'] != comic_id:
        raise SourceError(0)
    return _version(comic['datetime_updated'])


class _Detail(HTMLParser):
    def __init__(self, comic_id):
        super().__init__()
        self.comic_id = comic_id
        self.title = False
        self.updated = None
        self.tag = None
        self.parts = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'link' and 'canonical' in (attrs.get('rel') or '').lower().split():
            if not re.fullmatch(r'(?:https://www\.yamibo\.com)?/manga/' + self.comic_id + '/?',
                                attrs.get('href') or ''):
                raise SourceError(0)
        if tag == 'p' or (tag == 'h3' and 'col-md-12' in (attrs.get('class') or '').split()):
            self.tag = tag
            self.parts = []

    def handle_data(self, data):
        if self.tag:
            self.parts.append(data)

    def handle_endtag(self, tag):
        if tag != self.tag:
            return
        self.tag = None
        text = ''.join(self.parts).strip()
        if tag == 'h3':
            if self.title or not text:
                raise SourceError(0)
            self.title = True
        elif match := re.fullmatch(r'更新时间\s*[：:]{1,2}\s*(.+)', text):
            if self.updated is not None:
                raise SourceError(0)
            self.updated = match[1].strip()


def _jm_album(settings, comic_id):
    # The installed JM adapter uses a timestamped digest and an encoded JSON
    # envelope even for guest requests. Neither parameter is a user session.
    stamp = str(int(time.time()))

    def digest(name):
        return hashlib.md5((stamp + settings[name]).encode(), usedforsecurity=False).hexdigest()

    headers = {
        **_WEB, 'Accept': '*/*', 'Origin': 'https://localhost', 'Referer': 'https://localhost/',
        'X-Requested-With': 'com.example.app', 'token': digest('auth'),
        'tokenparam': stamp + ',' + settings['version'],
    }
    raw = _get('www.cdnhjk.net', '/album?id=' + comic_id, headers)
    body = json.loads(raw)
    payload = base64.b64decode(body['data'], validate=True)
    if not payload or len(payload) % 16:
        raise SourceError(0)
    # Reuse the relay's OpenSSL installation. Only the per-request transport
    # key is passed to the decoder. Never record its command or the response.
    decoded = subprocess.run(
        ['openssl', 'enc', '-d', '-aes-256-ecb', '-K', digest('data').encode().hex()],
        input=payload, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=4)
    if decoded.returncode:
        raise SourceError(0)
    return json.loads(decoded.stdout)


def _jm_revision(album, comic_id):
    if str(album['id']) != comic_id or not isinstance(album['series'], list):
        raise SourceError(0)
    # addtime is the original publication time. A new chapter can leave it
    # unchanged. Page additions to the same album also advance its revision.
    latest = int(comic_id)
    for chapter in album['series']:
        number = str(chapter['id'])
        if not re.fullmatch(ID_PATTERNS['jm'], number):
            raise SourceError(0)
        latest = max(latest, int(number))
    pages = str(album['total_photos'])
    if not re.fullmatch(r'[1-9][0-9]{0,5}', pages):
        raise SourceError(0)
    return latest * 1_000_000 + int(pages)


class _Gallery(HTMLParser):
    """Only links in the site's newer-versions panel count, never comments or parents."""
    def __init__(self, comic_id):
        super().__init__()
        self.gid, self.code = comic_id.split('/')
        self.latest = int(self.gid)
        self.script = self.identified = self.details = self.has_newer = False
        self.depth = 0

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'script':
            self.script = True
        elif tag == 'div':
            if attrs.get('id') == 'gdd':
                self.details = True
            if self.depth:
                self.depth += 1
            elif attrs.get('id') == 'gnd':
                self.has_newer = True
                self.depth = 1
        elif tag == 'a' and self.depth:
            link = re.fullmatch(r'(?:https://e-hentai\.org)?/g/([1-9][0-9]{0,11})/[0-9a-f]{10}/?',
                                attrs.get('href') or '')
            if link:
                self.latest = max(self.latest, int(link[1]))

    def handle_data(self, data):
        if self.script:
            gid = re.search(r'\bvar\s+gid\s*=\s*([0-9]+)\s*;', data)
            code = re.search(r"""\bvar\s+token\s*=\s*['"]([0-9a-f]{10})['"]\s*;""", data)
            if gid and code and (gid[1], code[1]) == (self.gid, self.code):
                self.identified = True

    def handle_endtag(self, tag):
        if tag == 'script':
            self.script = False
        elif tag == 'div' and self.depth:
            self.depth -= 1

    def revision(self):
        if (not self.identified or not self.details or self.depth
                or (self.has_newer and self.latest == int(self.gid))):
            raise SourceError(0)
        return self.latest


def fetch_other(config, source, comic_id, token=None):
    """Return a monotonically comparable source-specific revision or a sanitized error."""
    try:
        if (source not in ID_PATTERNS or not re.fullmatch(ID_PATTERNS[source], comic_id)
                or (source != 'copy_manga' and token not in (None, ''))):
            raise SourceError(0)
        if source == 'copy_manga':
            return _copy_public(config, comic_id, token)
        if source == 'jm':
            return _jm_revision(_jm_album(config['jm'], comic_id), comic_id)
        if source == 'ehentai':
            parser = _Gallery(comic_id)
            parser.feed(_get('e-hentai.org', '/g/' + comic_id + '/', _WEB))
            parser.close()
            return parser.revision()
        if source == 'baihehui':
            parser = _Detail(comic_id)
            page = _get('www.yamibo.com', '/manga/' + comic_id, _WEB)
            try:
                parser.feed(page)
                parser.close()
            except AssertionError:  # Invalid marked sections on older HTMLParser versions.
                raise SourceError(0) from None
            if parser.title and parser.updated:
                return _version(parser.updated)
    except (HTTPException, OSError, zlib.error, ValueError, TypeError, KeyError, AttributeError,
            OverflowError, RecursionError, AssertionError, subprocess.SubprocessError):
        pass
    raise SourceError(0)
