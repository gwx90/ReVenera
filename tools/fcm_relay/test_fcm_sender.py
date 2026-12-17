import base64
import hmac
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs

import fcm_sender

PROJECT = "test-project"
EMAIL = "sender@test-project.iam.gserviceaccount.com"
FID = "f" + "X" * 21
EVENT = "a4" * 16
SECRET = "0123456789abcdef" * 4
OAUTH = "oauth2." + "googleapis.com"
SUCCESS = {"name": "projects/test-project/messages/123"}


def response(data, status=200):
    stream = io.BytesIO(data if isinstance(data, bytes) else json.dumps(data).encode())
    stream.status = status
    return stream


def token(value="mock-access"):
    return response({"access_token": value, "expires_in": 3600, "token_type": "Bearer"})


def decode(value):
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))


class SenderTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.key = str(Path(directory.name) / "private.pem")
        cls.public = str(Path(directory.name) / "public.pem")
        subprocess.run(["openssl", "genpkey", "-algorithm", "RSA", "-out", cls.key],
                       capture_output=True, check=True, timeout=15)
        subprocess.run(["openssl", "pkey", "-in", cls.key, "-pubout", "-out", cls.public],
                       capture_output=True, check=True, timeout=5)

    def setUp(self):
        self.sender = fcm_sender.FcmSender(PROJECT, EMAIL, self.key, SECRET)
        mock = patch.object(fcm_sender, "HTTPSConnection")
        self.https = mock.start()
        self.addCleanup(mock.stop)
        self.http = self.https.return_value

    def test_real_signature_and_exact_payloads(self):
        self.http.getresponse.side_effect = [token(), response(SUCCESS), response(SUCCESS)]
        with patch("fcm_sender.time.time", return_value=1700000000):
            for count in (500, 0):
                self.assertIsNone(self.sender.send(FID, EVENT, count))
        self.assertEqual([c.args[0] for c in self.https.call_args_list],
                         [OAUTH, "fcm.googleapis.com", "fcm.googleapis.com"])
        for call in self.https.call_args_list:
            self.assertGreater(call.kwargs["timeout"], 0)
        auth, update, preview = self.http.request.call_args_list
        method, path, body, headers = auth.args
        self.assertEqual((method, path, headers), ("POST", "/token", {
            "Content-Type": "application/x-www-form-urlencoded"}))
        form = parse_qs(body.decode())
        assertion, = form.pop("assertion")
        self.assertEqual(form, {"grant_type": ["urn:ietf:params:oauth:grant-type:jwt-bearer"]})
        header, claims, signature = assertion.split(".")
        self.assertNotIn("=", assertion)
        self.assertEqual(json.loads(decode(header)), {"alg": "RS256", "typ": "JWT"})
        self.assertEqual(json.loads(decode(claims)), {
            "iss": EMAIL, "aud": "https://" + OAUTH + "/token",
            "scope": "https://www.googleapis.com/auth/firebase.messaging",
            "iat": 1700000000, "exp": 1700000300,
        })
        sig = Path(self.key).with_suffix(".sig")
        sig.write_bytes(decode(signature))
        subprocess.run(["openssl", "dgst", "-sha256", "-verify", self.public,
                        "-signature", str(sig)], input=f"{header}.{claims}".encode(),
                       capture_output=True, check=True, timeout=5)
        for request, count, ttl in ((update, "500", "86400s"), (preview, "0", "60s")):
            method, path, body, headers = request.args
            self.assertEqual((method, path), ("POST", "/v1/projects/test-project/messages:send"))
            self.assertEqual(headers, {"Authorization": "Bearer mock-access",
                                       "Content-Type": "application/json"})
            mac = hmac.new(bytes.fromhex(SECRET), "\n".join(["follow_v1", EVENT, count]).encode(),
                           "sha256").hexdigest()
            self.assertEqual(json.loads(body), {"message": {
                "fid": FID, "android": {"priority": "HIGH", "ttl": ttl},
                "data": {"kind": "follow_v1", "count": count, "eventId": EVENT,
                         "signature": mac},
            }})

    def test_validation_before_io(self):
        for secret in (SECRET.upper(), SECRET[:-1], "g" * 64, SECRET + "\n", None):
            with self.assertRaises(ValueError):
                fcm_sender.FcmSender(PROJECT, EMAIL, self.key, secret)
        for args in [(FID, EVENT, c) for c in (-1, 501, False, True, 0.0, "0", None)] + [
                (FID[:-1], EVENT, 1), (FID, EVENT.upper(), 1), (FID, EVENT + "\n", 1)]:
            with self.assertRaises(ValueError):
                self.sender.send(*args)
        self.https.assert_not_called()

    def test_refresh_before_expiration(self):
        self.http.getresponse.side_effect = [token(), response(SUCCESS), token("new"),
                                             response(SUCCESS)]
        with patch("fcm_sender.time.monotonic", return_value=10) as clock:
            self.sender.send(FID, EVENT, 1)
            clock.return_value = 3550
            self.sender.send(FID, EVENT, 1)
        self.assertEqual(self.http.request.call_args.args[3]["Authorization"], "Bearer new")

    def test_retry_auth_only_once(self):
        self.http.getresponse.side_effect = [token(), response({}, 401), token("new"),
                                             response({}, 401)]
        with self.assertRaises(fcm_sender.FcmError):
            self.sender.send(FID, EVENT, 1)
        self.assertEqual(self.http.request.call_count, 4)
        self.assertEqual(self.http.request.call_args.args[3]["Authorization"], "Bearer new")

    def test_upstream_failures_are_safe_and_not_replayed(self):
        for replies in ([response(SECRET, 307)], [response(b"bad")], [response({})],
                        [response({"access_token": SECRET, "expires_in": -1})],
                        [token(), response({}, 302)], [token(), response(SECRET, 503)],
                        [token(), response({"name": ""})], [token(), response(b"bad")],
                        [token(), TimeoutError(SECRET)]):
            sender = fcm_sender.FcmSender(PROJECT, EMAIL, self.key, SECRET)
            self.http.reset_mock()
            self.http.getresponse.side_effect = replies
            with self.assertRaises(fcm_sender.FcmError) as caught:
                sender.send(FID, EVENT, 1)
            self.assertEqual(self.http.request.call_count, len(replies))
            self.assertIsNone(caught.exception.__context__)
            for sensitive in (SECRET, FID, "mock-access", self.key):
                self.assertNotIn(sensitive, str(caught.exception))

    @patch("fcm_sender.subprocess.run")
    def test_signing_timeout(self, run):
        run.side_effect = subprocess.TimeoutExpired(SECRET, 5)
        with self.assertRaises(fcm_sender.FcmError) as caught:
            self.sender.send(FID, EVENT, 1)
        self.assertGreater(run.call_args.kwargs["timeout"], 0)
        self.assertIsNone(caught.exception.__context__)
        self.assertNotIn(SECRET, str(caught.exception))
        self.https.assert_not_called()


if __name__ == "__main__":
    unittest.main()
