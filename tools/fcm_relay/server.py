"""Small opt-in Cloud Run relay for ReVenera, with no device database."""
import hashlib
import json
import os
import re
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

METADATA = ("http://metadata.google.internal/computeMetadata/v1/instance/"
            "service-accounts/default/token")
MAX_BODY = 1024


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def send(project, registration, event):
    # Only the service identity attached to this container can send via FCM.
    http = build_opener(ProxyHandler({}), NoRedirect())
    credentials = Request(METADATA, headers={"Metadata-Flavor": "Google"})
    with http.open(credentials, timeout=2) as response:
        access = json.load(response)["access_token"]
    message = {
        "fid": registration,
        "data": {"eventId": event},
        "android": {"priority": "HIGH", "ttl": "60s"},
    }
    request = Request(
        f"https://fcm.googleapis.com/v1/projects/{project}/messages:send",
        data=json.dumps({"message": message}).encode(),
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {access}"},
    )
    with http.open(request, timeout=4) as response:
        return response.status == 200 and bool(json.load(response).get("name"))


class Relay:
    def __init__(self, project, devices):
        if not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", project):
            raise ValueError("Invalid GOOGLE_CLOUD_PROJECT")
        self.project = project
        self.devices = {d.strip().lower() for d in devices.split(",") if d.strip()}
        if not all(re.fullmatch(r"[a-f0-9]{64}", d) for d in self.devices):
            raise ValueError("Invalid REVENERA_FCM_DEVICES")
        self.lock = threading.Lock()
        self.last = {}

    def forward(self, body):
        try:
            data = json.loads(body.decode("utf-8"))
        except (ValueError, RecursionError):
            return 400
        if not isinstance(data, dict) or set(data) != {"registration", "eventId"}:
            return 400
        registration, event = data["registration"], data["eventId"]
        if (not isinstance(registration, str) or not isinstance(event, str)
                or not re.fullmatch(r"[a-zA-Z0-9_-]{22}", registration)
                or not re.fullmatch(r"[0-9a-f]{32}", event)):
            return 400
        digest = hashlib.sha256(registration.encode()).hexdigest()
        if digest not in self.devices:
            return 403
        # Bound storage to one slot per paired device. Android also checks that
        # the unpredictable event ID is pending and hasn't already been shown.
        with self.lock:
            now = time.monotonic()
            prior, when = self.last.get(digest, (None, float("-inf")))
            if now - when < 10 or (prior == event and now - when < 60):
                return 429
            self.last[digest] = event, now
        try:
            return 202 if send(self.project, registration, event) else 502
        except (OSError, ValueError, KeyError):
            return 502


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        # No request data, endpoints, credentials or FCM errors in logs.
        pass

    def do_POST(self):
        self.connection.settimeout(5)
        length = self.headers.get("Content-Length", "")
        if self.path != "/v1/updates":
            status = 404
        elif self.headers.get_content_type() != "application/json":
            status = 415
        elif ("Transfer-Encoding" in self.headers
              or len(self.headers.get_all("Content-Length", [])) != 1
              or not re.fullmatch(r"[0-9]{1,4}", length)
              or not 0 < int(length) <= MAX_BODY):
            status = 400
        else:
            body = self.rfile.read(int(length))
            status = self.server.relay.forward(body) if len(body) == int(length) else 400
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.end_headers()


if __name__ == "__main__":
    relay = Relay(os.environ["GOOGLE_CLOUD_PROJECT"], os.getenv("REVENERA_FCM_DEVICES", ""))
    with ThreadingHTTPServer(("0.0.0.0", int(os.getenv("PORT", "8080"))), Handler) as server:
        server.relay = relay
        server.serve_forever()
