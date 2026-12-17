from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stderr, redirect_stdout
import hashlib
from http.client import HTTPSConnection
import io
import json
from pathlib import Path
import secrets
import shutil
import ssl
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import Mock, patch

from checker import Checker, INTERVAL, SessionExpired
from docker_poll import Pairing, TTL, create_server, identity, invite


class LocalTLS(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        _, self.secret = identity(self.root)

    def start(self, server):
        self.server = server
        self.addCleanup(server.checker.db.close)
        self.addCleanup(server.server_close)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.shutdown)
        self.host, self.port = server.server_address
        self.pin = hashlib.sha256(ssl.PEM_cert_to_DER_cert(
            (self.root / 'https.crt').read_text())).hexdigest()

    def post(self, path, data, auth=None):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
        conn = HTTPSConnection(self.host, self.port, context=context, timeout=3)
        try:
            conn.connect()
            # Check the actual TLS peer before transmitting the invitation.
            self.assertEqual(hashlib.sha256(conn.sock.getpeercert(True)).hexdigest(), self.pin)
            headers = {'Content-Type': 'application/json'}
            if auth:
                headers['Authorization'] = 'Bearer ' + auth
            conn.request('POST', path, data if isinstance(data, bytes) else json.dumps(data), headers)
            with conn.getresponse() as response:
                self.assertEqual(response.getheader('Cache-Control'), 'no-store')
                return response.status, json.loads(response.read())
        finally:
            conn.close()


    def check_device_handoff(self):
        original = dict(registration=secrets.token_urlsafe(16),
                        sources={'baihehui': dict(ids=['12'], token='')})
        replacement = dict(registration=secrets.token_urlsafe(16), sources={})
        self.assertEqual(self.post('/v2/sync', original, self.secret)[0], 200)
        blocked = dict(code=Pairing(self.root).issue())
        self.assertEqual(self.post('/v2/pair', blocked), (409, {}))
        self.assertEqual(self.post('/v2/sync', replacement, self.secret), (409, {}))
        self.assertEqual(self.post('/v1/status', {}, self.secret)[1]['active'], 1)
        self.assertEqual(self.post('/v1/unsubscribe', {}, self.secret), (200, {}))
        self.assertEqual(self.post('/v2/pair', blocked), (403, {}))
        fresh = dict(code=Pairing(self.root).issue())
        self.assertEqual(self.post('/v2/pair', fresh)[0], 200)
        self.assertEqual(self.post('/v2/sync', replacement, self.secret)[0], 200)


class PairTests(LocalTLS):
    def setUp(self):
        super().setUp()
        self.start(create_server(self.root, port=0, host='127.0.0.1'))

    def test_poll_device_handoff(self):
        self.check_device_handoff()

    def test_tls_and_single_use(self):
        log = io.StringIO()
        with redirect_stdout(log), redirect_stderr(log):
            raw = invite(self.root, self.host, self.port)
            payload = json.loads(raw)
            code = payload['code']
            self.assertRegex(code, '^[0-9a-f]{64}$')
            self.assertEqual(payload, dict(v=1, endpoint=f'https://{self.host}:{self.port}',
                                           pin=self.pin, code=code))
            self.assertNotIn(' ', raw)
            path = '/v2/pair'
            for bad in (dict(code=code, extra=1), b'{"code":"x","code":"y"}', {}):
                self.assertEqual(self.post(path, bad), (400, {}))
            for bad in (None, '0' * 64, 'A' * 64, 'x'):
                self.assertEqual(self.post(path, dict(code=bad)), (403, {}))
            with ThreadPoolExecutor(2) as pool:
                replies = list(pool.map(lambda _: self.post(path, dict(code=code)), range(2)))
            self.assertCountEqual(replies, [(200, dict(secret=self.secret, transport='poll')), (403, {})])
            self.assertEqual(self.post(path, dict(code=code)), (403, {}))
            self.assertNotIn(code.encode(), (self.root / 'pair.sqlite3').read_bytes())
            self.assertRegex(self.secret, '^[0-9a-f]{64}$')
            self.assertEqual(identity(self.root)[1], self.secret)
            new = json.loads(invite(self.root, self.host, self.port))
            self.assertEqual(new['pin'], self.pin)
            self.assertEqual(self.post(path, dict(code=new['code'])),
                             (200, dict(secret=self.secret, transport='poll')))
            sync = dict(registration=secrets.token_urlsafe(16), sources={})
            self.assertEqual(self.post('/v2/sync', sync, code), (403, {}))
            self.assertEqual(self.post('/v2/sync', sync, self.secret),
                             (200, dict(active=0, sources={}, changes={}, issues={})))
            self.assertEqual(self.post('/v1/test', {}, self.secret), (409, {}))
        self.assertEqual(log.getvalue(), '')

    @unittest.skipUnless(shutil.which('qrencode'), 'qrencode unavailable')
    def test_terminal_pairing(self):
        result = subprocess.run([sys.executable, '-B', '-c',
                                 'import docker_poll as d, sys; d.DATA = d.Path(sys.argv.pop(1)); d.main()',
                                 str(self.root), 'pair', self.host, str(self.port)],
                                capture_output=True, check=True, cwd=Path(__file__).parent)
        self.assertFalse(result.stderr)
        lines = result.stdout.splitlines()
        self.assertGreater(len(lines), 10)
        payload = json.loads(lines[-1])
        self.assertEqual(payload['pin'], self.pin)
        self.assertTrue(Pairing(self.root).consume(payload['code']))

    def test_expiry_and_replacement(self):
        pair = Pairing(self.root)
        self.assertFalse(pair.consume('0' * 64))
        old = pair.issue()
        current = pair.issue()
        self.assertEqual(self.post('/v2/pair', dict(code=old)), (403, {}))
        import time
        with patch('docker_poll.time.time', return_value=time.time() + TTL):
            self.assertEqual(self.post('/v2/pair', dict(code=current)), (403, {}))
        for host in ('user@host', 'a/b', 'host:1234', 'a\n'):
            with self.assertRaises(ValueError):
                invite(self.root, host, 8787)


class FcmDockerTests(LocalTLS):
    def setUp(self):
        super().setUp()
        fixture = tempfile.TemporaryDirectory()
        self.addCleanup(fixture.cleanup)
        self.directory = Path(fixture.name)
        self.project = self.directory / 'project.json'
        self.project.write_text('{"project":"fixture-demo"}')
        self.key = self.directory / 'sender.pem'
        subprocess.run(['openssl', 'genpkey', '-algorithm', 'RSA', '-out', self.key],
                       check=True, timeout=15, capture_output=True)

    def open_server(self):
        return create_server(self.root, self.directory, port=0, host='127.0.0.1')

    def test_fcm_device_handoff(self):
        self.start(self.open_server())
        self.check_device_handoff()

    def test_fcm_pair_sync_send_and_restart(self):
        self.start(self.open_server())
        expected = dict(transport='fcm', project='fixture-demo', secret=self.secret)
        log = io.StringIO()
        with redirect_stdout(log), redirect_stderr(log), patch('fcm_sender._post') as upstream:
            for _ in range(2):  # A mismatched client discarded the first response.
                qr = json.loads(invite(self.root, self.host, self.port))
                self.assertEqual(set(qr), {'v', 'endpoint', 'code', 'pin'})
                self.assertEqual(qr['pin'], self.pin)
                body = dict(code=qr['code'])
                self.assertEqual(self.post('/v2/pair', body), (200, expected))
                self.assertEqual(self.post('/v2/pair', body), (403, {}))
            registration = secrets.token_urlsafe(16)
            sync = dict(registration=registration, sources={})
            self.assertEqual(self.post('/v2/sync', sync, self.secret), (200, dict(active=0, sources={})))
            second = dict(sync, registration=secrets.token_urlsafe(16))
            self.assertEqual(self.post('/v2/sync', second, self.secret), (409, {}))
            upstream.assert_not_called()
            upstream.side_effect = [(200, dict(access_token='fixture', expires_in=900)),
                                    (200, dict(name='fixture-message'))]
            self.assertEqual(self.post('/v1/test', {}, self.secret), (202, {}))
            _, path, payload, _ = upstream.call_args.args
            self.assertEqual(path, '/v1/projects/fixture-demo/messages:send')
            self.assertEqual(json.loads(payload)['message']['fid'], registration)
            pin = self.pin
            self.server.shutdown()
            self.server.server_close()
            self.server.checker.db.close()
            self.start(self.open_server())
            self.assertEqual(pin, self.pin)
            self.assertEqual(self.post('/v2/sync', second, self.secret), (409, {}))
            self.assertEqual(self.post('/v2/sync', sync, self.secret)[0], 200)
            self.assertEqual(self.post('/v1/unsubscribe', {}, self.secret)[0], 200)
            self.assertEqual(self.post('/v2/sync', second, self.secret)[0], 200)
        self.assertEqual(log.getvalue(), '')

    def test_refuses_poll_volume_before_writing(self):
        with create_server(self.root, port=0, host='127.0.0.1') as server:
            server.checker.db.close()
        with self.assertRaises(SystemExit):
            self.open_server()
        self.assertFalse((self.root / 'project.sha256').exists())

    def test_invalid_configuration_is_silent_and_never_falls_back(self):
        with self.open_server() as server:
            server.checker.db.close()
        log = io.StringIO()
        with redirect_stdout(log), redirect_stderr(log), patch('fcm_sender._post') as upstream:
            def reject():
                with self.assertRaises(SystemExit) as error:
                    self.open_server()
                self.assertEqual(str(error.exception), 'Invalid follow configuration, signing key or data volume')

            for raw in ('{"project":"different-demo"}', '{"project":"bad!"}', '{}',
                        '{"project":"fixture-demo","extra":"sensitive"}',
                        '{"project":"fixture-demo","project":"fixture-demo"}', 'sensitive'):
                self.project.write_text(raw)
                reject()
            self.project.unlink()
            reject()
            self.project.write_text('{"project":"fixture-demo"}')
            self.key.write_text('sensitive')
            reject()
            self.key.unlink()
            reject()
            with self.assertRaises(SystemExit):
                create_server(self.root, port=0, host='127.0.0.1')
            upstream.assert_not_called()
        self.assertEqual(log.getvalue(), '')


class PollTests(unittest.TestCase):
    def test_all_sources_persist_without_push(self):
        ids = dict(picacg='a' * 24, copy_manga='book', baihehui='12', jm='45',
                   ehentai='123/0123456789')
        sources = {s: dict(ids=[book], token='t' * 16 if s == 'picacg' else '')
                   for s, book in ids.items()}
        body = dict(registration=secrets.token_urlsafe(16), sources=sources)
        now = 1700000000
        fetch = Mock(return_value=1)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)

        def start():
            worker = Checker(Path(tmp.name) / 'follow.db', fetch, None, lambda: now, other_fetch=fetch)
            self.addCleanup(worker.db.close)
            return worker

        worker = start()
        worker.sync_v2(body)
        worker.poll(lambda _: None)
        self.assertEqual(worker.sync_v2(body)['changes'], {})
        for version in (2, 3):
            now += INTERVAL
            fetch.return_value = version
            worker.poll(lambda _: None)
            self.assertEqual(worker.status()['pending'], 0)
            worker.db.close()
            worker = start()
            markers = {s: {book: now} for s, book in ids.items()}
            self.assertEqual(worker.sync_v2(body)['changes'], markers)
        now += INTERVAL
        worker.fetch = Mock(side_effect=SessionExpired())
        worker.poll(lambda _: None)
        result = worker.sync_v2(body)
        self.assertEqual(result['issues'], {'picacg': 'login'})
        self.assertTrue(result['sources']['picacg']['expired'])
        self.assertEqual(result['changes'], markers)
        self.assertEqual(worker.status()['pending'], 0)
        sources['picacg']['token'] = 'x' * 16
        self.assertEqual(worker.sync_v2(body)['issues'], {})
        worker.unsubscribe()
        self.assertEqual(worker.sync_v2(body)['changes'], {})
