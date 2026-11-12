"""Validate and stage retained sealed S25 release artifacts without changing their source index."""
from __future__ import annotations
import hashlib
import json
import importlib.util
from pathlib import Path
import re

SLOT = Path('mods/iconic_elements/native/s25-bin')
SUPPORTED = {'linux': 'x86_64', 'windows': 'x86_64', 'android': 'arm64'}
FIELDS = set('version catalog_id source_count base_only source_digest content_digest class_name protocol_version rules_revision target platform arch profile library sha256 descriptor descriptor_sha256 s25_runtime s25_development'.split())

def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def read_json(path: Path) -> dict:
    def unique(pairs):
        out = {}
        for key, value in pairs:
            if key in out:
                raise ValueError(f'Duplicate S25 manifest field: {key}')
            out[key] = value
        return out
    return json.loads(path.read_text(), object_pairs_hook=unique)

def source_contract(source: Path) -> dict:
    """Resolve the current authoring contract before callers strip copied card resources."""
    native = source / 'mods/iconic_elements/native'
    modules = []
    for name in ('generate_s25_native', 'build_native'):
        spec = importlib.util.spec_from_file_location('s25_payload_' + name, native / (name + '.py'))
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        modules.append(module)
    generator, builder = modules
    identity, data = generator.load()
    if len(data['cards']) != 197:
        raise ValueError('The current S25 source must contain every base card program')
    match = re.search(r'pub const CONTENT_DIGEST: &str = "([0-9a-f]{64})";', generator.render(identity, data))
    if match is None:
        raise ValueError('Current S25 content identity is unavailable')
    return {'source_digest': identity['source_digest'], 'content_digest': match[1],
            'rules_revision': read_json(source / 'mods/iconic_elements/data/seasons/s25_rules_revision.json')['rules_revision'], 'protocol_version': 1}

def release_payload(source: Path, targets: list[str], *, required: bool = False, expected_current: dict | None = None) -> tuple[dict, dict[str, bytes]]:
    """Select only requested release platforms; retained content/revisions remain distinct."""
    source = source.resolve()
    path = source / SLOT / 'index.json'
    if not path.is_file():
        if required and any(target in SUPPORTED for target in targets):
            raise ValueError('Build the separate sealed S25 release targets before staging this product')
        return {}, {}
    index = read_json(path)
    if set(index) != {'version', 'current', 'retained'} or type(index['version']) is not int or index['version'] != 1 or not isinstance(index['current'], dict) or not isinstance(index['retained'], dict):
        raise ValueError('Invalid S25 artifact index')
    selected = {key: arch for key, arch in SUPPORTED.items() if key in targets}
    packed = {'version': 1, 'current': {}, 'retained': {}}
    files = {}
    names = set()
    for checksum, row in index['retained'].items():
        if not isinstance(row, dict):
            raise ValueError('Invalid retained S25 record')
        if row.get('platform') not in selected or row.get('arch') != selected.get(row.get('platform')) or row.get('profile') != 'release':
            continue
        if set(row) != FIELDS or any(type(row.get(key)) is not int or row[key] != value for key, value in [('version', 1), ('source_count', 197), ('protocol_version', 1)]):
            raise ValueError('Invalid S25 release schema')
        if row.get('base_only') is not True or row.get('s25_runtime') is not True or row.get('s25_development') is not False or row.get('catalog_id') != 'iconic_s25_v1' or row.get('class_name') != 'IconicElementsS25Native':
            raise ValueError('S25 export requires a sealed base-only runtime')
        for field in ('source_digest', 'content_digest', 'sha256', 'descriptor_sha256'):
            if not isinstance(row[field], str) or not re.fullmatch('[0-9a-f]{64}', row[field]):
                raise ValueError('Invalid S25 digest')
        if checksum != row['sha256'] or row['arch'] != selected[row['platform']]:
            raise ValueError('S25 artifact key/platform mismatch')
        for field in ('target', 'rules_revision'):
            if not isinstance(row[field], str) or not 1 <= len(row[field]) <= 128:
                raise ValueError('Invalid S25 rules/target identity')
        folder = (SLOT / checksum).as_posix() + '/'
        stem = ('lib' if row['platform'] == 'android' else '') + 'iconic_elements_s25_native.'
        tail = row['platform'] + '.' + row['arch'] + ('.dll' if row['platform'] == 'windows' else '.so')
        libraries = ['res://' + folder + stem + tail, 'res://' + folder + stem + checksum + '.' + tail]
        if row['library'] not in libraries or row['descriptor'] != 'res://' + folder + 'iconic_elements_s25.gdextension':
            raise ValueError('S25 payload paths do not match immutable artifact identity')
        for field, expected in [('library', checksum), ('descriptor', row['descriptor_sha256'])]:
            relative = row[field].removeprefix('res://')
            file = source / relative
            if file.is_symlink() or not file.is_file() or sha(file.read_bytes()) != expected:
                raise ValueError(f'S25 artifact bytes differ or are missing: {relative}')
            files[relative] = file.read_bytes()
        manifest = source / folder / 'build-info.json'
        if not manifest.is_file() or read_json(manifest) != row:
            raise ValueError('Retained S25 build manifest disagrees with the index')
        files[folder + 'build-info.json'] = manifest.read_bytes()
        if row['platform'] == 'android':
            name = Path(row['library']).name
            if name in names:
                raise ValueError('Retained Android S25 engines require distinct ABI filenames')
            names.add(name)
        packed['retained'][checksum] = row
    for platform, arch in selected.items():
        key = platform + '.' + arch
        checksum = index['current'].get(key)
        if checksum is None and not required:
            continue
        if checksum not in packed['retained'] or packed['retained'][checksum]['platform'] != platform:
            raise ValueError(f'S25 current {key} is not a verified retained release artifact')
        if expected_current and any(packed['retained'][checksum].get(field) != value for field, value in expected_current.items()):
            raise ValueError('Rebuild current S25 ' + key + ': its source/rules contract changed')
        packed['current'][key] = checksum
    if not packed['current']:
        return {}, {}
    files[(SLOT / 'index.json').as_posix()] = (json.dumps(packed, indent=2, sort_keys=True) + '\n').encode()
    return packed, files

def copy_release_payload(source: Path, output: Path, targets: list[str], *, required: bool = False, expected_current: dict | None = None) -> dict[str, str]:
    if source.resolve() == output.resolve() or source.resolve() in output.resolve().parents:
        raise ValueError('Stage S25 artifacts outside their source project')
    _, files = release_payload(source, targets, required=required, expected_current=expected_current)
    for relative, data in files.items():
        destination = output / relative
        if destination.exists() and (destination.is_symlink() or destination.read_bytes() != data):
            raise ValueError('Existing S25 staged bytes differ; preserve them: ' + relative)
    for relative, data in files.items():
        destination = output / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
    return {relative: sha(data) for relative, data in files.items()}
