import io
import json
from email.message import Message
from types import SimpleNamespace
import unittest
from unittest.mock import Mock

from checker import Checker, SessionExpired
from private_server import Handler


class HandlerTests(unittest.TestCase):
    def setUp(self):
        self.checker = Checker(':memory:', Mock(side_effect=SessionExpired()), Mock())
        self.addCleanup(self.checker.db.close)
        self.fid = 'd' * 22

    def post(self, path, body, auth='Bearer fake'):
        raw = body if isinstance(body, bytes) else json.dumps(body).encode()
        handler = Handler.__new__(Handler)
        handler.server = SimpleNamespace(authorization=b'Bearer fake', checker=self.checker)
        handler.path = path
        handler.request_version = 'HTTP/1.1'
        handler.headers = Message()
        handler.headers['Authorization'] = auth
        handler.headers['Content-Type'] = 'application/json'
        handler.headers['Content-Length'] = str(len(raw))
        handler.rfile = io.BytesIO(raw)
        handler.wfile = io.BytesIO()
        handler.do_POST()
        headers, payload = handler.wfile.getvalue().split(b'\r\n\r\n')
        return int(headers.split()[1]), json.loads(payload)

    def test_v1_and_v2_expiry_status_and_unsubscribe(self):
        entry = dict(ids=['a' * 24], token='x' * 16)
        legacy = dict(registration=self.fid, **entry)
        self.assertEqual(self.post('/v1/sync', legacy), (200, {'active': 1}))
        self.checker.poll()
        self.assertEqual(self.post('/v1/sync', legacy), (409, {'expired': True}))
        body = dict(registration=self.fid, sources=dict(picacg=entry, baihehui=dict(ids=['1'], token='')))
        result = dict(active=2, sources=dict(picacg=dict(active=1, expired=True, failed=1),
                                             baihehui=dict(active=1, expired=False, failed=0)))
        self.assertEqual(self.post('/v2/sync', body), (200, result))
        status, data = self.post('/v1/status', {})
        self.assertEqual(status, 200)
        self.assertEqual({key: data[key] for key in result}, result)
        self.assertEqual(self.post('/v1/test', {}), (202, {}))
        self.assertEqual(self.post('/v1/unsubscribe', {}), (200, {}))
        self.assertEqual(self.post('/v1/test', {}), (409, {}))
        self.assertEqual(self.checker.status()['sources'], {})

    def test_exact_shape_auth_and_body_limit(self):
        path = '/v2/sync'
        valid = dict(registration=self.fid, sources={})
        self.assertEqual(self.post(path, valid, 'bad')[0], 403)
        duplicate = json.dumps(valid)[:-1].encode() + b', "sources":{}}'
        for bad in (duplicate, [], {}, dict(valid, extra=1), dict(valid, registration=False),
                    dict(valid, registration=self.fid[:-1]), dict(valid, sources=None)):
            self.assertEqual(self.post(path, bad)[0], 400)
        ids = [str(i).zfill(150) for i in range(500)]
        valid['sources']['copy_manga'] = dict(ids=ids, token='')
        raw = json.dumps(valid).encode().ljust(98304)
        self.assertEqual(self.post(path, raw + b' ')[0], 400)
        self.assertEqual(self.post(path, raw), (200, dict(active=500, sources=dict(
            copy_manga=dict(active=500, expired=False, failed=0)))))
        self.assertEqual(self.post(path, dict(registration=self.fid, sources={})),
                         (200, dict(active=0, sources={})))
