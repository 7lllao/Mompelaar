# --- Module Summary ---
# What: Verify fixed safe-insertion outcomes against the committed reference.
# Connects to: Domain.swift, WhisperRunner.swift, Checks.swift and test_app.py.
# Phase: 1 — implementation 2026-11-10.
# Decisions: B03; synthetic inputs, no real app or microphone access.
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

def verify():
    (ROOT / '.build').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / '.build') as folder:
        executable = Path(folder) / 'checks'
        subprocess.run(['swiftc', '-swift-version', '5', '-module-cache-path',
                        str(ROOT / '.build/module-cache'), str(ROOT / 'Sources/Domain.swift'), str(ROOT / 'Sources/Interface.swift'),
                        str(ROOT / 'Sources/SpeechLanguage.swift'),
                        str(ROOT / 'Sources/WhisperRunner.swift'), str(ROOT / 'tests/Checks.swift'),
                        '-o', str(executable)], check=True, capture_output=True)
        actual = subprocess.check_output([str(executable)], text=True)
        expected = (ROOT / 'tests/reference.txt').read_text()
        if actual != expected:
            raise SystemExit('Referentiemeting wijkt af; invoeggedrag is veranderd.')
    print('Referentiemeting: 7 vaste veiligheidsuitkomsten gelijk.')

if __name__ == '__main__':
    verify()
