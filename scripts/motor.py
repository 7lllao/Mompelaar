# --- Module Summary ---
# What: Build the Whisper engine (whisper.cpp) that travels inside the app, from one fixed version of its source.
# Connects to: build.py (copies the result into the app and links Worker/StreamWorker.cpp with it) and tests/test_motor.py.
# Use: runs by itself from build.py; python3 -B scripts/motor.py builds only the engine. Needs git, cmake and the Apple tools.
# Phase: 17 — implementation 2026-12-22.
# Decisions: B38; every Mac with an Apple chip and macOS 14 can run it. The source comes from a whisper.cpp folder on this
#            Mac when that has the fixed version, and otherwise from GitHub.
from contextlib import contextmanager
from pathlib import Path
import fcntl
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
VERSION = '21ba6d269a02c14309355cb96822db6058d4cf48'
ONLINE = 'https://github.com/ggml-org/whisper.cpp'
LOCAL = Path.home() / 'Library/Application Support/whisper.cpp'
FOLDER = ROOT / '.build/motor' / VERSION[:12]
LIBRARIES = ['libwhisper.1', 'libggml.0', 'libggml-base.0', 'libggml-cpu.0', 'libggml-blas.0', 'libggml-metal.0']
OPTIONS = {
    'CMAKE_BUILD_TYPE': 'Release', 'CMAKE_OSX_ARCHITECTURES': 'arm64', 'CMAKE_OSX_DEPLOYMENT_TARGET': '14.0',
    'BUILD_SHARED_LIBS': 'ON', 'CMAKE_BUILD_WITH_INSTALL_RPATH': 'ON', 'CMAKE_INSTALL_RPATH': '@executable_path/../Frameworks',
    'GGML_NATIVE': 'OFF',    # otherwise it only runs on a chip like the one of the maker
    'GGML_OPENMP': 'OFF',    # otherwise it can depend on a Homebrew library
    'GGML_METAL_EMBED_LIBRARY': 'ON', 'WHISPER_BUILD_TESTS': 'OFF', 'WHISPER_BUILD_SERVER': 'OFF', 'WHISPER_BUILD_EXAMPLES': 'ON'}


@contextmanager
def one_at_a_time(name):
    """Tests can run next to each other; a second build of the same thing waits until the first one is done."""
    (ROOT / '.build').mkdir(exist_ok=True)
    with open(ROOT / f'.build/{name}.lock', 'w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)   # macOS lets go of it when the program ends, also after a crash
        yield


class Engine:
    def __init__(self, folder=FOLDER):
        self.source = folder / 'bron'
        self.output = folder / 'bouw'
        self.includes = [self.source / 'include', self.source / 'ggml/include']
        self.libraries = [self.output / 'bin' / f'{name}.dylib' for name in LIBRARIES]
        self.program = self.output / 'bin/whisper-cli'
        self.pause_model = self.source / 'models/for-tests-silero-v6.2.0-ggml.bin'
        self.license = self.source / 'LICENSE'

    def files(self):
        return self.libraries + [self.program, self.pause_model, self.license, self.source / 'include/whisper.h']

    def is_complete(self):
        return all(path.is_file() for path in self.files())


def has_version(folder):
    return folder.is_dir() and subprocess.run(['git', '-C', str(folder), 'cat-file', '-e', VERSION + '^{commit}'],
                                              capture_output=True).returncode == 0


def fetch(target):
    origin = str(LOCAL) if has_version(LOCAL) else ONLINE
    print(f'Whisper-bron ophalen van {"deze Mac" if origin != ONLINE else origin}')
    target.mkdir(parents=True, exist_ok=True)
    git = ['git', '-C', str(target)]
    subprocess.run(git + ['init', '-q'], check=True)
    subprocess.run(git + ['fetch', '-q', '--depth', '1', origin, VERSION], check=True)
    subprocess.run(git + ['-c', 'advice.detachedHead=false', 'checkout', '-q', '-f', VERSION], check=True)


def engine():
    """Returns the finished engine; builds it only when it is not there yet."""
    result = Engine()
    with one_at_a_time('motor'):
        if not result.is_complete():
            make(result)
    return result


def make(result):
    if shutil.which('cmake') is None:
        raise RuntimeError('cmake ontbreekt; dat is nodig om de Whisper-motor te bouwen.')
    fetch(result.source)
    # Without this the programs would carry the folder names of the maker's Mac.
    paths = f'-ffile-prefix-map={result.source}=whisper.cpp -ffile-prefix-map={result.output}=whisper.cpp'
    options = [f'-D{name}={value}' for name, value in OPTIONS.items()]
    options += [f'-DCMAKE_{language}_FLAGS={paths}' for language in ('C', 'CXX', 'ASM')]
    subprocess.run(['cmake', '-Wno-dev', '-S', str(result.source), '-B', str(result.output), *options], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(['cmake', '--build', str(result.output), '--target', 'whisper-cli', '--parallel', '8'],
                   check=True, stdout=subprocess.DEVNULL)
    if not result.is_complete():
        raise RuntimeError('De Whisper-motor is niet volledig gebouwd.')


if __name__ == '__main__':
    print(f'Motor klaar: {engine().output.relative_to(ROOT)}')
