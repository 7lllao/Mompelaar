# --- Module Summary ---
# What: Check that a Whisper model is installed only when it is complete and official.
# Connects to: DownloadChecks.swift and ModelDownload.swift.
# Phase: 14 — implementation 2026-12-22.
# Decisions: B30; local server on a free port, invented bytes.
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import hashlib
import subprocess
import tempfile
import threading
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ['Domain', 'Interface', 'SpeechLanguage', 'WhisperRunner', 'WhisperModels', 'ModelDownload']
BYTES = b'whisper' * 5000


class Quiet(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


class DownloadTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        base = Path(cls.temp.name)
        cls.executable = base / 'download'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(ROOT / f'Sources/{name}.swift') for name in SOURCES]
                                + [str(ROOT / 'tests/DownloadChecks.swift'), '-o', str(cls.executable)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)
        (base / 'web').mkdir()
        (base / 'web/ggml-test.bin').write_bytes(BYTES)
        cls.server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Quiet, directory=str(base / 'web')))
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.temp.cleanup()

    def download(self, checksum=hashlib.sha256(BYTES).hexdigest(), path='', before=None, *extra):
        with tempfile.TemporaryDirectory(dir=self.temp.name) as folder:
            target = Path(folder) / 'models/ggml-test.bin'
            if before is not None:
                target.parent.mkdir()
                target.write_bytes(before)
            address = f'http://127.0.0.1:{self.server.server_port}/{path}'
            result = subprocess.run([str(self.executable), address, str(target.parent), checksum, str(len(BYTES)), *extra],
                                    capture_output=True, text=True, timeout=20)
            files = {item.name: item.read_bytes() for item in target.parent.iterdir()} if target.parent.exists() else {}
        return result.stdout.strip(), files

    def test_official_model_is_installed(self):
        self.assertEqual(self.download(), ('ggml-test.bin', {'ggml-test.bin': BYTES}))

    def test_changed_model_is_removed(self):
        self.assertEqual(self.download(checksum='0' * 64), ('failed', {}))

    def test_missing_page_installs_nothing(self):
        self.assertEqual(self.download(path='elsewhere/'), ('failed', {}))

    def test_existing_model_is_never_replaced(self):
        self.assertEqual(self.download(before=b'mine'), ('failed', {'ggml-test.bin': b'mine'}))

    def test_stopped_download_leaves_nothing(self):
        self.assertEqual(self.download(hashlib.sha256(BYTES).hexdigest(), '', None, 'stop'), ('idle', {}))


if __name__ == '__main__':
    unittest.main()
