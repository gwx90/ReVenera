import base64
import gzip
import hashlib
import hmac
from http.client import IncompleteRead
import json
import subprocess
import unittest
from unittest.mock import MagicMock, call, patch

from checker import SessionExpired, SourceError
from source_metadata import fetch_other

CONFIG = {'copy_manga': {'signature': base64.b64encode(b'fixture').decode(), 'umstring': 'fixture'}}
TITLE = '<h3 class="extra col-md-12">Fixture</h3>'
DATE = '<p><b>更新时间：</b>&nbsp;2024-01-01 08:00:00</p>'
LINK = '<a href="/comic/Ab-_1/extra">Fixture</a>'
PUBLIC = (LINK + '<span>最後更新：</span><b>2024-01-01</b>').encode()
WEB = {'User-Agent': 'Mozilla/5.0', 'Accept-Encoding': 'gzip', 'Connection': 'close'}
VERSION = 1704067200000


def comic(updated='2024-01-01 08:00:00', slug='Ab-_1', code=200):
    return json.dumps({'code': code, 'results': {'comic': {
        'datetime_updated': updated, 'path_word': slug}}}).encode()


class Tests(unittest.TestCase):
    def setUp(self):
        target = patch('source_metadata.HTTPSConnection')
        self.https = target.start()
        self.addCleanup(target.stop)
        self.conn = self.https.return_value
        self.response = self.conn.getresponse.return_value.__enter__.return_value
        self.response.status = 200
        self.response.length = None
        self.response.getheader.return_value = 'identity'
        self.response.read.return_value = PUBLIC

    def api(self, body):
        self.response.read.side_effect = [LINK.encode(), body]
        return self.copy('fixture')

    def copy(self, token=''):
        return fetch_other(CONFIG, 'copy_manga', 'Ab-_1', token)

    def bai(self, html):
        self.response.read.return_value = html.encode()
        return fetch_other({}, 'baihehui', '123')

    def error(self, status, func, *args):
        with self.assertRaises(SourceError) as caught:
            func(*args)
        self.assertEqual(caught.exception.args, (status,))

    @patch('source_metadata.socket.gethostname', return_value='relay.fixture')
    @patch('source_metadata.time.time', return_value=1704067200)
    def test_copy_detail(self, clock, hostname):
        self.assertEqual(self.api(comic()), VERSION)
        self.assertEqual(self.https.call_args_list, [call('www.copy20.com', timeout=10),
                                                    call('api.copy2000.online', timeout=10)])
        self.assertEqual(self.conn.request.call_args_list[0], call('GET', '/comic/Ab-_1', headers=WEB))
        args, kwargs = self.conn.request.call_args
        self.assertEqual(args, ('GET', '/api/v3/comic2/Ab-_1?in_mainland=false&platform=3'))
        headers = kwargs['headers']
        self.assertEqual(headers['authorization'], 'Token fixture')
        self.assertEqual(headers['dt'], '2024.01.01')
        self.assertEqual(headers['region'], '0')
        self.assertEqual(headers['umstring'], 'fixture')
        self.assertEqual(headers['x-auth-signature'],
                         hmac.digest(b'fixture', b'1704067200', 'sha256').hex())
        self.assertRegex(headers['device'], r'^[A-Z]{2}\d[A-Z]\.\d{6}\.\d{3}$')
        self.assertRegex(headers['pseudoid'], r'^[0-9a-f]{16}$')
        self.assertEqual(self.api(comic()), VERSION)
        other = self.conn.request.call_args.kwargs['headers']
        self.assertEqual(other['authorization'], 'Token fixture')
        self.assertEqual(other['pseudoid'], headers['pseudoid'])
        hostname.return_value = 'second.fixture'
        self.api(comic())
        self.assertNotEqual(self.conn.request.call_args.kwargs['headers']['pseudoid'], headers['pseudoid'])

    def test_versions(self):
        for value, expected in [('2024-01-01T00:00:00.123Z', VERSION + 123),
                                ('2024-01-01T09:00:00+09:00', VERSION),
                                ('2024-01-01', VERSION - 28800000)]:
            self.assertEqual(self.api(comic(value)), expected)

    def test_invalid_detail(self):
        for body in [comic(slug='other'), comic(None), comic('2024-02-30'), comic('1999-01-01'),
                     comic('2999-01-01'), comic('yesterday'), b'{}', b'[]', b'bad', b'\xff']:
            self.error(0, self.api, body)
        self.assertRaises(SessionExpired, self.api, comic(code=401))

    def test_public_first_without_config(self):
        for token in (None, '', 'fixture'):
            self.https.reset_mock()
            self.assertEqual(fetch_other({}, 'copy_manga', 'Ab-_1', token), VERSION - 28800000)
            self.https.assert_called_once_with('www.copy20.com', timeout=10)
            self.conn.request.assert_called_once_with('GET', '/comic/Ab-_1', headers=WEB)

    def test_missing_or_invalid_page(self):
        self.response.read.return_value = LINK.encode()
        self.error(0, self.copy)
        self.error(0, fetch_other, {}, 'copy_manga', 'Ab-_1', 'fixture')
        for page in [b'', b'<html>login</html>', PUBLIC.replace(b'Ab-_1', b'Ab-_12'),
                     PUBLIC.replace(b'2024-01-01', b'2024-02-31'), PUBLIC[:-12],
                     b'<!--' + PUBLIC + b'-->', b'<script>' + PUBLIC + b'</script>',
                     LINK.encode() + b'Access denied. Login required']:
            self.response.read.return_value = page
            self.error(0, self.copy, 'fixture')
        self.assertEqual(self.https.call_count, 10)

    def test_html_login_and_empty_date(self):
        for page in ['<p>請先登入</p>', LINK + '<span>最後更新：</span>']:
            self.response.read.side_effect = [page.encode(), comic()]
            self.assertEqual(self.copy('fixture'), VERSION)

    def test_login_required(self):
        login = MagicMock(status=401)
        self.conn.getresponse.return_value.__enter__.side_effect = [login, self.response, login, login]
        self.response.read.return_value = comic()
        self.assertEqual(self.copy('fixture'), VERSION)
        self.assertRaises(SessionExpired, self.copy, 'fixture')
        login.read.assert_not_called()

    def test_gzip(self):
        self.response.getheader.return_value = 'gzip'
        compressed = gzip.compress(PUBLIC)
        self.response.read.return_value = compressed
        self.assertEqual(self.copy(), VERSION - 28800000)
        self.response.read.return_value = gzip.compress((TITLE + DATE).encode())
        self.assertEqual(fetch_other({}, 'baihehui', '123'), VERSION)
        for body in [b'not gzip', compressed[:-1], compressed + compressed,
                     gzip.compress(PUBLIC + b' ' * 4000000), compressed + b' ' * 1048576]:
            self.response.read.return_value = body
            self.error(0, self.copy, 'fixture')
        self.assertEqual(self.https.call_count, 7)

    def test_baihehui(self):
        self.assertEqual(self.bai('<link rel="canonical" href="/manga/123">' + TITLE + DATE), VERSION)
        self.https.assert_called_once_with('www.yamibo.com', timeout=10)
        self.conn.request.assert_called_once_with('GET', '/manga/123', headers=WEB)
        self.assertEqual(self.bai(TITLE + '<p>更新时间：：2024-01-01</p>'), VERSION - 28800000)
        for page in [DATE, TITLE, TITLE + DATE * 2, TITLE + '<script>' + DATE + '</script>',
                     TITLE + DATE + '<link rel="canonical" href="/manga/456">',
                     TITLE + DATE.replace('2024', 'bad')]:
            self.error(0, self.bai, page)

    def test_public_gallery_tracks_only_newer_versions_of_requested_work(self):
        page = ('<script>var gid = 42; var token = "0123456789";</script>'
                '<div id="gdd"><a href="/g/97/aaaaabbbbb/">Parent</a></div>'
                '<p><a href="/g/98/aaaaabbbbb/">Comments</a></p>')
        updated = ('<div id="gnd"><p>Newer</p><a href="https://e-hentai.org/g/55/aa12345678/">a</a>'
                   '<br><a href="/g/53/ab00000000/">b</a></div>')

        def gallery(html):
            self.response.read.return_value = html.encode()
            return fetch_other({}, 'ehentai', '42/0123456789', '')

        self.assertEqual(gallery(page), 42)
        self.https.assert_called_once_with('e-hentai.org', timeout=10)
        self.conn.request.assert_called_once_with('GET', '/g/42/0123456789/', headers=WEB)
        self.assertEqual(gallery(page + updated), 55)
        self.assertEqual(self.https.call_count, 2)  # Never follow page-provided links.
        for body in ['login', page.replace('gdd', '404'), page.replace('42;', '41;'),
                     page.replace('0123456789', '1234567890'), page + updated[:-6],
                     page + '<div id="gnd"><a href="https://invalid.example/g/100/abcdefabcd/"></a></div>']:
            self.error(0, gallery, body)

    @patch('source_metadata.time.time', return_value=1704067200)
    def test_guest_album_envelope_and_advancing_chapters(self, clock):
        settings = {'jm': {'auth': 'test-auth', 'data': 'test-data', 'version': '1.2.3'}}
        album = {'id': '42', 'series': [{'id': '42'}, {'id': '51'}], 'total_photos': 20,
                 'addtime': '1704067200'}
        key = hashlib.md5(b'1704067200test-data', usedforsecurity=False).hexdigest().encode().hex()
        cipher = subprocess.check_output(['openssl', 'enc', '-aes-256-ecb', '-K', key],
                                         input=json.dumps(album).encode())
        self.response.read.return_value = json.dumps({'data': base64.b64encode(cipher).decode()}).encode()
        rev = fetch_other(settings, 'jm', '42', '')
        self.assertEqual(rev, 51000020)
        self.https.assert_called_once_with('www.cdnhjk.net', timeout=10)
        args, kwargs = self.conn.request.call_args
        self.assertEqual(args, ('GET', '/album?id=42'))
        self.assertEqual(kwargs['headers']['tokenparam'], '1704067200,1.2.3')
        self.assertNotIn('cookie', {k.lower() for k in kwargs['headers']})
        self.assertNotIn('authorization', {k.lower() for k in kwargs['headers']})
        with patch('source_metadata._jm_album', return_value=album):
            album['series'].reverse()
            self.assertEqual(fetch_other(settings, 'jm', '42'), rev)
            album['series'].append({'id': 62})
            self.assertGreater(fetch_other(settings, 'jm', '42'), rev)
            album.update(series=[], total_photos='22')
            self.assertEqual(fetch_other(settings, 'jm', '42'), 42000022)
            for entry in [dict(id='41'), dict(series=None), dict(series=[{}]), dict(series=[{'id': 'x'}]),
                          dict(total_photos=-1), dict(total_photos='0'), dict(total_photos=1000000)]:
                with patch('source_metadata._jm_album', return_value={**album, **entry}):
                    self.error(0, fetch_other, settings, 'jm', '42')
        for raw in [b'{}', b'not json', b'{"data":"aGVsbG8="}', b'{"data":"invalid!"}']:
            self.response.read.return_value = raw
            self.error(0, fetch_other, settings, 'jm', '42')

    def test_public_only_rejects_sessions_and_untrusted_urls_before_fetch(self):
        for name, valid in [('jm', '42'), ('ehentai', '42/0123456789')]:
            self.error(0, fetch_other, CONFIG, name, valid, 'session')
            for invalid in ['001', '0', '1234567890123', '４２', '../', valid + '?x', valid + '\n',
                            'https://exhentai.org/g/42/0123456789/', '1/abc', '1/abcdef012G']:
                self.error(0, fetch_other, CONFIG, name, invalid)
        self.https.assert_not_called()

    def test_reject_before_request(self):
        for source, ids in [('copy_manga', ['a' * 151, 'a/b', 'https://example.org', '?', '']),
                            ('baihehui', ['１２', '1' * 13, '-1', '1/2', '']), ('unknown', ['1'])]:
            for comic_id in ids:
                self.error(0, fetch_other, CONFIG, source, comic_id)
        self.error(0, fetch_other, CONFIG, 'baihehui', '1', 'fixture')
        self.error(0, self.copy, 'fixture\r\nx: bad')
        self.https.assert_not_called()

    def test_http_failures(self):
        for status in (210, 302, 401, 403, 429, 503):
            self.response.status = status
            self.error(status, self.copy, '' if status == 401 else 'fixture')
        self.response.read.assert_not_called()
        self.assertEqual(self.conn.request.call_count, 6)
        self.assertEqual(self.conn.close.call_count, 6)

    def test_bounded_reads_and_errors(self):
        self.response.read.return_value = comic() + b' ' * 1048576
        self.error(0, self.copy)
        self.response.read.assert_called_once_with(1048577)
        self.response.read.return_value = comic()
        self.response.length = len(comic()) + 1
        self.error(0, self.copy)
        for error in (TimeoutError(), IncompleteRead(b'')):
            self.response.read.side_effect = error
            self.error(0, self.copy)
        self.assertEqual(self.conn.close.call_count, 4)
