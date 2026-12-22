# --- Module Summary ---
# What: Serve the phone microphone page and accept recordings in parts, stored as one WAV per recording.
# Connects to: resources/telefoon/ (page files), a web server with https in front of it, and Sources/PhoneInbox.swift,
#              which reads runtime/telefoon/inbox/ in the folder of the app. The app has its own server;
#              this one is for a Mac where another program starts it: python3 -B scripts/telefoon_ontvanger.py
# Phase: 16 — folder and key of Mompelaar 2026-12-22 (phase 10 base 2026-12-16).
# Decisions: B23/B26; standard library only, loopback only, key from the Keychain, parts of at most 512 KiB
#            because a gateway can refuse requests above 1 MiB; no audio or text in logs.
import hmac
import itertools
import json
import os
import re
import struct
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAGE = ROOT / 'resources/telefoon'
SETTINGS = PAGE / 'instellingen.json'
# The same folder as Sources/AppFolder.swift: the app picks the recordings up there.
RUNTIME = Path.home() / 'Library/Application Support/Mompelaar/runtime/telefoon'
KEYCHAIN_SERVICE = 'nl.zhaozhou.mompelaar.telefoon'
KEYCHAIN_ACCOUNT = 'telefoon'
SAMPLE_RATE = 16000
BYTES_PER_SECOND = SAMPLE_RATE * 2
PART_PATH = re.compile(r'/api/opname/([a-z0-9]{12,40})/deel/(\d{1,5})')
DONE_PATH = re.compile(r'/api/opname/([a-z0-9]{12,40})/klaar')
DISCARD_PATH = re.compile(r'/api/opname/([a-z0-9]{12,40})/weg')
LIVE_NAME = 'meelezen.wav'
WAV_HEADER_BYTES = 44
STATIC = {
    '/': ('index.html', 'text/html; charset=utf-8'),
    '/teksten.js': ('teksten.js', 'text/javascript; charset=utf-8'),
    '/app.js': ('app.js', 'text/javascript; charset=utf-8'),
    '/opname.js': ('opname.js', 'text/javascript; charset=utf-8'),
    '/sw.js': ('sw.js', 'text/javascript; charset=utf-8'),
    '/manifest.webmanifest': ('manifest.webmanifest', 'application/manifest+json'),
    '/icoon-192.png': ('icoon-192.png', 'image/png'),
    '/icoon-512.png': ('icoon-512.png', 'image/png'),
}
PAGE_POLICY = ("default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
               "img-src 'self'; connect-src 'self'; worker-src 'self'; manifest-src 'self'")


class Refused(Exception):
    def __init__(self, status, message, extra=None):
        super().__init__(message)
        self.status, self.message, self.extra = status, message, extra or {}


def keychain_key():
    """Return the pairing key, or None while the Mac has not been paired yet."""
    command = ['/usr/bin/security', 'find-generic-password', '-s', KEYCHAIN_SERVICE,
               '-a', KEYCHAIN_ACCOUNT, '-w']
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return None
    key = result.stdout.strip()
    return key if result.returncode == 0 and key else None


def wav_header(data_bytes):
    return (b'RIFF' + struct.pack('<I', 36 + data_bytes) + b'WAVEfmt '
            + struct.pack('<IHHIIHH', 16, 1, 1, SAMPLE_RATE, BYTES_PER_SECOND, 2, 16)
            + b'data' + struct.pack('<I', data_bytes))


class Inbox:
    """Parts arrive in ontvangst/<id>/, where meelezen.wav grows along for recognition during speech.
    The parts remain the source: a completed recording is built from them and appears atomically in inbox/."""

    def __init__(self, runtime, max_part_bytes, max_parts):
        self.parts = runtime / 'ontvangst'
        self.inbox = runtime / 'inbox'
        self.max_part_bytes = max_part_bytes
        self.max_parts = max_parts
        self.lock = threading.Lock()
        for folder in (runtime, self.parts, self.inbox):
            folder.mkdir(parents=True, exist_ok=True, mode=0o700)

    def find(self, recording):
        matches = sorted(self.inbox.glob('*-' + recording + '.wav'))
        return matches[0] if matches else None

    def store_part(self, recording, index, data):
        if not 0 <= index < self.max_parts:
            raise Refused(400, 'Ongeldig deelnummer.')
        if not data or len(data) > self.max_part_bytes or len(data) % 2:
            raise Refused(400, 'Ongeldige deelgrootte.')
        with self.lock:
            if self.find(recording):
                return
            folder = self.parts / recording
            folder.mkdir(exist_ok=True, mode=0o700)
            target = folder / f'{index:05d}.pcm'
            temporary = folder / f'.{index:05d}.tmp'
            temporary.write_bytes(data)
            os.replace(temporary, target)
            self.extend_live(folder)

    def extend_live(self, folder):
        """Append the parts that follow on without a gap; resumes correctly after a restart or a partial write."""
        with open(folder / LIVE_NAME, 'ab') as output:
            if output.tell() == 0:
                output.write(wav_header(0))
            written, start = output.tell() - WAV_HEADER_BYTES, 0
            for index in itertools.count():
                part = folder / f'{index:05d}.pcm'
                if not part.is_file():
                    return
                end = start + part.stat().st_size
                if end > written:
                    output.write(part.read_bytes()[written - start:])
                    written = end
                start = end

    def discard(self, recording):
        """Cancelled on the phone: remove what this unfinished recording left here."""
        with self.lock:
            folder = self.parts / recording
            if folder.is_dir():
                for path in folder.iterdir():
                    path.unlink()
                folder.rmdir()

    def complete(self, recording, count):
        with self.lock:
            existing = self.find(recording)
            if existing:
                return (existing.stat().st_size - WAV_HEADER_BYTES) / BYTES_PER_SECOND
            if not 1 <= count <= self.max_parts:
                raise Refused(400, 'Ongeldig aantal delen.')
            folder = self.parts / recording
            files = [folder / f'{index:05d}.pcm' for index in range(count)]
            missing = [index for index, path in enumerate(files) if not path.is_file()]
            if missing:
                raise Refused(409, 'Er ontbreken delen.', {'ontbrekend': missing})
            if len(list(folder.glob('*.pcm'))) != count:
                raise Refused(409, 'Meer delen ontvangen dan opgegeven.')
            total = sum(path.stat().st_size for path in files)
            self.write_wav(recording, files, total)
            for path in files + [folder / LIVE_NAME]:
                path.unlink(missing_ok=True)
            folder.rmdir()
            return total / BYTES_PER_SECOND

    def write_wav(self, recording, files, total):
        name = time.strftime('%Y%m%d-%H%M%S') + '-' + recording + '.wav'
        temporary = self.inbox / ('.' + name + '.tmp')
        with open(temporary, 'wb') as output:
            output.write(wav_header(total))
            for path in files:
                output.write(path.read_bytes())
            output.flush()
            os.fsync(output.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, self.inbox / name)


class Handler(BaseHTTPRequestHandler):
    server_version = 'MompelaarTelefoon'
    sys_version = ''

    def do_GET(self):
        path = self.path.split('?', 1)[0]
        if path == '/api/status':
            return self.guarded(lambda: {'ok': True})
        if path not in STATIC:
            return self.reply_json(404, {'fout': 'Onbekende pagina.'})
        name, kind = STATIC[path]
        try:
            data = (self.server.page / name).read_bytes()
        except OSError:
            return self.reply_json(500, {'fout': 'Paginabestand ontbreekt.'})
        headers = {'Content-Type': kind, 'Cache-Control': 'no-cache', 'X-Dicteren': '1'}
        if name == 'index.html':
            headers['Content-Security-Policy'] = PAGE_POLICY
            headers['Permissions-Policy'] = 'microphone=(self)'
        self.reply(200, data, headers)

    def do_POST(self):
        path = self.path.split('?', 1)[0]
        part, done, discard = (pattern.fullmatch(path) for pattern in (PART_PATH, DONE_PATH, DISCARD_PATH))
        if part:
            return self.guarded(lambda: self.receive_part(part.group(1), int(part.group(2))))
        if done:
            return self.guarded(lambda: self.complete_recording(done.group(1)))
        if discard:
            return self.guarded(lambda: self.discard_recording(discard.group(1)))
        self.reply_json(404, {'fout': 'Onbekende actie.'})

    def receive_part(self, recording, index):
        self.server.inbox.store_part(recording, index, self.body(self.server.inbox.max_part_bytes))
        return {'ok': True}

    def complete_recording(self, recording):
        try:
            count = json.loads(self.body(1024) or b'{}').get('delen')
        except (ValueError, AttributeError):
            raise Refused(400, 'Ongeldige afronding.') from None
        if not isinstance(count, int):
            raise Refused(400, 'Aantal delen ontbreekt.')
        seconds = self.server.inbox.complete(recording, count)
        return {'opgeslagen': True, 'seconden': round(seconds, 1)}

    def discard_recording(self, recording):
        self.server.inbox.discard(recording)
        return {'ok': True}

    def body(self, limit):
        length = self.headers.get('Content-Length')
        if length is None or not length.isdigit():
            raise Refused(411, 'Lengte ontbreekt.')
        size = int(length)
        if size > limit:
            raise Refused(413, 'Verzoek te groot.')
        data = self.rfile.read(size)
        if len(data) != size:
            raise Refused(400, 'Verzoek onvolledig.')
        return data

    def guarded(self, action):
        try:
            self.authorize()
            self.reply_json(200, action())
        except Refused as refusal:
            self.reply_json(refusal.status, {'fout': refusal.message, **refusal.extra})
        except OSError:
            self.log_message('opslagfout bij %s', self.command)
            self.reply_json(500, {'fout': 'Opslaan op de Mac mislukt.'})

    def authorize(self):
        expected = self.server.key_provider()
        if expected is None:
            raise Refused(503, 'Nog niet gekoppeld. Kies op de Mac: menubalk → Telefoon koppelen…')
        given = self.headers.get('X-Sleutel', '')
        if not hmac.compare_digest(given.encode(), expected.encode()):
            time.sleep(self.server.refusal_delay)
            raise Refused(401, 'Sleutel klopt niet.')

    def reply_json(self, status, payload):
        data = json.dumps(payload).encode()
        self.reply(status, data, {'Content-Type': 'application/json', 'Cache-Control': 'no-store'})

    def reply(self, status, data, headers):
        self.send_response(status)
        for key, value in headers.items():
            self.send_header(key, value)
        self.send_header('Content-Length', str(len(data)))
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(data)

    def log_message(self, form, *args):
        # Paths and statuses only; bodies and keys never reach the log (W53).
        sys.stderr.write('telefoon-ontvanger: ' + (form % args) + '\n')


def create_server(port, runtime=RUNTIME, page=PAGE, key_provider=keychain_key,
                  max_part_bytes=524288, max_parts=2880, refusal_delay=0.5):
    server = ThreadingHTTPServer(('127.0.0.1', port), Handler)
    server.daemon_threads = True
    server.inbox = Inbox(runtime, max_part_bytes, max_parts)
    server.page = page
    server.key_provider = key_provider
    server.refusal_delay = refusal_delay
    return server


def main():
    try:
        settings = json.loads(SETTINGS.read_text())
        port = int(settings['poort'])
    except (OSError, ValueError, KeyError) as error:
        sys.stderr.write(f'telefoon-ontvanger: instellingen onleesbaar ({type(error).__name__})\n')
        return 1
    server = create_server(port, max_part_bytes=int(settings.get('max_deel_bytes', 524288)),
                           max_parts=int(settings.get('max_delen', 2880)))
    sys.stderr.write(f'telefoon-ontvanger: luistert op 127.0.0.1:{port}\n')
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == '__main__':
    sys.exit(main())
