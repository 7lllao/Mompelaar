# --- Module Summary ---
# What: Build offline Swift checks and exercise transcription errors without real audio.
# Connects to: Checks.swift, Domain.swift, WhisperRunner.swift, build.py and reference.py.
# Phase: 1 — implementation 2026-11-10.
# Decisions: B03; only synthetic temporary inputs.
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class AppTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.base = Path(cls.temp.name)
        cls.check = cls.base / 'checks'
        cache = ROOT / '.build/module-cache'
        subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(cache),
                        str(ROOT / 'Sources/SpeechLanguage.swift'),
                        str(ROOT / 'Sources/Domain.swift'), str(ROOT / 'Sources/Interface.swift'), str(ROOT / 'Sources/WhisperRunner.swift'),
                        str(ROOT / 'tests/Checks.swift'), '-o', str(cls.check)], check=True,
                       capture_output=True, text=True)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def test_caret_and_content_safety(self):
        result = subprocess.run([str(self.check)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('7 safety checks passed', result.stdout)
        reference = subprocess.run(['python3', str(ROOT / 'scripts/reference.py')],
                                   capture_output=True, text=True, timeout=60)
        self.assertEqual(reference.returncode, 0, reference.stderr)

    def run_process(self, kind, body):
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            root = Path(folder)
            binary, model, audio = root / 'fake', root / 'model', root / 'audio.wav'
            binary.write_text('#!/bin/sh\n' + body)
            binary.chmod(0o700)
            model.write_bytes(b'synthetic model')
            audio.write_bytes(b'synthetic audio')
            result = subprocess.run([str(self.check), kind, str(binary), str(model), str(audio),
                                     str(root / 'out')], capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_success_and_dutch_cli_contract(self):
        self.run_process('success', '''language=; output=
while [ "$#" -gt 0 ]; do
  case "$1" in -l) shift; language="$1";; -of) shift; output="$1";; esac
  shift
done
[ "$language" = nl ] || exit 2
printf 'Een synthetische test.\n' > "$output.txt"
''')

    def test_nonzero_exit(self):
        self.run_process('error', 'exit 3\n')

    def test_missing_output(self):
        self.run_process('error', 'printf \"\"\n')

    def test_timeout(self):
        self.run_process('timeout', 'exec /bin/sleep 5\n')

    def test_cancel(self):
        self.run_process('cancel', 'exec /bin/sleep 5\n')

    def test_missing_binary(self):
        result = subprocess.run([str(self.check), 'error', '/no-such-dic-binary',
                                 '/no-model', '/no-audio', str(self.base / 'no-out')],
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_microphone_level_feedback(self):
        result = subprocess.run([str(self.check), '--levels'], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('meter: 4 checks passed', result.stdout)

    def test_keyboard_text_contract(self):
        result = subprocess.run([str(self.check), '--typing'], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('typing: 10 checks passed', result.stdout)

    def test_app_build(self):
        result = subprocess.run(['python3', str(ROOT / 'scripts/build.py')],
                                capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stderr)
        app = ROOT / '.build/Mompelaar.app'
        for part in ['MacOS/Mompelaar', 'MacOS/StreamWorker', 'Resources/AppIcon.icns']:
            self.assertTrue((app / 'Contents' / part).is_file(), part)
        subprocess.run(['codesign', '--verify', '--deep', str(app)], check=True, capture_output=True)
        executable = app / 'Contents/MacOS/Mompelaar'
        before = executable.read_bytes()
        again = subprocess.run(['python3', str(ROOT / 'scripts/build.py')],
                               capture_output=True, text=True, timeout=120)
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertIn('hergebruikt', again.stdout)
        self.assertEqual(executable.read_bytes(), before)

if __name__ == '__main__':
    unittest.main()
