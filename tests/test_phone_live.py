# --- Module Summary ---
# What: Send synthetic phone recordings over HTTP and verify that the Mac recognises them while they come in.
# Connects to: telefoon_ontvanger.py, PhoneLiveChecks.swift, PhoneRecognition.swift, StreamWorker.cpp and stream_stub/.
# Phase: 12 — implementation 2026-12-22.
# Decisions: B26; real receiver, worker and queue with a stub model; temporary folders, no Keychain.
import http.client
import importlib.util
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location('telefoon_ontvanger', ROOT / 'scripts/telefoon_ontvanger.py')
receiver = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(receiver)
TONE = struct.pack('<hh', 8000, -8000) * 8000   # one second
SILENCE = bytes(32000)
SPEECH = [TONE, TONE * 4, TONE * 4, SILENCE + TONE * 3, TONE * 2]
CLI = ("import pathlib,sys\nsys.stdin.buffer.read()\n"
       "pathlib.Path(sys.argv[sys.argv.index('-of')+1]+'.txt').write_text('volledige opname')\n")


class PhoneLiveTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.built = Path(cls.temp.name)
        names = ['Domain', 'Interface', 'AppFolder', 'AppIdentity', 'SpeechLanguage', 'WhisperRunner', 'Recognition', 'PhoneInbox', 'PhoneRecognition']
        commands = [['clang++', '-std=c++17', '-I', str(ROOT / 'tests/stream_stub'), str(ROOT / 'Worker/StreamWorker.cpp'),
                     '-o', str(cls.built / 'worker')],
                    ['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                    + [str(ROOT / f'Sources/{name}.swift') for name in names]
                    + [str(ROOT / 'tests/PhoneLiveChecks.swift'), '-o', str(cls.built / 'phone-live')]]
        for child in [subprocess.Popen(command, stderr=subprocess.PIPE, text=True) for command in commands]:
            _, errors = child.communicate()
            if child.returncode:
                raise RuntimeError(errors)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def setUp(self):
        folder = tempfile.TemporaryDirectory(dir=self.built)
        self.addCleanup(folder.cleanup)
        self.project = Path(folder.name)
        (self.project / 'worker').write_bytes((self.built / 'worker').read_bytes())
        (self.project / 'cli').write_text(f'#!{sys.executable}\n{CLI}')
        (self.project / 'model').write_bytes(b'model')
        for name in ['worker', 'cli']:
            (self.project / name).chmod(0o700)
        self.runtime = self.project / 'runtime/telefoon'
        self.server = receiver.create_server(0, runtime=self.runtime, key_provider=lambda: 'sleutel', refusal_delay=0)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def app(self, recordings=1):
        return subprocess.Popen([self.built / 'phone-live', self.project, self.project, str(recordings)],
                                stdout=subprocess.PIPE, text=True)

    def send(self, path, body=b''):
        connection = http.client.HTTPConnection('127.0.0.1', self.server.server_address[1], timeout=5)
        connection.request('POST', '/api/opname/' + path, body=body, headers={'X-Sleutel': 'sleutel'})
        response = connection.getresponse()
        self.assertEqual(response.status, 200, response.read())
        connection.close()

    def speak(self, recording, parts):
        for index, part in enumerate(parts):
            self.send(f'{recording}/deel/{index}', part)

    def finish(self, recording, parts):
        self.send(recording + '/klaar', json.dumps({'delen': len(parts)}).encode())

    def until(self, condition, label):
        deadline = time.monotonic() + 8
        while not condition():
            self.assertLess(time.monotonic(), deadline, label)
            time.sleep(0.02)

    def workers(self):
        found = subprocess.run(['pgrep', '-f', str(self.project / 'worker')], capture_output=True, text=True)
        return [int(pid) for pid in found.stdout.split()]

    def result(self, app):
        output, _ = app.communicate(timeout=25)
        self.assertEqual(app.returncode, 0, output)
        return output.splitlines()

    def test_pieces_are_recognised_before_the_phone_stops(self):
        app = self.app()
        self.speak('a' * 20, SPEECH)
        self.until((self.project / 'model.pieces').exists, 'recognition during speech')
        self.assertEqual(list((self.runtime / 'inbox').glob('*.wav')), [])
        self.finish('a' * 20, SPEECH)
        self.assertEqual(self.result(app), ['vroeg|Deel 1. Deel 2.'])
        kept = sorted(path.suffix for path in (self.runtime / 'klaar').iterdir())
        self.assertEqual(kept, ['.txt', '.wav'])
        self.assertEqual(list((self.runtime / 'verwerken').iterdir()), [])

    def test_recording_that_arrived_earlier_is_recognised_in_pieces_too(self):
        self.speak('b' * 20, SPEECH)
        self.finish('b' * 20, SPEECH)
        self.assertEqual(self.result(self.app()), ['achteraf|Deel 1. Deel 2.'])

    def test_cancel_on_the_phone_stops_recognition_and_the_next_recording_works(self):
        app = self.app()
        self.speak('c' * 20, SPEECH[:2])
        self.until(self.workers, 'recognition started')
        self.send('c' * 20 + '/weg')
        self.until(lambda: not self.workers(), 'recognition stopped')
        self.speak('d' * 20, SPEECH)
        self.until((self.project / 'model.pieces').exists, 'next recognition started')
        self.finish('d' * 20, SPEECH)
        self.assertEqual(self.result(app), ['vroeg|Deel 1. Deel 2.'])

    def test_failed_early_attempt_costs_no_text(self):
        app = self.app()
        self.speak('e' * 20, SPEECH[:2])
        self.until(self.workers, 'recognition started')
        for pid in self.workers():
            subprocess.run(['kill', str(pid)], check=True)
        self.until(lambda: not self.workers(), 'recognition ended')
        time.sleep(0.2)
        self.send('e' * 20 + '/deel/2', SPEECH[2])
        self.finish('e' * 20, SPEECH[:3])
        self.assertEqual(self.result(app), ['achteraf|Deel 1.'])


if __name__ == '__main__':
    unittest.main()
