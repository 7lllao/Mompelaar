# --- Module Summary ---
# What: Hold the server inside the app to exactly the same tests as the Python receiver, plus its own limits.
# Connects to: test_telefoon_ontvanger.py (the shared contract), PhoneServerChecks.swift and Sources/PhoneServer.swift.
# Phase: 15 — implementation 2026-12-22.
# Decisions: B31; the phone page must not notice which of the two servers answers.
from pathlib import Path
import http.client
import http.server
import socket
import subprocess
import tempfile
import types
import unittest

import test_telefoon_ontvanger as contract

ROOT = contract.ROOT
SOURCES = ['PhoneStore', 'PhoneRoutes', 'PhoneServer']


class AppServerTests(contract.ReceiverTests):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.built = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.built.name) / 'server'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(ROOT / f'Sources/{name}.swift') for name in SOURCES]
                                + [str(ROOT / 'tests/PhoneServerChecks.swift'), '-o', str(cls.executable)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.built.cleanup()

    def launch(self, port=0):
        child = subprocess.Popen([str(self.executable), str(self.runtime), str(ROOT / 'resources/telefoon'), str(self.key_file), str(port)],
                                 stdout=subprocess.PIPE, text=True)
        self.addCleanup(lambda: (child.kill(), child.wait(), child.stdout.close()))
        return child, child.stdout.readline().strip()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.runtime = Path(self.temp.name) / 'telefoon'
        self.key_file = Path(self.temp.name) / 'key'
        self.key = contract.KEY
        self.child, port = self.launch()
        self.server = types.SimpleNamespace(server_address=('127.0.0.1', int(port)))

    def tearDown(self):
        self.child.kill()
        self.temp.cleanup()

    @property
    def key(self):
        return self.key_file.read_text()

    @key.setter
    def key(self, value):
        self.key_file.unlink(missing_ok=True) if value is None else self.key_file.write_text(value)

    def test_binds_to_loopback_only(self):
        port = self.server.server_address[1]
        rows = subprocess.run(['lsof', '-nP', f'-iTCP:{port}', '-sTCP:LISTEN'], capture_output=True, text=True).stdout.splitlines()[1:]
        self.assertEqual([row.split()[8] for row in rows], [f'127.0.0.1:{port}'])

    def test_a_busy_port_is_reported_and_left_alone(self):
        with http.server.ThreadingHTTPServer(('127.0.0.1', 0), http.server.BaseHTTPRequestHandler) as other:
            self.assertEqual(self.launch(other.server_address[1])[1], 'busy')
        self.assertEqual(self.launch(self.server.server_address[1])[1], 'busy')

    def test_strange_requests_do_not_stop_the_server(self):
        address = self.server.server_address
        for message in [b'\r\n\r\n', b'\xff\xfe\r\n\r\n', b'POST /api/opname/' + contract.RID.encode() + b'/klaar HTTP/1.1\r\n\r\n',
                        b'POST / HTTP/1.1\r\nContent-Length: -5\r\n\r\n', b'GET / HTTP/1.1\r\nX: ' + b'a' * 20000]:
            with socket.create_connection(address, timeout=5) as connection:
                connection.sendall(message)
                self.assertIn(connection.recv(12)[9:12], (b'400', b'411'), message[:30])
        self.assertEqual(self.call('GET', '/api/status')[0], 200)

    def test_a_request_in_small_pieces_is_complete(self):
        body = bytes(range(64))
        with socket.create_connection(self.server.server_address, timeout=5) as connection:
            head = f'POST /api/opname/{contract.RID}/deel/0 HTTP/1.1\r\nX-Sleutel: {contract.KEY}\r\nContent-Length: 64\r\n\r\n'.encode()
            for start in range(0, len(head + body), 40):
                connection.sendall((head + body)[start:start + 40])
            self.assertIn(b'200 OK', connection.recv(200))
        self.assertEqual(self.live()[44:], body)


if __name__ == '__main__':
    unittest.main()
