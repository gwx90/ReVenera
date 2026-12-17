"""FCM HTTP v1 for a server-local RSA PEM with its public key on a service account.

Grant only cloudmessaging.messages.create on the target project.
"""
import base64
import hmac
import json
import re
import subprocess
import threading
import time
from http.client import HTTPSConnection
from urllib.parse import urlencode

TOKEN_HOST = "oauth2.googleapis.com"
SCOPE = "https://www.googleapis.com/auth/firebase.messaging"


class FcmError(RuntimeError):
    """Safe to report without exposing credentials or upstream content."""


def _base64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _post(host, path, body, headers):
    # Direct HTTPS connections neither consult proxy variables nor follow redirects.
    connection = HTTPSConnection(host, timeout=8)
    try:
        connection.request("POST", path, body, headers)
        with connection.getresponse() as response:
            if response.status != 200:
                return response.status, None
            raw = response.read(65537)
            if len(raw) > 65536:
                raise FcmError("Oversized upstream response")
            result = json.loads(raw)
            if not isinstance(result, dict) or "error" in result:
                raise FcmError("Invalid upstream response")
            return 200, result
    finally:
        connection.close()


class FcmSender:
    def __init__(self, project: str, email: str, key_path: str, secret: str):
        if (not all(isinstance(s, str) for s in (project, email, key_path, secret))
                or not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", project)
                or not re.fullmatch(r"[a-z0-9.-]+@[a-z0-9.-]+\.gserviceaccount\.com", email)
                or not key_path or "\x00" in key_path
                or not re.fullmatch(r"[0-9a-f]{64}", secret)):
            raise ValueError("Invalid FCM configuration")
        self._path = f"/v1/projects/{project}/messages:send"
        self._email = email
        self._key_path = key_path
        self._secret = bytes.fromhex(secret)
        self._lock = threading.Lock()
        self._token = None
        self._expires = 0

    def _assertion(self):
        now = int(time.time())
        claims = {"iss": self._email, "scope": SCOPE, "iat": now, "exp": now + 300,
                  "aud": f"https://{TOKEN_HOST}/token"}
        header = _base64(b'{"alg":"RS256","typ":"JWT"}')
        payload = _base64(json.dumps(claims).encode())
        unsigned = f"{header}.{payload}"
        signature = subprocess.run(
            ["openssl", "dgst", "-sha256", "-passin", "pass:", "-sign", self._key_path,
             "-sigopt", "rsa_padding_mode:pkcs1"],
            input=unsigned.encode(), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            check=True, timeout=5,
        ).stdout
        return f"{unsigned}.{_base64(signature)}"

    def _access(self):
        with self._lock:
            start = time.monotonic()
            if self._token and start < self._expires:
                return self._token
            body = urlencode({"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
                              "assertion": self._assertion()}).encode()
            status, result = _post(TOKEN_HOST, "/token", body,
                                   {"Content-Type": "application/x-www-form-urlencoded"})
            if status != 200:
                raise FcmError("OAuth request rejected")
            token, lifetime = result.get("access_token"), result.get("expires_in")
            if (not isinstance(token, str) or not re.fullmatch(r"[A-Za-z0-9._~+/-]+=*", token)
                    or type(lifetime) is not int or lifetime <= 0
                    or result.get("token_type", "Bearer") != "Bearer"):
                raise FcmError("Invalid OAuth response")
            self._token = token
            self._expires = start + min(lifetime, 3600) - 60
            return token

    def send(self, registration: str, event_id: str, count: int) -> None:
        """Send an update (1..500) or an explicit preview (0)."""
        self._send(registration, event_id, count, "follow_v1")

    def session_expired(self, registration: str, event_id: str) -> None:
        self._send(registration, event_id, 0, "session_v1")

    def _send(self, registration, event_id, count, kind):
        if (not isinstance(registration, str) or not re.fullmatch(r"[A-Za-z0-9_-]{22}", registration)
                or not isinstance(event_id, str) or not re.fullmatch(r"[0-9a-f]{32}", event_id)
                or type(count) is not int or not 0 <= count <= 500):
            raise ValueError("Invalid FCM message")
        signed = f"{kind}\n{event_id}\n{count}".encode("utf-8")
        message = {
            "fid": registration,
            "data": {"kind": kind, "eventId": event_id, "count": str(count),
                     "signature": hmac.digest(self._secret, signed, "sha256").hex()},
            "android": {"priority": "HIGH", "ttl": "86400s" if count or kind == "session_v1" else "60s"},
        }
        body = json.dumps({"message": message}).encode()
        try:
            for _ in range(2):
                token = self._access()
                status, result = _post("fcm.googleapis.com", self._path, body, {
                    "Content-Type": "application/json", "Authorization": f"Bearer {token}",
                })
                if status != 401:
                    break
                with self._lock:
                    if self._token == token:
                        self._token = None
            if status != 200:
                raise FcmError("FCM request rejected")
            name = result.get("name")
            if not isinstance(name, str) or not name.strip():
                raise FcmError("Invalid FCM response")
        except FcmError:
            raise
        except Exception:
            # Discard even the exception context (paths, headers or response bytes).
            pass
        else:
            return
        raise FcmError("FCM signing or transport failure")
