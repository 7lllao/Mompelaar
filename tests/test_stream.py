# --- Module Summary ---
# What: Verify pause cutting, the growing-file contract and the fallback to the complete recording.
# Connects to: StreamWorker.cpp, PauseCutter.hpp, stream_stub/whisper.h, StreamChecks.swift and Recognition.swift.
# Phase: 12 — clearer pauses and joined sentences 2026-12-22 (phase 11 base 2026-12-22).
# Decisions: B25/B26; synthetic audio and children, no real model or microphone.
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
RATE = 16000

def tone(seconds):
    return struct.pack('<hh', 8000, -8000) * int(seconds * RATE / 2)

def silence(seconds):
    return bytes(int(seconds * RATE) * 2)

def header(size):
    """Like the recorder: padding before the samples, and a size that is only known at the end."""
    return (b'RIFF' + struct.pack('<I', size) + b'WAVEfmt ' + struct.pack('<IHHIIHH', 16, 1, 1, RATE, RATE * 2, 2, 16)
            + b'FLLR' + struct.pack('<I', 100) + bytes(100) + b'data' + struct.pack('<I', size))

class StreamTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.base = Path(cls.temp.name)
        cls.worker, cls.checks = cls.base / 'stream-worker', cls.base / 'stream-checks'
        sources = ['Domain.swift', 'Interface.swift', 'SpeechLanguage.swift', 'WhisperRunner.swift', 'Recognition.swift']
        for command in [
            ['clang++', '-std=c++17', '-I', str(ROOT / 'tests/stream_stub'), str(ROOT / 'Worker/StreamWorker.cpp'),
             '-o', str(cls.worker)],
            ['swiftc', '-swift-version', '5', '-module-cache-path', str(ROOT / '.build/module-cache')]
                + [str(ROOT / 'Sources' / name) for name in sources]
                + [str(ROOT / 'tests/StreamChecks.swift'), '-o', str(cls.checks)]]:
            result = subprocess.run(command, capture_output=True, text=True)
            if result.returncode:
                raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def transcribe(self, *parts, growing=False, language='auto', texts=None, kind=b'model'):
        """Returns the text and, per decoded piece, (seconds, language, context)."""
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            folder = Path(folder)
            model, wav, output = folder / 'model', folder / 'audio.wav', folder / 'transcript'
            model.write_bytes(kind)
            if texts:
                Path(str(model) + '.texts').write_text('\n'.join(texts) + '\n')
            size = sum(map(len, parts))
            with open(wav, 'wb', buffering=0) as stream:
                stream.write(header(0 if growing else size))
                if not growing:
                    stream.write(b''.join(parts))
                child = subprocess.Popen([self.worker, model, model, language, wav, output], stdin=subprocess.PIPE)
                if growing:
                    for part in parts:
                        stream.write(part)
                        time.sleep(0.15)
                    stream.seek(0)
                    stream.write(header(size))
            child.stdin.close()
            self.assertEqual(child.wait(timeout=10), 0)
            log = Path(str(model) + '.pieces')
            pieces = [line.split('|') for line in log.read_text().splitlines()] if log.exists() else []
            return Path(str(output) + '.txt').read_text(), [(int(count) / RATE, lang, context) for count, lang, context in pieces]

    def test_cuts_in_the_pause_and_keeps_all_speech(self):
        text, pieces = self.transcribe(tone(9), silence(1), tone(3))
        self.assertEqual(text, 'Deel 1. Deel 2.')
        self.assertAlmostEqual(pieces[0][0], 9.45, delta=0.1)
        self.assertAlmostEqual(sum(piece[0] for piece in pieces), 13, delta=0.01)

    def test_short_pieces_wait_for_more_speech(self):
        _, pieces = self.transcribe(tone(2), silence(1), tone(2), silence(1), tone(2))
        self.assertEqual(len(pieces), 1)

    def test_a_thinking_pause_only_cuts_a_long_piece(self):
        _, pieces = self.transcribe(tone(10), silence(0.7), tone(11), silence(0.7), tone(3))
        self.assertEqual(len(pieces), 2)
        self.assertAlmostEqual(pieces[0][0], 21.95, delta=0.1)

    def test_long_speech_without_pause_stays_within_the_whisper_window(self):
        _, pieces = self.transcribe(tone(20), silence(0.2), tone(50))
        self.assertTrue(all(piece[0] < 30 for piece in pieces))
        self.assertAlmostEqual(pieces[0][0], 20.1, delta=0.1)
        self.assertAlmostEqual(sum(piece[0] for piece in pieces), 70.2, delta=0.01)

    def test_silence_is_not_decoded(self):
        text, pieces = self.transcribe(silence(20), tone(3), silence(0.4))
        self.assertEqual(text, 'Deel 1.')
        self.assertLess(pieces[0][0], 4)
        self.assertEqual(self.transcribe(silence(5)), ('', []))

    def test_growing_file_gives_the_same_pieces_as_a_complete_file(self):
        parts = [tone(5), tone(4), silence(1), tone(3), tone(1.013)]
        self.assertEqual(self.transcribe(*parts, growing=True), self.transcribe(*parts))

    def test_language_is_fixed_and_earlier_text_is_context(self):
        _, pieces = self.transcribe(tone(9), silence(1), tone(9))
        self.assertEqual([piece[1:] for piece in pieces], [('auto', ''), ('nl', 'Deel 1.')])

    def test_english_model_is_never_asked_for_another_language(self):
        for language in ('auto', 'nl'):
            pieces = self.transcribe(tone(3), silence(1), language=language, kind=b'english')[1]
            self.assertEqual({lang for _, lang, _ in pieces}, {'en'})

    def test_a_sentence_that_goes_on_keeps_no_full_stop(self):
        speech = [tone(9), silence(1), tone(9)]
        for first, second, expected in [
            ('De proefversie.', 'gebruiken als echte.', 'De proefversie gebruiken als echte.'),
            ('En ik...', 'wil graag.', 'En ik wil graag.'), ('We nemen.', 'één app.', 'We nemen één app.'),
            ('Dat is klaar.', 'Nu verder.', 'Dat is klaar. Nu verder.'), ('Ik denk...', 'Nee.', 'Ik denk... Nee.'),
            ('Kan dat?', 'want ik twijfel.', 'Kan dat? want ik twijfel.'), ('Dat was in.', '2026.', 'Dat was in. 2026.')]:
            self.assertEqual(self.transcribe(*speech, texts=[first, second])[0], expected)

    def test_other_files_are_refused(self):
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            wrong = Path(folder) / 'model'
            wrong.write_bytes(b'no recording')
            result = subprocess.run([self.worker, wrong, wrong, 'nl', wrong, Path(folder) / 'out'], input=b'', timeout=10)
            self.assertEqual(result.returncode, 4)

    def recognise(self, mode, worker):
        with tempfile.TemporaryDirectory(dir=self.base) as folder:
            folder = Path(folder)
            for name in ['model', 'audio.wav']:
                (folder / name).write_bytes(b'synthetic')
            scripts = {'cli': "import pathlib,sys\nsys.stdin.buffer.read()\n"
                              "pathlib.Path(sys.argv[sys.argv.index('-of')+1]+'.txt').write_text('volledige opname')\n"}
            if worker is not None:
                scripts['worker'] = 'import pathlib,sys\n' + worker
            for name, body in scripts.items():
                (folder / name).write_text(f'#!{sys.executable}\n{body}')
                (folder / name).chmod(0o700)
            result = subprocess.run([self.checks, mode, folder], capture_output=True, text=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stderr)

    WAIT = 'sys.stdin.buffer.read()\n'
    WRITE = "pathlib.Path(sys.argv[5]+'.txt').write_text({!r})\n"

    def test_text_recognised_during_speech_is_used(self):
        self.recognise('live', self.WAIT + self.WRITE.format('tijdens spreken'))

    def test_missing_worker_falls_back(self):
        self.recognise('missing', None)

    def test_worker_that_dies_during_recording_falls_back(self):
        self.recognise('early', 'sys.exit(3)\n')

    def test_worker_that_fails_after_stop_falls_back(self):
        self.recognise('late', self.WAIT + 'sys.exit(3)\n')

    def test_empty_result_falls_back(self):
        self.recognise('empty', self.WAIT + self.WRITE.format(''))

    def test_cancel_reports_once_without_text(self):
        self.recognise('cancel', self.WAIT + self.WRITE.format('te laat'))

if __name__ == '__main__':
    unittest.main()
