# --- Module Summary ---
# What: Check that installing keeps the previous app, refuses while it runs and leaves it alone when the copy is bad.
# Connects to: scripts/installeer.py; a made-up app in a temporary folder, never /Applications.
# Phase: 16 — implementation 2026-12-22.
# Decisions: B33.
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
import installeer


class InstallTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        base = Path(self.temp.name)
        self.app, self.applications, self.previous = base / 'bouw/Mompelaar.app', base / 'Programmas', base / 'vorige'
        self.applications.mkdir()
        self.write('een')

    def write(self, text):
        (self.app / 'Contents').mkdir(parents=True, exist_ok=True)
        (self.app / 'Contents/versie').write_text(text)

    def install(self, running=False, sign=lambda app: None, check=lambda app: None):
        return installeer.install(self.app, self.applications, self.previous, running=lambda app: running, sign=sign, check=check)

    def installed(self):
        return (self.applications / 'Mompelaar.app/Contents/versie').read_text()

    def test_first_and_next_version(self):
        self.assertIsNone(self.install()[1])
        self.write('twee')
        kept = self.install()[1]
        self.assertEqual((self.installed(), (kept / 'Contents/versie').read_text()), ('twee', 'een'))
        self.assertEqual([path.name for path in self.applications.iterdir()], ['Mompelaar.app'])

    def test_running_app_is_left_alone(self):
        self.install()
        self.write('twee')
        with self.assertRaises(RuntimeError):
            self.install(running=True)
        self.assertEqual(self.installed(), 'een')

    def test_bad_copy_never_replaces_the_app(self):
        self.install()
        self.write('twee')

        def refuse(app):
            raise RuntimeError('ongeldige ondertekening')
        for step in ('sign', 'check'):   # refused in the Keychain, or a signature that is not right
            with self.assertRaises(RuntimeError):
                self.install(**{step: refuse})
            self.assertEqual(self.installed(), 'een')
        self.install()
        self.assertEqual(self.installed(), 'twee')


    def test_the_certificate_signs_only_the_app(self):
        """Every signature with the certificate can be a question for the Keychain password, so there is exactly one."""
        (self.app / 'Contents/MacOS').mkdir()
        (self.app / 'Contents/Resources').mkdir()
        (self.app / 'Contents/versie').rename(self.app / 'Contents/Resources/versie')
        for name in ('Mompelaar', 'StreamWorker', 'whisper-cli'):
            shutil.copyfile('/usr/bin/true', self.app / 'Contents/MacOS' / name)
            (self.app / 'Contents/MacOS' / name).chmod(0o755)
        (self.app / 'Contents/Info.plist').write_bytes(plistlib.dumps(
            {'CFBundleIdentifier': 'nl.zhaozhou.mompelaar', 'CFBundleExecutable': 'Mompelaar', 'CFBundlePackageType': 'APPL'}))
        subprocess.run(installeer.build.signing_command(self.app, '-'), check=True, capture_output=True)
        part = 'Contents/MacOS/StreamWorker'
        before, commands = (self.app / part).read_bytes(), []

        def sign(app):   # '-' instead of the certificate, so this never asks for a password
            commands.append(installeer.signing_command(app, '-'))
            subprocess.run(commands[-1], check=True, capture_output=True)
        target = self.install(sign=sign, check=installeer.verify)[0]
        installeer.verify(target)
        self.assertEqual([command[4:] for command in commands], [[str(self.applications / '.Mompelaar.app.nieuw')]])
        self.assertEqual((target / part).read_bytes(), before)
        shown = subprocess.run(['codesign', '-dv', str(target)], capture_output=True, text=True).stderr
        self.assertIn('Identifier=nl.zhaozhou.mompelaar\n', shown)

    def test_building_never_uses_the_certificate(self):
        code = (Path(installeer.__file__).parent / 'build.py').read_text()
        self.assertNotIn('find-identity', code)
        self.assertEqual(code.count("signing_command(app, '-')"), 1)


if __name__ == '__main__':
    unittest.main()
