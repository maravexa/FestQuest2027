#!/usr/bin/env python3
"""Generate recovery provenance from actual staged source/native bytes, before export stripping."""
from __future__ import annotations
import hashlib
import json
from pathlib import Path
import re

MANIFEST = Path('shared/persistence/recovery-build.json')
HELPER = Path('shared/persistence/recovery_build_identity.gd')
CODEC = Path('icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd')
EMPIRE_CODEC = Path('empire_icon/scripts/persistence/ei_world_codec.gd')
ELEMENTS = Path('mods/iconic_elements')
NATIVE_LIBRARIES = {
    'linux': 'iconic_elements_native.linux.x86_64.so',
    'windows': 'iconic_elements_native.windows.x86_64.dll',
    'android': 'libiconic_elements_native.android.arm64.so',
}


def sha(path: Path) -> str:
    if path.is_symlink() or not path.is_file():
        raise ValueError(f'Recovery input must be a regular file: {path}')
    return hashlib.sha256(path.read_bytes()).hexdigest()


def constant_array(path: Path, name: str) -> list[str]:
    match = re.search(r'^const ' + re.escape(name) + r' := (\[[^\n]*\])$', path.read_text(), re.M)
    value = json.loads(match[1]) if match else None
    if not isinstance(value, list) or not value or any(not isinstance(item, str) for item in value):
        raise ValueError(f'Cannot read {name} from {path}')
    return value


def source_paths(root: Path) -> list[str]:
    paths = constant_array(root / CODEC, 'RULES_SOURCES')
    names = constant_array(root / HELPER, 'ELEMENTS_SOURCES')
    paths += ['res://' + (ELEMENTS / 'scripts' / name).as_posix() for name in names]
    paths += ['res://' + HELPER.as_posix()]
    # Optional consumers extend export provenance, never the shared runtime helper's
    # own bytes: that helper already participates in retained TCG/Elements identities.
    if (root / EMPIRE_CODEC).is_file():
        paths += constant_array(root / EMPIRE_CODEC, 'RULES_SOURCES')
    return list(dict.fromkeys(paths))


def canonical(record: dict) -> bytes:
    return json.dumps(record, sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode()


def generate(root: Path, native_targets: list[str]) -> dict:
    sources = {}
    for path in source_paths(root):
        relative = path.removeprefix('res://')
        if not path.startswith('res://') or '..' in relative or not relative.endswith('.gd'):
            raise ValueError(f'Invalid recovery source path: {path}')
        sources[path] = sha(root / relative)
    native = {}
    info = json.loads((root / ELEMENTS / 'native/bin/build-info.json').read_text()) if native_targets else {}
    version = re.search(r'^const BUILD_VERSION: String = "([^"]+)"', (root / 'autoloads/constants/constants.gd').read_text(), re.M)
    if version is None:
        raise ValueError('Missing build version')
    for target in native_targets:
        name = NATIVE_LIBRARIES[target]
        digest = sha(root / ELEMENTS / 'native/bin' / name)
        artifact = info.get('artifacts', {}).get(name, {})
        if artifact.get('sha256') != digest or artifact.get('rules_revision') != version[1]:
            raise ValueError(f'Native recovery fingerprint does not match build metadata: {name}')
        if artifact.get('s25_development', False) is not False:
            raise ValueError(f'Development S25 native artifact cannot enter a release: {name}')
        if artifact.get('s25_runtime', False) is not False:
            raise ValueError(f'Sealed S25 artifact cannot replace the Original native slot: {name}')
        native[name] = {'sha256': digest, 'rules_revision': artifact['rules_revision']}
    record = {'schema': 1, 'sources': sources, 'native': native}
    return {'record': record, 'checksum': hashlib.sha256(canonical(record)).hexdigest()}


def write(root: Path, native_targets: list[str]) -> Path:
    manifest = generate(root, native_targets)
    destination = root / MANIFEST
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(manifest, indent=2, sort_keys=True) + '\n')
    return destination
