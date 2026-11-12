#!/usr/bin/env python3
"""Build the sealed base-only S25 adapter beside retained Original artifacts."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import build_native
import generate_s25_native

HERE = Path(__file__).resolve().parent
DESTINATION = HERE / 's25-bin'

def atomic_json(path: Path, value: dict) -> None:
    temporary = path.with_suffix(path.suffix + '.tmp')
    temporary.write_text(json.dumps(value, indent=2, sort_keys=True) + '\n')
    temporary.replace(path)

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target')
    parser.add_argument('--debug', action='store_true')
    parser.add_argument('--test', action='store_true')
    parser.add_argument('--jobs', type=int, default=2)
    args = parser.parse_args()
    environment = build_native.build_environment()
    environment['ICONIC_ELEMENTS_RULES_REVISION'] = json.loads((HERE.parent/'data/seasons/s25_rules_revision.json').read_text())['rules_revision']
    subprocess.run([sys.executable, str(HERE/'verify_vendor.py')], check=True)
    identity, data = generate_s25_native.load()
    if len(data['cards']) != 197:
        raise SystemExit('A sealed runtime requires all 197 explicit source programs')
    reward_path=generate_s25_native.DATA / "s25_rewards.json"
    if not reward_path.is_file() or reward_path.read_text()!=generate_s25_native.reward_metadata(identity,data):
        raise SystemExit("S25 Oracle reward metadata is stale; regenerate with --reward-output")
    balance_path=generate_s25_native.DATA / "s25_balance.json"
    if not balance_path.is_file() or balance_path.read_text()!=generate_s25_native.balance_metadata(identity,data):
        raise SystemExit("S25 balance evidence is stale; regenerate with --balance-output")
    generated = generate_s25_native.render(identity, data)
    content_digest = re.search(r'pub const CONTENT_DIGEST: &str = "([0-9a-f]{64})";', generated).group(1)
    triple = args.target or next(line.split(': ', 1)[1] for line in subprocess.check_output(['rustc', '-vV'], text=True, env=environment).splitlines() if line.startswith('host: '))
    if 'android' in triple:
        platform, suffix, source_name = 'android', 'so', 'libiconic_elements_native.so'
        linker = build_native.android_linker(triple)
        environment['CARGO_TARGET_' + triple.upper().replace('-', '_') + '_LINKER'] = str(linker)
        environment['CC_' + triple.replace('-', '_')] = str(linker)
    elif 'linux' in triple:
        platform, suffix, source_name = 'linux', 'so', 'libiconic_elements_native.so'
    elif 'windows' in triple:
        platform, suffix, source_name = 'windows', 'dll', 'iconic_elements_native.dll'
    elif 'apple-darwin' in triple:
        platform, suffix, source_name = 'macos', 'dylib', 'libiconic_elements_native.dylib'
    else:
        raise SystemExit('Unsupported native target: ' + triple)
    arch = 'arm64' if triple.startswith('aarch64') else 'x86_64' if triple.startswith('x86_64') else ''
    if not arch:
        raise SystemExit('Unsupported native architecture: ' + triple)
    common = ['--manifest-path', str(HERE/'Cargo.toml'), '--locked', '-j', str(args.jobs), '--features', 'iconic-s25-runtime']
    mode = [] if args.debug else ['--release']
    if args.test:
        if args.target:
            raise SystemExit('Cross-target test execution is not supported; run host checks first')
        subprocess.run(['cargo', 'test', *common, *mode, '--test', 's25_runtime', '--test', 's25_refinement'], cwd=HERE, env=environment, check=True)
    target = ['--target', triple] if args.target else []
    subprocess.run(['cargo', 'build', *common, *mode, *target], cwd=HERE, env=environment, check=True)
    source = HERE/'target'
    if args.target:
        source /= triple
    source = source/('debug' if args.debug else 'release')/source_name
    checksum = hashlib.sha256(source.read_bytes()).hexdigest()
    name = ('lib' if platform == 'android' else '') + 'iconic_elements_s25_native.' + (checksum + '.' if platform == 'android' else '') + f'{platform}.{arch}.{suffix}'
    folder = DESTINATION/checksum
    folder.mkdir(parents=True, exist_ok=True)
    artifact = folder/name
    if artifact.exists() and hashlib.sha256(artifact.read_bytes()).hexdigest() != checksum:
        raise SystemExit('Existing immutable S25 artifact is damaged; preserved without replacement')
    if not artifact.exists():
        temporary = folder/('.install-' + name)
        shutil.copy2(source, temporary)
        temporary.replace(artifact)
    relative = f'res://mods/iconic_elements/native/s25-bin/{checksum}/'
    descriptor = '\n'.join(['[configuration]', 'entry_symbol = "gdext_rust_init"', 'compatibility_minimum = "4.4"', 'reloadable = false', '', '[libraries]', *[f'{platform}.{mode}.{arch} = "{relative+name}"' for mode in ['debug', 'release']], ''])
    descriptor_path = folder/'iconic_elements_s25.gdextension'
    if descriptor_path.exists() and descriptor_path.read_text() != descriptor:
        raise SystemExit('Existing immutable S25 descriptor differs; preserved without replacement')
    descriptor_path.write_bytes(descriptor.encode())
    record = {'version': 1, 'catalog_id': 'iconic_s25_v1', 'source_count': 197, 'base_only': True, 'source_digest': identity['source_digest'], 'content_digest': content_digest, 'class_name': 'IconicElementsS25Native', 'protocol_version': 1, 'rules_revision': environment['ICONIC_ELEMENTS_RULES_REVISION'], 'target': triple, 'platform': platform, 'arch': arch, 'profile': 'debug' if args.debug else 'release', 'library': relative+name, 'sha256': checksum, 'descriptor': relative+descriptor_path.name, 'descriptor_sha256': hashlib.sha256(descriptor.encode()).hexdigest(), 's25_runtime': True, 's25_development': False}
    manifest = folder/'build-info.json'
    if manifest.exists() and json.loads(manifest.read_text()) != record:
        raise SystemExit('Existing immutable S25 manifest differs; preserved without replacement')
    atomic_json(manifest, record)
    index_path = DESTINATION/'index.json'
    index = json.loads(index_path.read_text()) if index_path.exists() else {'version': 1, 'current': {}, 'retained': {}}
    if index.get('version') != 1 or not isinstance(index.get('current'), dict) or not isinstance(index.get('retained'), dict):
        raise SystemExit('Invalid S25 runtime index; existing artifacts and index preserved')
    index['retained'][checksum] = record
    index['current'][platform+'.'+arch] = checksum
    atomic_json(index_path, index)
    print('Built separate sealed S25 runtime:', artifact)
    print('Original native/bin and retained S25 artifact paths are unchanged')
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
