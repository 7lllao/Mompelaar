# --- Module Summary ---
# What: Exercise final-only long recording delivery and compatibility policy with synthetic fixtures.
# Connects to: CompatibilityChecks.swift, WhisperRunner.swift, TargetPolicy.swift and AudioCapture.swift.
# Phase: 6 — implementation 2026-11-11.
# Decisions: B17/B18; preserve earlier short-file and field contracts unchanged.
from pathlib import Path
import hashlib
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class CompatibilityTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.base = Path(cls.temp.name)
        cls.binary = cls.base / 'compatibility'
        sources = ['Domain.swift', 'Interface.swift', 'AppFolder.swift', 'AppIdentity.swift', 'SpeechLanguage.swift', 'WhisperRunner.swift', 'TargetPolicy.swift',
                   'AudioCapture.swift', 'RecoveryFiles.swift']
        compiled = subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                  + [str(ROOT / 'Sources' / name) for name in sources]
                                  + [str(ROOT / 'tests/CompatibilityChecks.swift'), '-o', str(cls.binary)],
                                  capture_output=True, text=True)
        if compiled.returncode:
            raise RuntimeError(compiled.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def scenario(self, mode):
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            root = Path(folder)
            audio = root / 'audio.wav'
            payload = bytes(range(256)) * 24000
            audio.write_bytes(payload)
            model = root / 'model'
            model.write_bytes(b'fixture')
            output = root / 'out'
            cli = root / 'cli'
            cli.write_text('#!' + sys.executable + '''
import hashlib,pathlib,sys,time
args=sys.argv[1:]; out=args[args.index('-of')+1]
if ''' + repr(mode) + ''' == 'cancel': time.sleep(10)
h=hashlib.sha256()
while True:
    block=sys.stdin.buffer.read(65536)
    if not block: break
    h.update(block)
pathlib.Path(out+'.sha256').write_text(h.hexdigest())
pathlib.Path(out+'.txt').write_text('Complete synthetische opname.')
''')
            cli.chmod(0o700)
            result = subprocess.run([str(self.binary), mode, str(cli), str(model), str(audio), str(output), str(root)],
                                    capture_output=True, text=True, timeout=9)
            self.assertEqual(result.returncode, 0, result.stderr)
            if mode == 'long':
                self.assertEqual(Path(str(output)+'.sha256').read_text(), hashlib.sha256(payload).hexdigest())

    def test_complete_audio_above_previous_size_and_duration_limit(self):
        self.scenario('long')

    def test_cancel_long_blocked_input_settles(self):
        self.scenario('cancel')

    def test_keyboard_fields_and_secure_readonly_exclusions(self):
        self.scenario('policy')

    def test_recognized_session_survives_uncertain_delivery(self):
        self.scenario('delivery')

    def test_failed_audio_retained_but_temporary_audio_cleaned(self):
        self.scenario('retain')

if __name__ == '__main__':
    unittest.main()
