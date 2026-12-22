# --- Module Summary ---
# What: Exercise the one-time paste and the return of the previous pasteboard contents.
# Connects to: PasteChecks.swift and PasteInput.swift.
# Phase: 11 — implementation 2026-12-22.
# Decisions: B25; a private pasteboard with synthetic text, never the real clipboard.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class PasteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'paste-checks'
        main = Path(cls.temp.name) / 'main.swift'
        main.write_text((ROOT / 'tests/PasteChecks.swift').read_text())   # top-level code needs this file name
        result = subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache'),
                                 str(ROOT / 'Sources/PasteInput.swift'), str(main), '-o', str(cls.executable)],
                                capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def scenario(self, mode):
        result = subprocess.run([str(self.executable), mode], capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_receiver_gets_text_and_clipboard_returns(self):
        self.scenario('pasted')

    def test_app_that_does_not_paste_is_noticed(self):
        self.scenario('ignored')

    def test_failed_shortcut_restores_at_once(self):
        self.scenario('refused')

    def test_newer_copy_is_never_overwritten(self):
        self.scenario('newer')

if __name__ == '__main__':
    unittest.main()
