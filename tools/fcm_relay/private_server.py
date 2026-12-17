"""Paired HTTPS endpoint and persistent follow worker. Run under systemd."""
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import ssl
import threading

from checker import Checker, DeviceConflict, SessionExpired, metadata
from fcm_sender import FcmSender, FcmError


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError()
    return result


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        # Never record externally supplied URLs, bodies, IDs or credentials.
        pass

    def reply(self, status, result=None):
        raw = json.dumps(result or {}).encode()
        self.send_response_only(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_POST(self):
        pairing = getattr(self.server, 'pairing', None)
        pair = self.path == '/v2/pair' and pairing is not None
        auth = self.headers.get_all('Authorization', [])
        authorized = pair or (len(auth) == 1 and hmac.compare_digest(
            auth[0].encode(), self.server.authorization))
        if not authorized and pairing is None:
            return self.reply(403)
        lengths = self.headers.get_all('Content-Length', [])
        if (len(lengths) != 1 or not lengths[0].isascii() or not lengths[0].isdigit()
                or len(lengths[0]) > 5 or int(lengths[0]) > 98304
                or 'Transfer-Encoding' in self.headers or self.headers.get_content_type() != 'application/json'):
            return self.reply(400 if authorized else 403)
        checker = self.server.checker
        try:
            raw = self.rfile.read(int(lengths[0]))
            # Drain bounded bodies before closing TLS to avoid resetting a 403 response.
            if not authorized:
                return self.reply(403)
            if len(raw) != int(lengths[0]):
                raise ValueError()
            data = json.loads(raw, object_pairs_hook=unique_object)
            if not isinstance(data, dict):
                raise ValueError()
            if pair:
                if set(data) != {'code'}:
                    raise ValueError()
                # Serialize redemption with sync/unsubscribe. Burn a valid code even
                # on conflict so it cannot be used later after the owner disconnects.
                with checker.transaction() as db:
                    accepted = pairing.consume(data['code'])
                    if accepted and db.execute('SELECT 1 FROM device').fetchone():
                        raise DeviceConflict()
                if not accepted:
                    return self.reply(403)
                if self.server.project is not None:
                    return self.reply(200, dict(secret=self.server.secret, transport='fcm',
                                                project=self.server.project))
                return self.reply(200, dict(secret=self.server.secret, transport='poll'))
            if self.path == '/v2/sync':
                return self.reply(200, checker.sync_v2(data))
            if self.path == '/v1/sync':
                count = checker.sync(data)
                return self.reply(200, {'active': count})
            if data:
                raise ValueError()
            if self.path == '/v1/unsubscribe':
                checker.unsubscribe()
                return self.reply(200)
            if self.path == '/v1/status':
                return self.reply(200, checker.status())
            if self.path == '/v1/test':
                return self.reply(202 if checker.preview() else 409)
            return self.reply(404)
        except DeviceConflict:
            return self.reply(409)
        except SessionExpired:
            return self.reply(409, {'expired': True})
        except (ValueError, RecursionError):
            return self.reply(400)
        except FcmError:
            return self.reply(502)


class PrivateServer(ThreadingHTTPServer):
    # Bound slow clients, including the TLS handshake, independently of polling.
    def __init__(self, port, context, checker, secret, *, pairing=None, project=None, host='0.0.0.0'):
        self.project = project
        self.pairing = pairing
        self.secret = secret
        self.context = context
        self.checker = checker
        self.authorization = ('Bearer ' + secret).encode()
        self.slots = threading.BoundedSemaphore(6)
        super().__init__((host, port), Handler)

    def process_request(self, request, client_address):
        if not self.slots.acquire(blocking=False):
            request.close()
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self.slots.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            request.settimeout(8)
            with self.context.wrap_socket(request, server_side=True) as tls:
                self.finish_request(tls, client_address)
        except (OSError, ValueError):
            pass
        except Exception:
            print('Failed to handle request', flush=True)
        finally:
            request.close()
            self.slots.release()


def main():
    cred = Path(os.environ['CREDENTIALS_DIRECTORY'])
    config = json.loads((cred / 'server.json').read_bytes())
    project, secret = config['project'], config['secret']
    sender = FcmSender(project, f'revenera-sender@{project}.iam.gserviceaccount.com',
                       str(cred / 'sender.pem'), secret)

    def other_fetch(source, comic_id, token):
        from source_metadata import fetch_other
        return fetch_other(config, source, comic_id, token)

    checker = Checker(Path(os.environ['STATE_DIRECTORY']) / 'follow.sqlite3',
                      lambda i, t: metadata(config, i, t), sender, other_fetch=other_fetch)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(cred / 'https.crt', cred / 'https.pem')
    with PrivateServer(config['port'], context, checker, secret) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        print('Follow worker and HTTPS listener ready', flush=True)
        checker.run()


if __name__ == '__main__':
    main()
