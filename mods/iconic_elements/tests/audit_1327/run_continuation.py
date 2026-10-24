#!/usr/bin/env python3
"""Run opt-in, expected-red parity diagnostics in a private copy, offline."""
from pathlib import Path
import argparse
import hashlib
import os
import runpy
import shutil
import subprocess
import tempfile


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cargo', default='cargo', help='Existing Cargo executable; no installation or fetch')
    args = parser.parse_args()
    here = Path(__file__).resolve().parent
    mod = here.parents[1]
    work = Path(tempfile.mkdtemp(prefix='iconic-1327-continuation-'))
    lock = mod / 'native/Cargo.lock'
    before = hashlib.sha256(lock.read_bytes()).hexdigest()
    for name in ('native', 'third_party'):
        shutil.copytree(mod / name, work / name,
                        ignore=shutil.ignore_patterns('target', 'bin', '__pycache__', '.git'))
    shutil.copy2(here / 'continuation_audit.rs', work / 'native/tests/continuation_audit.rs')
    env = os.environ.copy()
    env['CARGO_NET_OFFLINE'] = 'true'
    env['ICONIC_ELEMENTS_RULES_REVISION'] = runpy.run_path(str(mod / 'native/build_native.py'))['build_version']()
    command = [args.cargo, 'test', '--locked', '--offline', '--manifest-path',
               str(work / 'native/Cargo.toml'), '--test', 'continuation_audit', '--', '--nocapture']
    print(f'Private diagnostic copy and log: {work}', flush=True)
    with (work / 'audit.log').open('w') as log:
        result = subprocess.run(command, env=env, stdout=log, stderr=subprocess.STDOUT)
    print((work / 'audit.log').read_text())
    assert hashlib.sha256(lock.read_bytes()).hexdigest() == before, 'Repository lockfile changed'
    assert hashlib.sha256((work / 'native/Cargo.lock').read_bytes()).hexdigest() == before, 'Copied lockfile changed'
    print('Exit 101 with named assertion failures is expected on the audited baseline; compilation or dependency errors are separate infrastructure failures.')
    return result.returncode


if __name__ == '__main__':
    raise SystemExit(main())
