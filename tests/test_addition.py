# --- Module Summary ---
# What: Check that an own model is added only when it is a Whisper model that Whisper can use, and replaces nothing.
# Connects to: AdditionChecks.swift, ModelAddition.swift and WhisperModels.swift.
# Phase: 16 — implementation 2026-12-22.
# Decisions: B34; invented models of a few bytes and a small script instead of Whisper.
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ['Domain', 'Interface', 'SpeechLanguage', 'WhisperRunner', 'WhisperModels', 'ModelAddition']


def model(vocabulary=51866, context=1500, mels=128, rest=b'weights'):
    return struct.pack('<12i', 0x67676d6c, vocabulary, context, 1280, 20, 32, 448, 1280, 20, 32, mels, 1) + rest


class AdditionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'addition'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(ROOT / f'Sources/{name}.swift') for name in SOURCES]
                                + [str(ROOT / 'tests/AdditionChecks.swift'), '-o', str(cls.executable)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def setUp(self):
        folder = tempfile.TemporaryDirectory(dir=self.temp.name)
        self.addCleanup(folder.cleanup)
        self.base = Path(folder.name)
        self.models = self.base / 'models'
        self.models.mkdir()

    def add(self, content, name='ggml-mijn.bin', script='exit 0', where=None):
        file, whisper = (where or self.base) / name, self.base / 'whisper'
        file.write_bytes(content)
        whisper.write_text(f'#!/bin/sh\necho "$@" > "{self.base}/asked"\n{script}\n')
        whisper.chmod(0o755)
        result = subprocess.run([str(self.executable), str(file), str(self.models), str(whisper)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(file.read_bytes(), content, 'the chosen file never changes')
        return result.stdout.splitlines()

    def files(self):
        return sorted(path.name for path in self.models.iterdir())

    def test_working_model_is_copied_and_listed(self):
        self.assertEqual(self.add(model()), ['ggml-mijn.bin', 'ggml-mijn.bin false'])
        self.assertEqual((self.models / 'ggml-mijn.bin').read_bytes(), model())
        self.assertIn('-m ' + str(self.models), (self.base / 'asked').read_text())
        self.assertEqual(self.files(), ['ggml-mijn.bin'])

    def test_english_model_is_recognised(self):
        self.assertEqual(self.add(model(51864, mels=80)), ['ggml-mijn.bin', 'ggml-mijn.bin true'])

    def test_unusual_names_become_safe(self):
        for name, expected in {'Mijn model (nl).bin': 'ggml-Mijn-model-nl-.bin', 'ggml-..bin': 'ggml-model.bin', 'whisper.BIN': 'ggml-whisper.bin'}.items():
            self.assertEqual(self.add(model(), name)[0], expected)

    def test_existing_model_is_never_replaced(self):
        (self.models / 'ggml-mijn.bin').write_bytes(b'other')
        self.assertEqual(self.add(model())[0], 'ggml-mijn-2.bin')
        self.assertEqual((self.models / 'ggml-mijn.bin').read_bytes(), b'other')

    def test_model_in_the_folder_is_not_copied(self):
        self.assertEqual(self.add(model(), where=self.models)[0], 'ggml-mijn.bin')
        self.assertEqual(self.files(), ['ggml-mijn.bin'])

    def test_other_files_are_refused_without_whisper(self):
        parakeet = struct.pack('<12i', 0x67676d6c, 10, 3200, 8, 2, 1, 16, 0, 64, 8, 4, 3)
        for content in [b'', b'GGUF' + bytes(60), parakeet, model()[:40], model(mels=81), b'PK\x03\x04' + bytes(60)]:
            self.assertIn('not a Whisper model', self.add(content)[0])
        self.assertFalse((self.base / 'asked').exists())
        self.assertEqual(self.files(), [])

    def test_model_that_whisper_refuses_leaves_nothing(self):
        for script in ['exit 3', 'kill -ABRT $$']:
            self.assertIn('damaged or incomplete', self.add(model(), script=script)[0])
            self.assertEqual(self.files(), [])


if __name__ == '__main__':
    unittest.main()
