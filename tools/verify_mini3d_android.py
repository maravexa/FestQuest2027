#!/usr/bin/env python3
"""Inspect a unified Icons Mini or legacy Mini3D APK and its packaged resources.

Read-only. Manifest/signature/ZIP alignment/device checks remain Android SDK work.
Resource references follow exported .import/.remap entries; no game is launched.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import re
import zipfile
import struct
from recovery_build_manifest import generate

MANIFEST = 'assets/shared/persistence/recovery-build.json'
ROOTS = ('shared/data/outfits/', 'ff27/assets/terrain/', 'ff27/assets/characters/', 'shared/3d/bodies/')
GAMES = ('icons_tcg/scenes/tcg_main.tscn', 'icons_td/scenes/td_main.tscn', 'empire_icon/scenes/ei_main.tscn', 'icon_arena/scenes/ia_main.tscn', 'icon_brawl/scenes/ib_main.tscn')

def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def resolved(z: zipfile.ZipFile, source: str) -> str:
    names = set(z.namelist())
    visited = set()
    while True:
        name = 'assets/' + source.removeprefix('res://')
        if name in visited:
            raise ValueError('Export remap cycle: ' + source)
        visited.add(name)
        for suffix in ('.import', '.remap'):
            if name + suffix in names:
                text = z.read(name + suffix).decode().rstrip('\0')
                paths = re.findall(r'^path(?:\.[^=]+)?="res://([^\"]+)"$', text, re.M)
                if len(paths) != 1:
                    raise ValueError('Ambiguous/absent Android export remap: ' + source)
                source = paths[0]
                break
        else:
            if name not in names:
                raise ValueError('Absent resource: ' + source)
            return name


def verify_sparse(z: zipfile.ZipFile) -> int:
    data = z.read('assets/assets.sparsepck')
    if len(data) < 108:
        raise ValueError('Truncated sparse pack')
    magic, version, major, minor, patch, flags, base, offset = struct.unpack_from('<4sIIIIIQQ', data)
    if (magic, version, flags, base) != (b'GDPC', 4, 6, 0) or offset < 104 or offset + 4 > len(data):
        raise ValueError('Unsupported Android sparse pack')
    count, = struct.unpack_from('<I', data, offset)
    pos = offset + 4
    if count > (len(data) - pos) // 40:
        raise ValueError('Impossible sparse directory count')
    seen = set()
    for _ in range(count):
        if pos + 4 > len(data):
            raise ValueError('Truncated sparse path')
        length, = struct.unpack_from('<I', data, pos)
        pos += 4
        if not length or length % 4 or length > 65536 or pos + length + 36 > len(data):
            raise ValueError('Invalid sparse path length')
        path = data[pos:pos + length].rstrip(b'\0').decode()
        pos += length
        if path.startswith('res://'):
            path = path[6:]
        if not path or path in seen or '\\' in path or ':' in path or any(p in ('', '.', '..') for p in path.split('/')):
            raise ValueError('Unsafe/duplicate sparse path')
        seen.add(path)
        ofs, size, md5, entry_flags = struct.unpack_from('<QQ16sI', data, pos)
        pos += 36
        if ofs or entry_flags:
            raise ValueError('Unsupported sparse entry flags/offset')
        payload = z.read('assets/' + path)
        if len(payload) != size or hashlib.md5(payload, usedforsecurity=False).digest() != md5:
            raise ValueError('Sparse resource checksum/size differs: ' + path)
    if len(data) - pos > 7 or data[pos:].strip(b'\0'):
        raise ValueError('Unexpected sparse directory trailer')
    return count


def verify_dedup(z: zipfile.ZipFile) -> dict:
    path = 'assets/shared/data/texture_dedup.json'
    if path not in z.namelist():
        return {'enabled': False}
    data = json.loads(z.read(path))
    if data.get('schema') != 1 or not data.get('aliases') or not data.get('removed'):
        raise ValueError('Invalid/empty deduplication manifest')
    for source, row in data['aliases'].items():
        if not source.startswith('res://') or not row.get('uid'):
            raise ValueError('Invalid original texture path/UID')
        imported = z.read('assets/' + source[6:] + '.import').decode()
        uid = re.search(r'^uid="([^\"]+)"$', imported, re.M)
        if uid is None or uid[1] != row['uid']:
            raise ValueError('Original texture UID differs: ' + source)
        payload = z.read(resolved(z, source))
        if digest(payload) != row['sha256'] or payload != z.read(resolved(z, row['original'])):
            raise ValueError('Texture alias payload differs: ' + source)
        if resolved(z, source) != 'assets/' + row['canonical'][6:]:
            raise ValueError('Unexpected canonical texture path')
    saved = 0
    for original, canonical in data['removed'].items():
        if 'assets/' + original[6:] in z.namelist():
            raise ValueError('Redundant payload still packaged: ' + original)
        name = resolved(z, original)
        if name != 'assets/' + canonical[6:]:
            raise ValueError('Internal texture remap differs: ' + original)
        saved += len(z.read(name))
    if saved != data['saved_payload_bytes']:
        raise ValueError('Deduplication byte accounting differs')
    return {'enabled': True, 'source_aliases': len(data['aliases']), 'internal_aliases': len(data['removed']), 'saved_payload_bytes': saved, 'source_uids_retained': True}

def verify_elements(z: zipfile.ZipFile, source: Path) -> list[str]:
    """Check the native Original engine and any retained, hash-paired S25 engines."""
    mod = "mods/iconic_elements"
    native = f"{mod}/native/bin"
    original = "libiconic_elements_native.android.arm64.so"
    licenses = (f"{mod}/third_party/openEtG-LICENSE", "icon_brawl/assets/music/LICENSE.txt")
    for path in (f"{mod}/mod.json", f"{native}/iconic_elements.gdextension", *licenses):
        z.getinfo("assets/" + path)
    resolved(z, f"{mod}/scripts/backend.gd")
    artifacts = json.loads((source / native / "build-info.json").read_text())["artifacts"]
    if digest(z.read("lib/arm64-v8a/" + original)) != artifacts[original]["sha256"]:
        raise ValueError("Packaged Original backend differs from the exact native build")
    expected = [original]
    source_index = f"{mod}/native/s25-bin/index.json"
    index_path = "assets/" + source_index
    source_manifest = source / source_index
    source_current = json.loads(source_manifest.read_text())["current"] if source_manifest.is_file() else {}
    if (index_path in z.namelist()) != ("android.arm64" in source_current):
        raise ValueError("Packaged S25 index availability diverges from the source index")
    if index_path in z.namelist():
        index = json.loads(z.read(index_path))
        if set(index["current"]) != {"android.arm64"}:
            raise ValueError("Unexpected target in the retained S25 index")
        if index["current"]["android.arm64"] != source_current["android.arm64"]:
            raise ValueError("Packaged S25 Android selection differs from its recorded selection")
        if index["current"]["android.arm64"] not in index["retained"]:
            raise ValueError("S25 Android runtime is not in the packaged retention set")
        for hash_value, row in index["retained"].items():
            library = row["library"].removeprefix("res://")
            library_name = Path(library).name
            check_input = (Path(library).parent / "library-hash-input.bin").as_posix()
            if row["sha256"] != hash_value or digest(z.read("lib/arm64-v8a/" + library_name)) != hash_value:
                raise ValueError("Packaged S25 backend differs from its native artifact index")
            if digest(z.read("assets/" + check_input)) != hash_value:
                raise ValueError("S25 asset hash input differs from the ABI library")
            descriptor = row["descriptor"].removeprefix("res://")
            if digest(z.read("assets/" + descriptor)) != row["descriptor_sha256"]:
                raise ValueError("S25 descriptor differs from its native artifact index")
            expected.append(library_name)
    return expected


def inspect(apk: Path, source: Path, baseline: Path | None = None, unified: bool = False) -> dict:
    with zipfile.ZipFile(apk) as z:
        names = z.namelist()
        if len(names) != len(set(names)) or z.testzip() is not None:
            raise ValueError('Duplicate or corrupt ZIP entries')
        libraries = sorted(n for n in names if n.startswith('lib/') and n.endswith('.so'))
        expected_native = ['libc++_shared.so', 'libgodot_android.so']
        if unified:
            expected_native.extend(verify_elements(z, source))
        if libraries != sorted('lib/arm64-v8a/' + lib for lib in expected_native):
            raise ValueError('Unexpected ABI or native payload: ' + repr(libraries))
        forbidden = ('assets/private_elements_audio/', 'assets/mods/iconic_elements/private_source_audio/',
                     'assets/mods/iconic_elements/tests/', 'assets/empire_export_validation/', 'assets/tools/')
        if not unified:
            forbidden += ('assets/mods/iconic_elements/native/',)
        if any(n.startswith(forbidden) or n.endswith('.gd') for n in names):
            raise ValueError('Unsupported/private/diagnostic or uncompiled source in product')
        if not unified and 'assets/mods/iconic_elements/mod.json' in names:
            raise ValueError('Mini3D unexpectedly includes built-in Elements mod')
        project = z.read('assets/project.binary')
        if b'icons_mini/scenes/mini_main.tscn' not in project or b'mobile_art' not in project:
            raise ValueError('Not the expected mobile-art Icons Mini launcher product')
        if (b'mini_unified' in project) != unified:
            raise ValueError('Unexpected unified product feature in the compiled project')
        if b'mini_2d' in project or b'private_elements_audio_bundled' in project:
            raise ValueError('Unexpected Mini2D/private feature')
        provenance = json.loads(z.read(MANIFEST))
        if provenance != generate(source, ['android'] if unified else []):
            raise ValueError('Packaged recovery provenance differs from exact staged sources')
        manifest = json.loads(z.read('assets/shared/data/asset_manifest.json'))
        advertised = manifest.get('images', []) + manifest.get('models', [])
        for path in advertised:
            resolved(z, path)
        for path in GAMES:
            resolved(z, path)
        if unified:
            for song in ('from_here_to_where.ogg', 'basilisk_boss_battle.ogg'):
                resolved(z, 'icon_brawl/assets/music/' + song)
        cards = sorted(n for n in names if n.startswith('assets/assets/card_art/s25/') and n.endswith('.png.import'))
        if not cards:
            raise ValueError('S25 card art absent')
        encoded_card_bytes = 0
        for n in cards:
            if b'type="PortableCompressedTexture2D"' not in z.read(n):
                raise ValueError('Card omitted mobile customization: ' + n)
            path = resolved(z, n.removeprefix('assets/').removesuffix('.import'))
            encoded_card_bytes += z.getinfo(path).compress_size
        with apk.open('rb') as stream:
            artifact_sha256 = hashlib.file_digest(stream, 'sha256').hexdigest()
        report = {'pass': True, 'apk': str(apk.resolve()), 'bytes': apk.stat().st_size,
                  'product': 'Icons Mini' if unified else 'Icons Mini 3D',
                  'sha256': artifact_sha256, 'uncompressed_zip_bytes': sum(i.file_size for i in z.infolist()),
                  'native_libraries': libraries, 'provenance_sources': len(provenance['record']['sources']),
                  'provenance_checksum': provenance['checksum'], 'asset_references': len(advertised),
                  'card_textures': len(cards), 'encoded_card_payload_bytes': encoded_card_bytes,
                  'device_tested': False, 'sparse_entries_validated': verify_sparse(z), 'texture_dedup': verify_dedup(z)}
        if baseline:
            with zipfile.ZipFile(baseline) as old:
                before = json.loads(old.read(MANIFEST))
                if before['record']['sources'] != provenance['record']['sources']:
                    raise ValueError('Game-owned recovery/rules source identity changed from stock product')
                scripts = sorted(n for n in names if n.endswith('.gdc') and not n.startswith('assets/addons/'))
                expected_changes = {'assets/shared/ui/audio_clip_preview.gdc', 'assets/addons/iconic_elements_export/iconic_elements_export_plugin.gdc', 'assets/addons/lowres_art/lowres_art_export_plugin.gdc'}
                if scripts != sorted(n for n in old.namelist() if n.endswith('.gdc') and not n.startswith('assets/addons/')):
                    raise ValueError('Production compiled script sets differ')
                for n in scripts:
                    if n not in expected_changes and z.read(n) != old.read(n):
                        raise ValueError('Production compiled behavior changed: ' + n)
                preserved = []
                # Large imported models/textures are byte-identical. Small resources
                # may contain remapped card artwork and therefore legitimately change.
                for n in names:
                    if not n.endswith('.import'):
                        continue
                    owner = n.removeprefix('assets/').removesuffix('.import')
                    if owner.startswith(ROOTS) or owner.startswith('assets/concept_art/s25/'):
                        a, b = resolved(old, owner), resolved(z, owner)
                        if old.read(a) != z.read(b):
                            raise ValueError('Authored 3D/concept import changed: ' + owner)
                        preserved.append(owner)
                report['baseline'] = {'apk': str(baseline.resolve()), 'bytes': baseline.stat().st_size,
                                      'unchanged_gdc': sum(z.read(n) == old.read(n) for n in scripts), 'expected_changed_scripts': sorted(expected_changes), 'unchanged_3d_concept_imports': len(preserved),
                                      'unchanged_game_identity': True}
        return report

def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--apk', type=Path, required=True)
    p.add_argument('--source', type=Path, required=True)
    p.add_argument('--baseline', type=Path)
    p.add_argument('--unified', action='store_true', help='Require the bundled native Iconic Elements runtime')
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args()
    if a.unified and a.baseline:
        p.error('--baseline compares two legacy 3D exports')
    report = inspect(a.apk, a.source, a.baseline, a.unified)
    a.output.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
