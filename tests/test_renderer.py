# --- Module Summary ---
# What: Verify renderer preparation through synthetic callbacks without accessing desktop apps.
# Connects to: RendererAccess.swift, FieldAccess.swift and RendererChecks.swift.
# Phase: 8 — implementation 2026-11-11.
# Decisions: B20; preserve existing field safety and test expectations.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class RendererTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.binary = Path(cls.temp.name) / 'renderer'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path',
                                 str(ROOT / '.build/module-cache'), str(ROOT / 'Sources/RendererAccess.swift'),
                                 str(ROOT / 'tests/RendererChecks.swift'), '-o', str(cls.binary)],
                                capture_output=True, text=True)
        if result.returncode:
            cls.temp.cleanup()
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def scenario(self, name):
        result = subprocess.run([str(self.binary), name], capture_output=True, text=True, timeout=3)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_electron_preserves_existing_activation(self):
        self.scenario('electron')

    def test_chromium_requests_role_before_enhanced_interface(self):
        self.scenario('chromium')

    def test_native_application_is_unchanged(self):
        self.scenario('native')

    def test_failed_activation_is_retryable(self):
        self.scenario('failure')

    def test_success_is_cached_only_for_same_process_lifetime(self):
        self.scenario('lifetime')

    def test_unknown_start_date_is_not_cached(self):
        self.scenario('unknown')
