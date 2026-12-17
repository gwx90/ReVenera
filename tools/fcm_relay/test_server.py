import hashlib
import io
import json
import threading
import unittest
from http.client import HTTPConnection
from unittest.mock import patch

import server

FID = "f" + "X" * 21
SHA = hashlib.sha256(FID.encode()).hexdigest()
EVENT = "a4" * 16
BODY = json.dumps({"registration": FID, "eventId": EVENT}).encode()


class RelayTest(unittest.TestCase):
    def setUp(self):
        self.relay = server.Relay("test-project", SHA)

    @patch("server.send")
    def test_fail_closed(self, send):
        for payload in (b"", b"[]", b'{"registration":null}', BODY.replace(b"a4", b"__"),
                        BODY[:-1] + b', "title":"ignore"}'):
            self.assertEqual(self.relay.forward(payload), 400)
        self.assertEqual(self.relay.forward(BODY.replace(b"X", b"x")), 403)
        self.assertEqual(server.Relay("test-project", "").forward(BODY), 403)
        send.assert_not_called()

    @patch("server.send", return_value=True)
    def test_only_send_once(self, send):
        self.assertEqual(self.relay.forward(BODY), 202)
        self.assertEqual(self.relay.forward(BODY), 429)
        self.assertEqual(self.relay.forward(BODY.replace(b"a4", b"12")), 429)
        send.assert_called_once_with("test-project", FID, EVENT)

    @patch("server.send", side_effect=TimeoutError)
    def test_upstream_error(self, send):
        self.assertEqual(self.relay.forward(BODY), 502)

    @patch("server.build_opener")
    def test_fcm_v1_data_only(self, build):
        response = io.BytesIO(b'{"name":"projects/test-project/messages/fake"}')
        response.status = 200
        http = build.return_value
        http.open.side_effect = [io.BytesIO(b'{"access_token":"example"}'), response]
        self.assertEqual(self.relay.forward(BODY), 202)
        metadata, fcm = [c.args[0] for c in http.open.call_args_list]
        self.assertEqual(metadata.full_url, server.METADATA)
        self.assertEqual(fcm.get_header("Authorization"), "Bearer example")
        self.assertEqual(fcm.full_url, "https://fcm.googleapis.com/v1/projects/test-project/messages:send")
        self.assertEqual(json.loads(fcm.data)["message"], {
            "fid": FID, "data": {"eventId": EVENT},
            "android": {"priority": "HIGH", "ttl": "60s"},
        })

    @patch("server.send", return_value=True)
    def test_http_contract(self, send):
        with server.ThreadingHTTPServer(("127.0.0.1", 0), server.Handler) as app:
            app.relay = self.relay
            thread = threading.Thread(target=app.serve_forever)
            thread.start()
            try:
                for path, body, status in [
                    ("/other", BODY, 404), ("/v1/updates", b"x" * 1025, 400),
                    ("/v1/updates", BODY, 202),
                ]:
                    client = HTTPConnection(*app.server_address, timeout=2)
                    client.request("POST", path, body, {"Content-Type": "application/json"})
                    with client.getresponse() as response:
                        self.assertEqual(response.status, status)
                        self.assertEqual(response.read(), b"")
                    client.close()
            finally:
                app.shutdown()
                thread.join()


if __name__ == "__main__":
    unittest.main()
