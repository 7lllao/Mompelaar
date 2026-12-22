# --- Module Summary ---
# What: Verify preloaded Whisper starts before audio and safely consumes one completed recording.
# Connects to: PreloadChecks.swift, WhisperRunner.swift, Domain.swift and SpeechLanguage.swift.
# Phase: 3 — implementation 2026-11-10.
# Decisions: B11; synthetic child processes only, no model, microphone or user text.
from pathlib import Path
import json
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

FAKE = '''from pathlib import Path
import json, os, sys, time
args = sys.argv[1:]
output = args[args.index('-of') + 1]
assert args[args.index('-f') + 1] == '-'
assert args[args.index('-l') + 1] == 'en'
config = json.loads(Path(args[args.index('-m') + 1]).read_text())
with open(output + '.calls', 'a') as stream:
    stream.write(str(os.getpid()) + '\\n')
Path(output + '.started').touch()
if config.get('early'):
    sys.exit(7)
if config.get('premature'):
    Path(output + '.txt').write_text('synthetic result')
    sys.exit()
time.sleep(config.get('delay', 0))
Path(output + '.ready').touch()
if config.get('blocked'):
    time.sleep(10)
audio = sys.stdin.buffer.read()
Path(output + '.received').write_bytes(audio)
time.sleep(config.get('after', 0))
Path(output + '.txt').write_text('synthetic result')
'''

class PreloadTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.base = Path(cls.temp.name)
        cls.executable = cls.base / 'preload-checks'
        sources = ['Domain.swift', 'Interface.swift', 'SpeechLanguage.swift', 'WhisperRunner.swift']
        subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                       + [str(ROOT / 'Sources' / name) for name in sources]
                       + [str(ROOT / 'tests/PreloadChecks.swift'), '-o', str(cls.executable)],
                       capture_output=True, text=True, check=True)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def scenario(self, mode, config, *, large=False, expect_received=False):
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            base = Path(folder)
            binary = base / 'fake-whisper'
            binary.write_text('#!' + sys.executable + '\n' + FAKE)
            binary.chmod(0o700)
            model = base / 'model'
            model.write_text(json.dumps(config))
            audio = base / 'audio.wav'
            payload = bytes(range(256)) * (12000 if large else 32)
            audio.write_bytes(payload)
            output = base / 'transcript'
            result = subprocess.run([str(self.executable), mode, str(binary), str(model), str(audio), str(output)],
                                    capture_output=True, text=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(len(Path(str(output) + '.calls').read_text().splitlines()), 1)
            if expect_received:
                self.assertEqual(Path(str(output) + '.received').read_bytes(), payload)
            else:
                self.assertFalse(Path(str(output) + '.received').exists())

    def test_starts_before_stop_and_reuses_same_child(self):
        self.scenario('normal', {}, expect_received=True)

    def test_stop_during_loading_preserves_entire_audio(self):
        self.scenario('early-submit', {'delay': 0.4}, large=True, expect_received=True)

    def test_recording_does_not_spend_processing_deadline(self):
        self.scenario('deadline', {}, expect_received=True)

    def test_cancel_while_waiting_for_audio(self):
        self.scenario('cancel', {})

    def test_cancel_unblocks_a_full_audio_pipe(self):
        self.scenario('cancel-writer', {'blocked': True}, large=True)

    def test_child_failure_before_stop_is_reported(self):
        self.scenario('early-failure', {'early': True})

    def test_success_without_audio_is_rejected(self):
        self.scenario('early-failure', {'premature': True})

    def test_invalid_and_duplicate_audio_are_rejected(self):
        self.scenario('invalid', {}, expect_received=True)

    def test_processing_timeout_still_stops_child(self):
        self.scenario('timeout', {'after': 5}, expect_received=True)

if __name__ == '__main__':
    unittest.main()
