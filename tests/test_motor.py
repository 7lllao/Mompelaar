# --- Module Summary ---
# What: Verify that the Whisper engine in the app runs on a Mac without its own Whisper, and names nothing of the maker's Mac.
# Connects to: scripts/motor.py, scripts/build.py (add_engine, signing_command) and Worker/StreamWorker.cpp.
# Phase: 17 — implementation 2026-12-22.
# Decisions: B38; without a model, so it proves that everything starts and not how well it recognises.
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
import build
import motor


class EngineTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()   # outside the project, like the app of someone else
        cls.base = Path(cls.temp.name).resolve()
        cls.app = cls.base / 'Mompelaar.app'
        cls.contents = cls.app / 'Contents'
        (cls.contents / 'MacOS').mkdir(parents=True)
        (cls.contents / 'Info.plist').write_bytes(plistlib.dumps(
            {'CFBundleIdentifier': 'nl.zhaozhou.mompelaar', 'CFBundleExecutable': 'Mompelaar', 'CFBundlePackageType': 'APPL'}))
        cls.engine = motor.engine()
        build.add_engine(cls.contents, cls.engine)
        (cls.contents / 'MacOS/Mompelaar').write_bytes(Path('/usr/bin/true').read_bytes())
        (cls.contents / 'MacOS/Mompelaar').chmod(0o755)
        subprocess.run(build.signing_command(cls.app, '-'), check=True, capture_output=True)
        cls.parts = sorted((cls.contents / 'Frameworks').iterdir()) + [cls.contents / 'MacOS' / name for name in ('StreamWorker', 'whisper-cli')]
        cls.closed = cls.base / 'closed.sb'   # nothing outside macOS and the app itself can be read
        folders = ' '.join(f'(subpath "{path}")' for path in (motor.LOCAL, motor.FOLDER, '/opt/homebrew', '/usr/local'))
        cls.closed.write_text(f'(version 1)(allow default)(deny file-read* {folders})(deny network*)')

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_closed(self, program, *arguments):
        return subprocess.run(['sandbox-exec', '-f', str(self.closed), str(self.contents / 'MacOS' / program), *map(str, arguments)],
                              stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)

    def test_both_programs_start_without_another_whisper(self):
        self.assertEqual(self.run_closed('whisper-cli', '--help').returncode, 0)
        # 1 means "no model": the program itself ran. A missing library would end it with a signal.
        missing = self.run_closed('StreamWorker', self.base / 'none', self.contents / 'Resources' / self.engine.pause_model.name,
                                  'nl', self.base / 'none.wav', self.base / 'out')
        self.assertEqual(missing.returncode, 1, missing.stderr[-300:])

    def test_libraries_come_from_the_app_or_macos(self):
        self.assertEqual(len(self.parts), len(motor.LIBRARIES) + 2)
        for part in self.parts:
            listing = subprocess.run(['otool', '-L', str(part)], capture_output=True, text=True, check=True).stdout.splitlines()[1:]
            for line in listing:
                library = line.split()[0]
                self.assertRegex(library, r'^(@rpath/|/usr/lib/|/System/)', part.name)
                if library.startswith('@rpath/'):
                    self.assertTrue((self.contents / 'Frameworks' / library.removeprefix('@rpath/')).is_file(), library)

    def test_runs_on_every_apple_chip_from_macos_14(self):
        for part in self.parts:
            shown = subprocess.run(['vtool', '-show-build', str(part)], capture_output=True, text=True, check=True).stdout
            self.assertEqual(re.findall(r'minos ([\d.]+)', shown), ['14.0'], part.name)
        self.assertEqual(motor.OPTIONS['GGML_NATIVE'], 'OFF')

    def test_nothing_names_a_folder_of_the_maker(self):
        for part in self.parts:
            self.assertIsNone(re.search(rb'/Users/|/Volumes/', part.read_bytes()), part.name)

    def test_signature_covers_the_engine(self):
        verify = ['codesign', '--verify', '--deep', '--strict', str(self.app)]
        self.assertEqual(subprocess.run(verify, capture_output=True).returncode, 0)

    def test_licenses_travel_along(self):
        for name in ('Mompelaar', 'whisper.cpp', 'silero-vad'):
            self.assertIn('MIT License', (self.contents / f'Resources/licenses/{name}.txt').read_text())


if __name__ == '__main__':
    unittest.main()
