# --- Module Summary ---
# What: Check the rules for shortcuts, and that a second dictation app cannot claim the same keys.
# Connects to: ShortcutChecks.swift, Shortcut.swift, HotKey.swift and Preferences.swift.
# Phase: 16 — implementation 2026-12-22.
# Decisions: B34; two processes ask for one unused combination, no key is pressed or imitated.
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ['Domain', 'Interface', 'AppFolder', 'AppIdentity', 'Shortcut', 'SpeechLanguage', 'WhisperRunner', 'WhisperModels', 'Preferences',
           'DictationKeys', 'HotKey']


class ShortcutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'shortcut'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(ROOT / f'Sources/{name}.swift') for name in SOURCES]
                                + [str(ROOT / 'tests/ShortcutChecks.swift'), '-o', str(cls.executable)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_check(self, *arguments):
        result = subprocess.run([str(self.executable), *arguments], capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_only_shortcuts_that_leave_other_apps_alone(self):
        self.run_check('rules')

    def test_shortcuts_of_macos_are_recognised(self):
        self.run_check('system')

    def test_choice_is_stored_and_checked(self):
        self.run_check('stored', str(Path(self.temp.name) / 'settings.json'))

    def test_one_app_at_a_time(self):
        first = subprocess.Popen([str(self.executable), 'hold', '1.5'], stdout=subprocess.PIPE, text=True)
        self.assertEqual(first.stdout.readline().strip(), 'taken')
        self.assertEqual(self.run_check('hold', '0'), 'refused')
        first.communicate(timeout=10)
        self.assertEqual(first.returncode, 0)
        self.assertEqual(self.run_check('hold', '0'), 'taken')


if __name__ == '__main__':
    unittest.main()
