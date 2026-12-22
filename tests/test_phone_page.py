# --- Module Summary ---
# What: Check the texts and files of the phone page, and run the page to see what it says and sends.
# Connects to: resources/telefoon/, phone_page_run.js, scripts/telefoon_ontvanger.py and Sources/PhoneRoutes.swift.
# Phase: 16 — the page really runs 2026-12-22 (phase 15 base 2026-12-22).
# Decisions: B31; a text that is only in one language, or no longer used, is refused.
from pathlib import Path
import json
import re
import subprocess
import unittest

import test_telefoon_ontvanger as contract

ROOT = Path(__file__).resolve().parents[1]
PAGE = ROOT / 'resources/telefoon'
JSC = '/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc'
ENTRY = re.compile(r"^  (\w+): \['([^']+)', '([^']+)'\],$", re.MULTILINE)


class PhonePageTests(unittest.TestCase):
    def setUp(self):
        self.texts = {name: (english, dutch) for name, english, dutch in ENTRY.findall((PAGE / 'teksten.js').read_text())}
        self.app, self.index = (PAGE / 'app.js').read_text(), (PAGE / 'index.html').read_text()

    def test_every_text_is_used_and_translated(self):
        table = (PAGE / 'teksten.js').read_text().split('const TEXTS = {')[1].split('\n};')[0]
        self.assertEqual(len(self.texts), len(table.strip().splitlines()))
        used = set(re.findall(r'data-t(?:-label)?="(\w+)"', self.index)) | set(re.findall(r"text\('(\w+)'", self.app))
        used |= {name for pair in re.findall(r"text\([^)']*'\w+' \? '(\w+)' : '(\w+)'\)", self.app) for name in pair} | {'title'}
        self.assertEqual(used, set(self.texts))
        for name, (english, dutch) in self.texts.items():
            self.assertEqual(english.count('%s'), dutch.count('%s'), name)

    def test_no_text_is_left_outside_the_table(self):
        code = '\n'.join(line.split(' // ')[0] for line in self.app.splitlines() if not line.startswith('//'))
        self.assertEqual(re.findall(r"'[A-Z][a-z]+(?: [a-z]+)+[^']*'", code), [])
        self.assertEqual(re.findall(r'>[^<>{}\n]*[A-Za-z]{3}[^<>{}\n]*<', self.index.split('<body>')[1]), [])

    def test_every_file_is_served_and_kept_offline(self):
        served = set(contract.receiver.STATIC)
        shell = set(re.findall(r"'(/[^']*)'", re.search(r'const SHELL = \[(.*?)\];', (PAGE / 'sw.js').read_text()).group(1)))
        self.assertEqual(served - {'/sw.js'}, shell)
        self.assertEqual(served, set(re.findall(r'"(/[^"]*)": \("', (ROOT / 'Sources/PhoneRoutes.swift').read_text())))


class RunningPageTests(unittest.TestCase):
    def open(self, answer, scenario='open'):
        result = subprocess.run([JSC, str(ROOT / 'tests/phone_page_run.js'), '--', str(PAGE), answer, scenario],
                                capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stderr, '')
        return json.loads(result.stdout.strip().splitlines()[-1])

    def test_page_says_whether_the_mac_answers(self):
        for answer, text, dot in [('200', 'Mac reachable', True), ('offline', 'Mac not reachable', False),
                                  ('start-page', 'Mac is starting…', False), ('503', 'Mac not paired yet', False)]:
            page = self.open(answer)
            self.assertEqual((page['reach'], page['dot'], page['asksKey']), (text, dot, False), answer)

    def test_wrong_key_asks_for_the_key(self):
        page = self.open('401')
        self.assertTrue(page['asksKey'])
        self.assertIn('key', page['keyText'].lower())

    def test_entering_the_key_connects(self):
        page = self.open('200', 'unpaired')
        self.assertEqual((page['reach'], page['asksKey']), ('Mac reachable', False))

    def test_recording_is_sent_and_removed_from_the_phone(self):
        page = self.open('200', 'record')
        self.assertEqual((page['state'], page['left']), ('Saved on your Mac', 0))
        self.assertEqual(page['received'], ['/api/status', '/api/opname/ID/deel/0', '/api/opname/ID/deel/1', '/api/opname/ID/klaar'])

    def test_recording_stays_on_the_phone_without_the_mac(self):
        page = self.open('offline', 'record')
        self.assertEqual((page['state'], page['left']), ('Not sent', 1))

    def test_waiting_recording_is_sent_when_the_page_opens(self):
        page = self.open('200', 'waiting')
        self.assertEqual((page['state'], page['left']), ('Saved on your Mac', 0))


if __name__ == '__main__':
    unittest.main()
