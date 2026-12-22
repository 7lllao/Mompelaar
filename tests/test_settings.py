# --- Module Summary ---
# What: Check settings, history and models, and that every visible text has a complete translation.
# Connects to: SettingsChecks.swift, Sources/*.swift, resources/*.lproj and build.py.
# Phase: 14 — implementation 2026-12-22.
# Decisions: B29; a new language is accepted only when no text is missing or left over.
from pathlib import Path
import json
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ['Domain', 'Interface', 'AppFolder', 'AppIdentity', 'Shortcut', 'SpeechLanguage', 'WhisperRunner', 'WhisperModels', 'Preferences', 'History', 'AppMenu']
TEXT = r'"((?:[^"\\]|\\.)*)"'
PLACEHOLDER = r'%(?:ld|@)'


def code_texts():
    """Every literal inside L(...), including both sides of a choice such as L(blind ? "a" : "b", name)."""
    found = {text for path in (ROOT / 'Sources').glob('ModelDownload.swift') for text in re.findall('summary: ' + TEXT, path.read_text())}
    for path in (ROOT / 'Sources').glob('*.swift'):
        code = '\n'.join(line for line in path.read_text().splitlines() if not line.strip().startswith('//'))
        found.update(re.findall(r'(?:\bL\(|\bSteady\(|\bsteady: )' + TEXT, code))
        if 'CheckRow(' in code:
            found.update(re.findall(r'\b(?:name|reason|button): ' + TEXT, code))
        for row in re.findall(r'static let (?:primary|keys) = \[(.*)\]', code):
            found.update(re.findall(TEXT, row))
        for pair in re.findall(r'\bL\([\w.]+ \? ' + TEXT + ' : ' + TEXT, code):
            found.update(pair)
    return found


def translations(path):
    result = subprocess.run(['plutil', '-convert', 'json', '-o', '-', str(path)], capture_output=True, text=True, check=True)
    return json.loads(result.stdout)


class SettingsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'settings'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(ROOT / f'Sources/{name}.swift') for name in SOURCES]
                                + [str(ROOT / 'tests/SettingsChecks.swift'), '-o', str(cls.executable)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_check(self, name):
        with tempfile.TemporaryDirectory(dir=self.temp.name) as folder:
            result = subprocess.run([str(self.executable), name, folder], capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_settings_survive_and_never_remove(self):
        self.run_check('settings')

    def test_history_keeps_finds_and_removes(self):
        self.run_check('history')

    def test_chosen_folder_never_loses_text(self):
        self.run_check('folder')

    def test_only_installed_models(self):
        self.run_check('models')

    def test_every_language_is_complete(self):
        used = code_texts()
        self.assertGreater(len(used), 150)
        for path in sorted((ROOT / 'resources').glob('*.lproj/Localizable.strings')):
            stored = translations(path)
            self.assertEqual(used - {key.replace('"', '\\"') for key in stored}, set(), f'missing in {path.parent.name}')
            self.assertEqual({key.replace('"', '\\"') for key in stored} - used, set(), f'left over in {path.parent.name}')
            for key, value in stored.items():
                self.assertTrue(value.strip(), key)
                self.assertEqual(re.findall(PLACEHOLDER, key), re.findall(PLACEHOLDER, value), key)

    def test_no_dutch_left_in_visible_texts(self):
        dutch = re.compile(r'\b(de|het|een|niet|geen|je|voor|wordt|opnieuw)\b', re.IGNORECASE)
        self.assertEqual([text for text in code_texts() if dutch.search(text)], [])


if __name__ == '__main__':
    unittest.main()
