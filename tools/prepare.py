#!/usr/bin/env python3
"""Apply the reviewed overlay to the pinned Telegram checkout; never reset user changes."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def git(checkout, *args, check=True):
    return subprocess.run(['git', '-C', str(checkout), *args], check=check, capture_output=True, text=True)


def prepare(checkout, check_only=False):
    pin = json.loads((ROOT / 'upstream.lock.json').read_text())['telegram']['commit']
    if git(checkout, 'rev-parse', 'HEAD').stdout.strip() != pin:
        raise RuntimeError('Upstream revision differs from upstream.lock.json. Refusing to patch it.')
    patch = ROOT / 'patches' / '0001-plugin-composer.patch'
    clean_apply = git(checkout, 'apply', '--check', str(patch), check=False)
    already_applied = git(checkout, 'apply', '--reverse', '--check', str(patch), check=False).returncode == 0
    if clean_apply.returncode and not already_applied:
        raise RuntimeError('Overlay conflicts with local changes:\n' + clean_apply.stderr)
    target = checkout / 'submodules' / 'ExteraPlugins'
    files = list((ROOT / 'Sources' / 'ExteraPlugins').iterdir())
    # Preflight every destination before any mutation. Never overwrite edited module files.
    for source in files:
        destination = target / source.name
        if destination.exists() and destination.read_bytes() != source.read_bytes():
            raise RuntimeError(f'Existing module differs: {destination}. Preserve/reconcile it before preparing again.')
    if not check_only:
        target.mkdir(parents=True, exist_ok=True)
        for source in files:
            shutil.copyfile(source, target / source.name)
        if not already_applied:
            git(checkout, 'apply', str(patch))
    print('Overlay already applied' if already_applied else ('Overlay check passed' if check_only else 'Overlay applied'))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--checkout', type=Path, default=ROOT / 'upstream' / 'telegram-ios')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    try:
        prepare(args.checkout.resolve(), args.check)
    except (RuntimeError, subprocess.CalledProcessError) as error:
        parser.exit(1, str(error) + '\n')
