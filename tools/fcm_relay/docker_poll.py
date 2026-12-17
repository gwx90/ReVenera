"""Standalone single-device poll or FCM service and local pairing CLI."""
import argparse
from contextlib import closing
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import sqlite3
import ssl
import subprocess
import threading
import time

from checker import Checker, metadata
from fcm_sender import FcmSender
from private_server import PrivateServer, unique_object
from source_metadata import fetch_other

DATA = Path('/data')
FCM = Path('/run/follow-fcm')
PORT = 8787
TTL = 300


class Pairing:
    def __init__(self, root):
        self.path = root / 'pair.sqlite3'
        with closing(sqlite3.connect(self.path)) as db:
            db.execute('CREATE TABLE IF NOT EXISTS invite (id INTEGER PRIMARY KEY, digest BLOB, expires REAL)')

    def issue(self):
        code = secrets.token_hex(32)
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute('INSERT OR REPLACE INTO invite VALUES (1,?,?)',
                       (hashlib.sha256(code.encode()).digest(), time.time() + TTL))
        return code

    def consume(self, code):
        if not isinstance(code, str) or not re.fullmatch('[0-9a-f]{64}', code):
            return False
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute('BEGIN IMMEDIATE')
            row = db.execute('SELECT digest,expires FROM invite WHERE id=1').fetchone()
            if not row or time.time() >= row[1] or not hmac.compare_digest(
                    row[0], hashlib.sha256(code.encode()).digest()):
                return False
            db.execute('DELETE FROM invite')
        return True


def identity(root):
    cert, key, secret = root / 'https.crt', root / 'https.pem', root / 'secret'
    if not secret.exists():
        subprocess.run(['openssl', 'req', '-x509', '-newkey', 'ec',
                        '-pkeyopt', 'ec_paramgen_curve:prime256v1', '-nodes', '-days', '3650',
                        '-subj', '/CN=ReVenera', '-keyout', key, '-out', cert],
                       check=True, stderr=subprocess.DEVNULL)
        tmp = root / 'secret.tmp'
        tmp.write_text(secrets.token_hex(32))
        tmp.replace(secret)
    value = secret.read_text()
    if not re.fullmatch('[0-9a-f]{64}', value):
        raise ValueError('Invalid server secret')
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(cert, key)
    return context, value


def invite(root, host, port):
    if (not 1 <= port <= 65535 or len(host) > 253 or
            any(not re.fullmatch(r'[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?', label)
                for label in host.split('.'))):
        raise ValueError('Expected DNS name or IPv4 and valid port')
    der = ssl.PEM_cert_to_DER_cert((root / 'https.crt').read_text())
    return json.dumps(dict(v=1, endpoint=f'https://{host}:{port}',
                           pin=hashlib.sha256(der).hexdigest(), code=Pairing(root).issue()),
                      separators=(',', ':'))


def fcm_sender(directory, secret):
    config = json.loads((directory / 'project.json').read_bytes(), object_pairs_hook=unique_object)
    if not isinstance(config, dict) or config.keys() != {'project'}:
        raise ValueError()
    project = config['project']
    key = directory / 'sender.pem'
    sender = FcmSender(project, f'revenera-sender@{project}.iam.gserviceaccount.com',
                       str(key), secret)
    # Fail before listening, without requesting an OAuth token or logging key details.
    with key.open('rb') as stream:
        subprocess.run(['openssl', 'rsa', '-check', '-noout', '-passin', 'pass:'],
                       stdin=stream, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=5, check=True)
    return project, sender


def create_server(root, directory=None, *, port=PORT, host='0.0.0.0'):
    binding = root / 'project.sha256'
    if (directory is None and binding.exists()) or (
            directory is not None and not binding.exists() and
            any((root / name).exists() for name in ('follow.sqlite3', 'pair.sqlite3'))):
        raise SystemExit('Refusing to reuse another service volume')
    context, secret = identity(root)
    project = sender = None
    settings = (directory or root) / 'sources.json'
    try:
        config = json.loads(settings.read_bytes()) if settings.exists() else {}
        if not isinstance(config, dict):
            raise ValueError()
        if directory is not None:
            project, sender = fcm_sender(directory, secret)
            # A changed project must never inherit another project's phone or queued messages.
            digest = hashlib.sha256(project.encode()).hexdigest()
            if binding.exists():
                if binding.read_text() != digest:
                    raise ValueError()
            else:
                binding.write_text(digest)
    except (OSError, ValueError, RecursionError, subprocess.SubprocessError):
        raise SystemExit('Invalid follow configuration, signing key or data volume') from None
    checker = Checker(root / 'follow.sqlite3', lambda i, t: metadata(config, i, t), sender,
                      other_fetch=lambda s, i, t: fetch_other(config, s, i, t),
                      single_device=True)
    return PrivateServer(port, context, checker, secret, pairing=Pairing(root),
                         project=project, host=host)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['serve', 'serve-fcm', 'pair', 'health'])
    parser.add_argument('host', nargs='?')
    parser.add_argument('port', type=int, nargs='?', default=PORT)
    args = parser.parse_args()
    if args.command == 'pair':
        if not args.host:
            parser.error('host required')
        raw = invite(DATA, args.host, args.port)
        try:
            subprocess.run(['qrencode', '-t', 'ANSIUTF8'], input=raw.encode(), check=True)
        except (OSError, subprocess.CalledProcessError):
            print('QR unavailable. Copy the JSON below.')
        print(raw)
        return
    if args.command == 'health':
        import socket
        with socket.create_connection(('127.0.0.1', PORT), timeout=2):
            return
    with create_server(DATA, FCM if args.command == 'serve-fcm' else None) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        server.checker.run()


if __name__ == '__main__':
    main()
