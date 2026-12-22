# --- Module Summary ---
# What: Compile and locally sign the native application using installed Apple tools, with the Whisper engine inside it.
# Connects to: Sources/*.swift, Worker/, resources/ (Info.plist, icon, <language>.lproj, telefoon/),
#              motor.py (the engine), installeer.py and tests/test_app.py.
# Use: build.py for the normal app, build.py --proef for a trial app that can run next to it, and build.py --nieuw for
#      an app without any settings or dictations, to try it as a new user. Every --nieuw starts in a new, empty folder.
# Phase: 17 — engine inside the app 2026-12-22 (phase 11 base 2026-12-22).
# Decisions: B02/B25/B33/B37/B38; signs without a certificate, so building never asks for a password; nothing gets installed.
from datetime import datetime
from pathlib import Path
import subprocess
import hashlib
import plistlib
import shutil
import sys

from motor import engine, one_at_a_time

ROOT = Path(__file__).resolve().parents[1]


def signing_command(app, certificate):
    """One call for everything. The parts come before the app, because the app's signature covers them."""
    information = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    programs = [path for path in (app / 'Contents/MacOS').iterdir() if path.name != information['CFBundleExecutable']]
    parts = sorted((app / 'Contents/Frameworks').glob('*.dylib')) + sorted(programs)
    return ['codesign', '--force', '--sign', certificate, '--prefix', information['CFBundleIdentifier'] + '.',
            *map(str, parts), str(app)]


def add_engine(contents, whisper):
    """The programs look for the libraries in ../Frameworks, so the app works from any folder."""
    for folder, files in (('Frameworks', whisper.libraries), ('MacOS', [whisper.program]), ('Resources', [whisper.pause_model])):
        (contents / folder).mkdir(exist_ok=True)
        for path in files:
            shutil.copy(path, contents / folder / path.name)   # follows the link and keeps it executable
    (contents / 'Resources/licenses').mkdir(exist_ok=True)
    shutil.copy(whisper.license, contents / 'Resources/licenses/whisper.cpp.txt')
    for name in ('Mompelaar.txt', 'silero-vad.txt'):   # this app, and the maker of the pause model
        shutil.copy(ROOT / 'resources/licenses' / name, contents / 'Resources/licenses')
    worker = ROOT / 'Worker/StreamWorker.cpp'
    subprocess.run(['clang++', '-std=c++17', '-O2', '-target', 'arm64-apple-macos14.0', *(f'-I{path}' for path in whisper.includes),
                    str(worker), str(contents / 'Frameworks/libwhisper.1.dylib'), '-Wl,-rpath,@executable_path/../Frameworks',
                    '-o', str(contents / 'MacOS' / worker.stem)], check=True)


def build(variant=''):
    name = f'Mompelaar {variant}'.strip()
    identifier = 'nl.zhaozhou.mompelaar' + (f'.{variant.lower()}' if variant else '')
    # The new-user app keeps its files two folders up, so a new folder means a new user (Sources/AppFolder.swift).
    home = ROOT / f'.build/nieuwe-gebruiker/{datetime.now():%Y%m%d-%H%M%S}' if variant == 'Nieuw' else ROOT
    app = home / f'.build/{name}.app'
    contents = app / 'Contents'
    sources = sorted((ROOT / 'Sources').glob('*.swift'))
    workers = [ROOT / 'Worker/StreamWorker.cpp', ROOT / 'Worker/PauseCutter.hpp']
    whisper = engine()
    languages = sorted((ROOT / 'resources').glob('*.lproj/*.strings'))
    pages = sorted(path for path in (ROOT / 'resources/telefoon').iterdir() if path.suffix in ('.html', '.js', '.png', '.webmanifest'))
    licenses = sorted((ROOT / 'resources/licenses').glob('*.txt'))
    inputs = sources + workers + languages + pages + licenses + whisper.files() + [ROOT / 'resources/Info.plist', ROOT / 'resources/AppIcon.icns', ROOT / 'VERSION', Path(__file__).resolve()]
    fingerprint = hashlib.sha256(b''.join(path.read_bytes() for path in inputs)).hexdigest()
    stamp = home / f'.build/build{"-proef" if variant == "Proef" else ""}.sha256'
    if stamp.exists() and stamp.read_text() == fingerprint:
        check = subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], capture_output=True)
        if check.returncode == 0:
            print('Bestaande gecontroleerde build hergebruikt; ondertekening behouden.')
            return
    # Build outputs belong to this operation, so the app starts empty; source files are never overwritten.
    shutil.rmtree(app, ignore_errors=True)
    (contents / 'MacOS').mkdir(parents=True)
    metadata = plistlib.loads((ROOT / 'resources/Info.plist').read_bytes())
    metadata['CFBundleShortVersionString'] = (ROOT / 'VERSION').read_text().strip()
    metadata['CFBundleVersion'] = metadata['CFBundleShortVersionString']
    metadata['CFBundleName'] = name
    metadata['CFBundleIdentifier'] = identifier
    metadata['DICVariant'] = variant
    (contents / 'Info.plist').write_bytes(plistlib.dumps(metadata, sort_keys=False))
    (contents / 'Resources').mkdir(exist_ok=True)
    shutil.copyfile(ROOT / 'resources/AppIcon.icns', contents / 'Resources/AppIcon.icns')
    (contents / 'Resources/telefoon').mkdir(exist_ok=True)
    for page in pages:
        shutil.copyfile(page, contents / 'Resources/telefoon' / page.name)
    for texts in languages:
        target = contents / 'Resources' / texts.parent.name
        target.mkdir(exist_ok=True)
        subprocess.run(['plutil', '-convert', 'binary1', '-o', str(target / texts.name), str(texts)], check=True)
    command = ['swiftc', '-swift-version', '5', '-O', '-target', 'arm64-apple-macos14.0',
               '-module-cache-path', str(ROOT / '.build/module-cache')]
    command += [str(path) for path in sources]
    command += ['-o', str(contents / 'MacOS/Mompelaar')]
    subprocess.run(command, check=True)
    add_engine(contents, whisper)
    signed = subprocess.run(signing_command(app, '-'), capture_output=True, text=True)
    if signed.returncode:
        raise RuntimeError('Ondertekenen is mislukt:\n' + signed.stderr)
    stamp.write_text(fingerprint)
    print(f'Gebouwd: {app.relative_to(ROOT)}')

if __name__ == '__main__':
    with one_at_a_time('build'):
        build({'--proef': 'Proef', '--nieuw': 'Nieuw'}.get(sys.argv[1], '') if len(sys.argv) > 1 else '')
