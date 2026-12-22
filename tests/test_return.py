# --- Module Summary ---
# What: Verify retained-target focus restoration without real windows or user text.
# Connects to: ReturnChecks.swift, TargetReturn.swift and Domain.swift.
# Phase: 4 — implementation 2026-11-10.
# Decisions: B13; test lifecycle and unsafe return rejection with synthetic destinations.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class ReturnTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'return-checks'
        sources = [ROOT / 'Sources/Domain.swift', ROOT / 'Sources/Interface.swift', ROOT / 'Sources/TargetReturn.swift', ROOT / 'tests/ReturnChecks.swift']
        result = subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(path) for path in sources] + ['-o', str(cls.executable)],
                                capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def scenario(self, mode):
        result = subprocess.run([str(self.executable), mode], capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_already_active_does_not_request_activation(self):
        self.scenario('active')

    def test_later_target_does_not_replace_original(self):
        self.scenario('original')

    def test_changed_content_blocks_return(self):
        self.scenario('changed')

    def test_content_change_during_return_blocks_input(self):
        self.scenario('changed-later')

    def test_failed_activation_reports_failure(self):
        self.scenario('refused')

    def test_focus_timeout_is_bounded(self):
        self.scenario('timeout')

    def test_cancel_prevents_queued_focus_actions(self):
        self.scenario('cancel')

    def test_caret_returns_to_original_insertion_position(self):
        self.scenario('caret')

if __name__ == '__main__':
    unittest.main()
