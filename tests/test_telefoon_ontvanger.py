# --- Module Summary ---
# What: Exercise the phone receiver over real loopback HTTP: key checks, part limits and WAV assembly.
# Connects to: scripts/telefoon_ontvanger.py and resources/telefoon/.
# Phase: 12 — growing recording and cancel 2026-12-22 (phase 10 base 2026-12-16).
# Decisions: B23/B26; synthetic PCM in a temporary runtime folder, injected test key, no Keychain access.
import http.client
import importlib.util
import json
from pathlib import Path
import struct
import tempfile
import threading
import unittest

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location('telefoon_ontvanger', ROOT / 'scripts/telefoon_ontvanger.py')
receiver = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(receiver)
KEY = 'test-sleutel-1234'
RID = 'abcdef0123456789'


class ReceiverTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.runtime = Path(self.temp.name) / 'telefoon'
        self.key = KEY
        self.server = receiver.create_server(0, runtime=self.runtime, key_provider=lambda: self.key,
                                             max_part_bytes=64, max_parts=4, refusal_delay=0)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.temp.cleanup()

    def call(self, method, path, body=b'', key=KEY):
        connection = http.client.HTTPConnection('127.0.0.1', self.server.server_address[1], timeout=5)
        headers = {'X-Sleutel': key} if key is not None else {}
        connection.request(method, path, body=body, headers=headers)
        response = connection.getresponse()
        data = response.read()
        connection.close()
        return response.status, response, data

    def part(self, index, data, key=KEY):
        return self.call('POST', f'/api/opname/{RID}/deel/{index}', data, key)[0]

    def finish(self, count):
        status, _, data = self.call('POST', f'/api/opname/{RID}/klaar', json.dumps({'delen': count}).encode())
        return status, json.loads(data)

    def test_binds_to_loopback_only(self):
        self.assertEqual(self.server.server_address[0], '127.0.0.1')

    def test_missing_or_wrong_key_is_refused(self):
        self.assertEqual(self.part(0, b'\x01\x00', key=None), 401)
        self.assertEqual(self.part(0, b'\x01\x00', key='fout'), 401)
        self.assertEqual(self.call('GET', '/api/status', key='fout')[0], 401)
        self.assertFalse(any((self.runtime / 'ontvangst').iterdir()))

    def test_unpaired_mac_refuses_everything(self):
        self.key = None
        self.assertEqual(self.call('GET', '/api/status')[0], 503)
        self.assertEqual(self.part(0, b'\x01\x00'), 503)

    def test_parts_become_one_wav_in_the_inbox(self):
        first, second = bytes(range(64)), bytes(range(10))
        self.assertEqual(self.part(1, second), 200)
        self.assertEqual(self.part(0, first), 200)
        status, payload = self.finish(2)
        self.assertEqual(status, 200)
        self.assertTrue(payload['opgeslagen'])
        files = list((self.runtime / 'inbox').glob('*.wav'))
        self.assertEqual(len(files), 1)
        data = files[0].read_bytes()
        self.assertEqual(data[:4], b'RIFF')
        self.assertEqual(struct.unpack('<IHHIIHH', data[16:36]), (16, 1, 1, 16000, 32000, 2, 16))
        self.assertEqual(struct.unpack('<I', data[40:44])[0], 74)
        self.assertEqual(data[44:], first + second)
        self.assertEqual(files[0].stat().st_mode & 0o777, 0o600)
        self.assertFalse((self.runtime / 'ontvangst' / RID).exists())

    def test_repeated_finish_and_late_parts_do_not_duplicate(self):
        self.part(0, b'\x01\x00')
        self.assertEqual(self.finish(1)[0], 200)
        self.assertEqual(self.finish(1)[0], 200)
        self.assertEqual(self.part(0, b'\x02\x00'), 200)
        self.assertEqual(len(list((self.runtime / 'inbox').glob('*.wav'))), 1)
        self.assertFalse((self.runtime / 'ontvangst' / RID).exists())

    def test_missing_part_is_reported_and_can_be_resent(self):
        self.part(0, b'\x01\x00')
        status, payload = self.finish(2)
        self.assertEqual((status, payload['ontbrekend']), (409, [1]))
        self.assertFalse(list((self.runtime / 'inbox').glob('*.wav')))
        self.part(1, b'\x02\x00')
        self.assertEqual(self.finish(2)[0], 200)

    def live(self):
        return (self.runtime / 'ontvangst' / RID / 'meelezen.wav').read_bytes()

    def test_recording_grows_along_in_order_without_gaps(self):
        first, second, third = bytes([1]) * 10, bytes([2]) * 6, bytes([3]) * 64
        self.part(0, first)
        self.assertEqual(self.live(), receiver.wav_header(0) + first)
        self.part(2, third)
        self.assertEqual(self.live()[44:], first)
        self.part(1, second)
        self.part(1, second)
        self.assertEqual(self.live()[44:], first + second + third)

    def test_growing_recording_repairs_a_partial_write(self):
        self.part(0, bytes([1]) * 10)
        path = self.runtime / 'ontvangst' / RID / 'meelezen.wav'
        path.write_bytes(path.read_bytes()[:-4])
        self.part(1, bytes([2]) * 6)
        self.assertEqual(self.live()[44:], bytes([1]) * 10 + bytes([2]) * 6)

    def test_open_growing_recording_stays_readable_after_completion(self):
        self.part(0, bytes([1]) * 10)
        with open(self.runtime / 'ontvangst' / RID / 'meelezen.wav', 'rb') as reader:
            reader.read()
            self.part(1, bytes([2]) * 6)
            self.assertEqual(self.finish(2)[0], 200)
            self.assertEqual(reader.read(), bytes([2]) * 6)
        self.assertFalse((self.runtime / 'ontvangst' / RID).exists())

    def test_cancelled_recording_leaves_nothing_and_never_touches_a_finished_one(self):
        discard = f'/api/opname/{RID}/weg'
        self.part(0, b'\x01\x00')
        self.assertEqual(self.call('POST', discard, key='fout')[0], 401)
        self.assertEqual(self.call('POST', discard)[0], 200)
        self.assertFalse((self.runtime / 'ontvangst' / RID).exists())
        self.assertEqual(self.call('POST', discard)[0], 200)
        self.part(0, b'\x01\x00')
        self.finish(1)
        self.assertEqual(self.call('POST', discard)[0], 200)
        self.assertEqual(len(list((self.runtime / 'inbox').glob('*.wav'))), 1)

    def test_invalid_parts_and_paths_are_refused(self):
        self.assertEqual(self.part(0, b'\x01'), 400)
        self.assertEqual(self.part(0, bytes(66)), 413)
        self.assertEqual(self.part(4, b'\x01\x00'), 400)
        self.assertEqual(self.call('POST', '/api/opname/..%2F..%2Fx/deel/0', b'\x01\x00')[0], 404)
        self.assertEqual(self.call('POST', '/api/opname/ABCDEF0123456789/deel/0', b'\x01\x00')[0], 404)
        self.assertEqual(self.call('GET', '/../scripts/telefoon_ontvanger.py')[0], 404)

    def test_page_is_served_with_microphone_policy(self):
        status, response, _ = self.call('GET', '/', key=None)
        self.assertEqual(status, 200)
        self.assertIn("script-src 'self'", response.getheader('Content-Security-Policy'))
        self.assertEqual(response.getheader('Permissions-Policy'), 'microphone=(self)')
        self.assertEqual(response.getheader('X-Dicteren'), '1')   # sw.js caches only these responses
        for path in receiver.STATIC:
            self.assertEqual(self.call('GET', path, key=None)[0], 200, path)


if __name__ == '__main__':
    unittest.main()
