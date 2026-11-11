#!/usr/bin/env python3
"""Prepare a disposable TCG source tree without importing excluded 3D assets."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

import recovery_build_manifest
from s25_artifact_payload import copy_release_payload, source_contract


ROOT = Path(__file__).resolve().parents[1]
# These asset trees must also be excluded by every selected TCG export preset.
EXCLUDED_IMPORT_ROOTS = (
    "shared/migrate/assets", "ff27/assets", "shared/data/outfits",
    "shared/3d/bodies", "empire_icon/assets",
)
NATIVE_MOD_PAYLOAD = Path("mods/iconic_elements/native/bin")


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def strip_card_model(data: bytes) -> bytes:
    text = data.decode()
    if 'script_class="CardDefinition"' not in text.splitlines()[0]:
        return data
    model = re.search(r'^model_scene\s*=\s*ExtResource\("([^"]+)"\)\s*$', text, re.M)
    if model is None:
        return data
    resource_id = model.group(1)
    text = text[:model.start()] + text[model.end():]
    if f'ExtResource("{resource_id}")' not in text:
        pattern = r'^\[ext_resource [^\n]*id="' + re.escape(resource_id) + r'"\]\n'
        text, removed = re.subn(pattern, '', text, flags=re.M)
        if removed != 1:
            raise ValueError(f"Expected exactly one model external resource: {resource_id}")
        text = re.sub(r'load_steps=(\d+)', lambda m: f'load_steps={int(m[1]) - 1}', text, count=1)
    return text.encode()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=ROOT)
    parser.add_argument('--output', type=Path, required=True, help='New disposable directory')
    parser.add_argument('--native-targets', nargs='+', choices=['linux', 'windows', 'android'], default=['linux', 'windows', 'android'], help='Explicit targeted staging; default requires every supported native artifact')
    args = parser.parse_args()
    source = args.source.resolve()
    output = args.output.resolve()
    if output == source or source in output.parents:
        parser.error('Output must be outside the source tree')
    if output.exists():
        parser.error('Output must not already exist')
    presets = (source / 'export_presets.cfg').read_text()
    selected = []
    # Godot ConfigFile permits multiline values that Python's INI parser does not.
    # Only these two single-line preset metadata fields are relevant to staging.
    for section in re.findall(r'^\[preset\.\d+\]\n(.*?)(?=^\[|\Z)', presets, re.M | re.S):
        match = re.search(r'^name=("[^\n]*")$', section, re.M)
        name = json.loads(match[1]) if match else ''
        if not name.startswith('Icons TCG — '):
            continue
        match = re.search(r'^exclude_filter=("[^\n]*")$', section, re.M)
        excluded = {s.strip() for s in json.loads(match[1]).split(',')} if match else set()
        missing = [root for root in EXCLUDED_IMPORT_ROOTS if root + '/*' not in excluded]
        if missing:
            parser.error(f'{name} does not exclude these staging-only omissions: {missing}')
        selected.append(name)
    if not selected:
        parser.error('No TCG export presets found')
    paths = subprocess.check_output(
        ['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z'], cwd=source,
    ).decode().split('\0')
    output.mkdir(parents=True)
    originals: dict[str, str] = {}
    staged: dict[str, str] = {}
    stripped = []
    for name in sorted(set(paths)):
        if name == recovery_build_manifest.MANIFEST.as_posix():
            continue  # Regenerated below; a stale generated file is never a release input.
        if not name or any(name == p or name.startswith(p + '/') for p in EXCLUDED_IMPORT_ROOTS):
            continue
        path = source / name
        if not path.is_file():
            continue
        if path.is_symlink():
            raise ValueError(f'Review source symlink before staging: {name}')
        data = path.read_bytes()
        prepared = strip_card_model(data) if name.endswith('.tres') else data
        dest = output / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(prepared)
        shutil.copymode(path, dest)
        originals[name] = digest(data)
        staged[name] = digest(prepared)
        if data != prepared:
            stripped.append(name)
    # Native mod binaries are reproducible release inputs generated before staging and deliberately
    # ignored by Git. Copy them explicitly so a clean release tree cannot silently export the UI
    # without its Original rules engine.
    native_payload = source / NATIVE_MOD_PAYLOAD
    required_native = ["build-info.json", "iconic_elements.gdextension"] + [
        recovery_build_manifest.NATIVE_LIBRARIES[target] for target in dict.fromkeys(args.native_targets)
    ]
    for filename in required_native:
        path = native_payload / filename
        if not path.is_file() or path.stat().st_size == 0:
            parser.error(f"Missing native Iconic Elements release payload: {path}")
        name = (NATIVE_MOD_PAYLOAD / filename).as_posix()
        data = path.read_bytes()
        dest = output / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        shutil.copymode(path, dest)
        originals[name] = digest(data)
        staged[name] = digest(data)
    # Player S25 is a separate sealed release input. Preserve every retained selected-target
    # artifact; never copy development binaries into its production index.
    s25_hashes = copy_release_payload(source, output, args.native_targets, required=True, expected_current=source_contract(source))
    originals.update({name: digest((source / name).read_bytes()) for name in s25_hashes})
    staged.update(s25_hashes)
    recovery_manifest = recovery_build_manifest.write(output, args.native_targets)
    generated_name = recovery_manifest.relative_to(output).as_posix()
    staged[generated_name] = digest(recovery_manifest.read_bytes())
    templates = source / 'build/templates'
    if templates.is_dir():
        shutil.copytree(templates, output / 'build/templates')
        (output / 'build/.gdignore').touch()
    report = {
        'source': str(source), 'output': str(output), 'presets': selected,
        'native_targets': args.native_targets, 'generated_recovery_manifest': generated_name,
        'omitted_asset_roots': list(EXCLUDED_IMPORT_ROOTS), 'stripped_card_models': stripped,
        'source_sha256': originals, 'staged_sha256': staged,
    }
    (output / 'build').mkdir(exist_ok=True)
    (output / 'build/.gdignore').touch()
    (output / 'build/preparation-manifest.json').write_text(json.dumps(report, indent=2) + '\n')
    print(f'TCG staging: {len(staged)} files; {len(stripped)} model references removed from copies; {output}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
