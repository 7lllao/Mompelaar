# --- Module Summary ---
# What: Build PhoneChecks.swift and exercise the phone inbox queue and the pairing-key format.
# Connects to: PhoneChecks.swift, PhoneInbox.swift, PhoneKey.swift and Domain.swift.
# Phase: 10 — implementation 2026-12-16.
# Decisions: B23; synthetic files in a temporary project folder; the Keychain is never touched.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class PhoneTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'phone-checks'
        sources = [ROOT / 'Sources/Domain.swift', ROOT / 'Sources/Interface.swift', ROOT / 'Sources/AppFolder.swift', ROOT / 'Sources/AppIdentity.swift',
                   ROOT / 'Sources/PhoneInbox.swift',
                   ROOT / 'Sources/PhoneKey.swift', ROOT / 'tests/PhoneChecks.swift']
        result = subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(path) for path in sources] + ['-o', str(cls.executable)],
                                capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_check(self, *args):
        result = subprocess.run([str(self.executable), *args], capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_queue_takes_oldest_keeps_everything(self):
        with tempfile.TemporaryDirectory(dir=ROOT / '.build') as project:
            self.run_check('queue', project)

    def test_pairing_key_is_random_and_typeable(self):
        self.run_check('key')


if __name__ == '__main__':
    unittest.main()
