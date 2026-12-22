# --- Module Summary ---
# What: Build Mompelaar, sign it once with the own certificate and put it in Applications; an earlier version moves to
#       .build/vorige/ and is never deleted.
# Connects to: build.py (makes and signs the app) and tests/test_installeer.py.
# Use: python3 -B scripts/installeer.py, with Mompelaar closed.
# Phase: 16 — implementation 2026-12-22.
# Decisions: B33/B37; the app holds no data, so replacing it never touches settings or dictations. Only this script uses
#            the certificate, and only for the app itself: macOS can ask for the Keychain password for every signed part.
from datetime import datetime
from pathlib import Path
import re
import shutil
import subprocess
import sys

import build

APPLICATIONS = Path('/Applications')
CERTIFICATE = 'Mompelaar'


def is_running(app):
    listing = subprocess.run(['ps', '-axo', 'command='], capture_output=True, text=True, check=True).stdout
    return any(line.startswith(f'{app}/Contents/MacOS/') for line in listing.splitlines())


def find_certificate():
    """macOS remembers permissions per certificate. Without one the app works too, but every new version asks again."""
    found = subprocess.run(['security', 'find-identity', '-p', 'codesigning'], capture_output=True, text=True).stdout
    match = re.search(r'\) ([0-9A-F]{40}) "' + CERTIFICATE + '"', found)
    return match.group(1) if match else None


def signing_command(app, certificate):
    """Permissions belong to the app, so the parts inside keep the signature without a certificate from build.py."""
    return ['codesign', '--force', '--sign', certificate, str(app)]


def sign(app):
    certificate = find_certificate()
    if certificate is None:
        print(f'Geen certificaat {CERTIFICATE} in de Sleutelhanger: macOS vraagt na elke nieuwe versie opnieuw om toegang.')
        return
    result = subprocess.run(signing_command(app, certificate), capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError('ondertekenen is niet gelukt of geweigerd in de Sleutelhanger.')


def verify(app):
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, capture_output=True)


def install(app, applications, previous, running=is_running, sign=sign, check=verify):
    target = applications / app.name
    if running(target):
        raise RuntimeError(f'{app.stem} draait nog. Sluit de app via het menu en probeer het opnieuw.')
    fresh = applications / f'.{app.name}.nieuw'
    if fresh.exists():
        raise RuntimeError(f'Er staat nog een half gekopieerde app: {fresh}')
    try:
        subprocess.run(['ditto', str(app), str(fresh)], check=True)
        sign(fresh)
        check(fresh)
    except (OSError, RuntimeError, subprocess.CalledProcessError):
        shutil.rmtree(fresh, ignore_errors=True)   # only the copy made here, so the next attempt can start
        raise
    kept = None
    if target.exists():
        previous.mkdir(parents=True, exist_ok=True)
        kept = previous / f'{app.stem} {datetime.now():%Y%m%d-%H%M%S}.app'
        subprocess.run(['mv', str(target), str(kept)], check=True)
    fresh.rename(target)
    return target, kept


def main(sign=sign):
    with build.one_at_a_time('build'):
        build.build()
    try:
        target, kept = install(build.ROOT / '.build/Mompelaar.app', APPLICATIONS, build.ROOT / '.build/vorige', sign=sign)
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f'Niet geïnstalleerd: {error}', file=sys.stderr)
        return 1
    print(f'Geïnstalleerd: {target}' + (f'; de vorige versie staat in {kept}' if kept else ''))
    return 0


if __name__ == '__main__':
    sys.exit(main())
