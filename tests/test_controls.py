# --- Module Summary ---
# What: Exercise the phase and command policy for explicit Escape cancellation.
# Connects to: ControlsChecks.swift, DictationKeys.swift and HotKey.swift.
# Phase: 7 — implementation 2026-11-11.
# Decisions: B19; no microphone, event synthesis or global-key registration in the suite.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class ControlsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.binary = Path(cls.temp.name) / 'controls'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache'),
                                 *[str(ROOT / f'Sources/{name}.swift') for name in ('Domain', 'Interface', 'AppIdentity', 'Shortcut', 'DictationKeys', 'HotKey', 'WaveformDisplay')],
                                 str(ROOT / 'tests/ControlsChecks.swift'), '-o', str(cls.binary)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_check(self, mode):
        result = subprocess.run([str(self.binary), mode], capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_escape_only_during_active_operation(self):
        self.run_check('phases')

    def test_escape_and_start_stop_have_distinct_commands(self):
        self.run_check('commands')

    def test_string_rests_in_silence(self):
        self.run_check('string')

if __name__ == '__main__':
    unittest.main()
