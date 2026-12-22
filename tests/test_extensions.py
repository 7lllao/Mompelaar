# --- Module Summary ---
# What: Exercise cross-app policy, fresh meters, language settings and native UI proof.
# Connects to: ExtensionChecks.swift, TargetPolicy.swift, LevelHistory.swift, SpeechLanguage.swift, WhisperRunner.swift and build.py.
# Phase: 2 — implementation 2026-11-10.
# Decisions: B07–B09; no user text, microphone or external packages.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class ExtensionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.base = Path(cls.temp.name)
        cls.executable = cls.base / 'extensions'
        sources = ['Domain.swift', 'Interface.swift', 'AppFolder.swift', 'AppIdentity.swift', 'Shortcut.swift', 'TargetPolicy.swift', 'LevelHistory.swift', 'SpeechLanguage.swift',
                   'WhisperRunner.swift', 'WhisperModels.swift', 'Preferences.swift']
        subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                       + [str(ROOT / 'Sources' / name) for name in sources]
                       + [str(ROOT / 'tests/ExtensionChecks.swift'), '-o', str(cls.executable)],
                       capture_output=True, text=True, check=True)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_check(self, *args):
        result = subprocess.run([str(self.executable), *args], capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_supported_and_rejected_fields(self):
        self.run_check('policy')

    def test_meter_clears_between_sessions(self):
        self.run_check('meter')

    def test_language_choices_and_persistence(self):
        self.run_check('language', str(self.base))

    def cli_language(self, code):
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            base = Path(folder)
            binary = base / 'fake'
            binary.write_text('''#!/bin/sh
language=; output=
while [ "$#" -gt 0 ]; do
  case "$1" in -l) shift; language="$1";; -of) shift; output="$1";; esac
  shift
done
[ "$language" = "''' + code + '''" ] || exit 2
printf 'synthetic result' > "$output.txt"
''')
            binary.chmod(0o700)
            (base / 'model').write_bytes(b'synthetic')
            (base / 'audio.wav').write_bytes(b'synthetic')
            self.run_check('runner', code, str(binary), str(base / 'model'), str(base / 'audio.wav'), str(base / 'out'))

    def test_auto_language_reaches_whisper(self):
        self.cli_language('auto')

    def test_fixed_language_reaches_whisper(self):
        self.cli_language('en')

    def test_native_compact_panel_and_reset(self):
        subprocess.run(['python3', str(ROOT / 'scripts/build.py')], check=True, capture_output=True, timeout=120)
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            binary = ROOT / '.build/Mompelaar.app/Contents/MacOS/Mompelaar'
            result = subprocess.run([str(binary), '--ui-proof', folder], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            for name in ['klaar', 'opname', 'opname-aangewezen', 'herkennen', 'melding', 'telefoon-lang',
                         'instellingen-history-nl', 'instellingen-model-en', 'welkom-keeping-nl', 'welkom-ready-en', 'icoon-opname',
                         'instellingen-phone-en', 'instellingen-phone-aan-nl', 'instellingen-phone-probleem-nl', 'welkom-pair-nl',
                         'hulp-telefoon-nl', 'hulp-telefoon-en']:
                self.assertTrue((Path(folder) / (name + '.png')).is_file(), name)

if __name__ == '__main__':
    unittest.main()
