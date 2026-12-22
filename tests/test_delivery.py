# --- Module Summary ---
# What: Exercise background-write classification, blind eligibility and the latest-transcript failsafe.
# Connects to: DeliveryChecks.swift, DeliveryPolicy.swift, LatestTranscript.swift and Domain.swift.
# Phase: 9 — implementation 2026-12-07.
# Decisions: B21; synthetic text in a temporary project folder, no real fields or pasteboard.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class DeliveryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'delivery-checks'
        sources = [ROOT / 'Sources/Domain.swift', ROOT / 'Sources/Interface.swift', ROOT / 'Sources/AppFolder.swift', ROOT / 'Sources/AppIdentity.swift',
                   ROOT / 'Sources/DeliveryPolicy.swift',
                   ROOT / 'Sources/LatestTranscript.swift', ROOT / 'Sources/RendererAccess.swift',
                   ROOT / 'tests/DeliveryChecks.swift']
        result = subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(path) for path in sources] + ['-o', str(cls.executable)],
                                capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_check(self, *args):
        result = subprocess.run([str(self.executable), *args], capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_background_write_is_classified_safely(self):
        self.run_check('background')

    def test_blind_targets_exclude_secure_and_inert_controls(self):
        self.run_check('blind')

    def test_web_renderers_are_recognised(self):
        self.run_check('renderer')

    def test_latest_transcript_is_private_and_survives_restart(self):
        with tempfile.TemporaryDirectory(dir=ROOT / '.build') as project:
            self.run_check('latest', project)

if __name__ == '__main__':
    unittest.main()
