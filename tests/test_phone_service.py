# --- Module Summary ---
# What: Check how the phone page finds its port and address, with an imitation of the Tailscale program.
# Connects to: PhoneServiceChecks.swift, Command.swift, Tailscale.swift, PhoneService.swift and PhoneSettings.swift.
# Phase: 15 — implementation 2026-12-22.
# Decisions: B31; what was already served, such as someone's own server on 443, must still be there afterwards.
from pathlib import Path
import json
import socket
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ['Domain', 'Interface', 'AppFolder', 'AppIdentity', 'Shortcut', 'SpeechLanguage', 'WhisperRunner', 'WhisperModels', 'Preferences', 'PhoneKey',
           'PhoneStore', 'PhoneRoutes', 'PhoneServer', 'Command', 'Tailscale', 'PhoneService', 'PhoneSettings', 'IntroPage']
# Keeps its serve settings in a file, in the form that `tailscale serve status --json` prints.
FAKE = '''#!/usr/bin/python3 -B
import json, pathlib, sys
state = pathlib.Path(__file__).with_suffix('.json')
data, args = json.loads(state.read_text()), sys.argv[1:]
if args == ['status', '--json']:
    print(json.dumps({'BackendState': data['backend'], 'Self': {'DNSName': 'mac.example.ts.net.'},
                      'CertDomains': ['mac.example.ts.net'] if data['https'] else None}))
elif args == ['serve', 'status', '--json']:
    print(json.dumps(data['serve']))
elif args[0] == 'serve' and args[-1] == 'off':
    port = args[1].split('=')[1]
    del data['serve']['TCP'][port], data['serve']['Web']['mac.example.ts.net:' + port]
elif args[:3] == ['serve', '--bg', '--yes']:
    if not data['https']:
        sys.exit('Serve is not enabled on your tailnet.\\nTo enable, visit:\\n\\n  https://login.tailscale.com/f/serve?node=abc123\\n')
    port = args[3].split('=')[1]
    data['serve'].setdefault('TCP', {})[port] = {'HTTPS': True}
    data['serve'].setdefault('Web', {})['mac.example.ts.net:' + port] = {'Handlers': {'/': {'Proxy': args[4]}}}
else:
    sys.exit('unexpected: ' + ' '.join(args))
state.write_text(json.dumps(data))
'''
EXISTING = {'TCP': {'443': {'TCPForward': '127.0.0.1:8443'}}}


class PhoneServiceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / '.build').mkdir(exist_ok=True)
        cls.temp = tempfile.TemporaryDirectory(dir=ROOT / '.build')
        cls.executable = Path(cls.temp.name) / 'service'
        result = subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', str(ROOT / '.build/module-cache')]
                                + [str(ROOT / f'Sources/{name}.swift') for name in SOURCES]
                                + [str(ROOT / 'tests/PhoneServiceChecks.swift'), '-o', str(cls.executable)], capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_check(self, *args):
        result = subprocess.run([str(self.executable), *map(str, args)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def tailscale(self, serve, backend='Running', https=True):
        folder = Path(tempfile.mkdtemp(dir=self.temp.name))
        program = folder / 'tailscale'
        program.write_text(FAKE)
        program.chmod(0o755)
        program.with_suffix('.json').write_text(json.dumps({'serve': serve, 'backend': backend, 'https': https}))
        return program

    def served(self, program):
        return json.loads(program.with_suffix('.json').read_text())['serve']

    def test_port_numbers_and_commands(self):
        self.run_check('ports')

    def test_what_someone_types_is_checked_first(self):
        with tempfile.TemporaryDirectory(dir=self.temp.name) as folder:
            self.run_check('typed', folder)

    def test_order_of_the_introduction(self):
        self.run_check('order')

    def test_what_tailscale_still_needs(self):
        ready = [self.tailscale({}), self.tailscale({}, https=False), self.tailscale({}, backend='NeedsLogin')]
        self.assertEqual([self.run_check('readiness', program) for program in ready + ['/nowhere']],
                         ['true true true', 'true true false', 'true false false', 'false false false'])

    def test_own_addresses(self):
        self.run_check('addresses')

    def test_first_free_web_address_is_added_and_removed(self):
        program = self.tailscale({})
        self.assertEqual(self.run_check('tailscale', program), 'https://mac.example.ts.net')
        self.assertEqual(self.served(program), {'TCP': {}, 'Web': {}})

    def test_existing_server_is_left_alone(self):
        program = self.tailscale(EXISTING)
        self.assertEqual(self.run_check('tailscale', program), 'https://mac.example.ts.net:10443')
        self.assertEqual(self.served(program)['TCP'], EXISTING['TCP'])

    def test_problems_are_explained(self):
        self.assertEqual(self.run_check('tailscale', self.tailscale({}, https=False)), 'problem https://login.tailscale.com/f/serve?node=abc123')
        self.assertEqual(self.run_check('tailscale', self.tailscale({}, backend='Stopped')), 'problem -')
        full = {'TCP': {'443': {}, '10443': {}, '10444': {}}}
        program = self.tailscale(full)
        self.assertEqual(self.run_check('tailscale', program), 'problem -')
        self.assertEqual(self.served(program), full)

    def test_switching_on_changing_and_off(self):
        program = self.tailscale(EXISTING)
        with socket.socket() as free:
            free.bind(('127.0.0.1', 0))
            port = free.getsockname()[1]
        with tempfile.TemporaryDirectory(dir=self.temp.name) as folder:
            self.run_check('service', folder, program, ROOT / 'resources/telefoon', port)
        self.assertEqual(self.served(program)['TCP'], EXISTING['TCP'])


if __name__ == '__main__':
    unittest.main()
