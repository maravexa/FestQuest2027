#!/usr/bin/env python3
"""Inspect an actual standalone Mini3D APK; compare optional stock-baseline payloads.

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
from recovery_build_manifest import generate

MANIFEST = 'assets/shared/persistence/recovery-build.json'
ROOTS = ('shared/data/outfits/', 'ff27/assets/terrain/', 'ff27/assets/characters/', 'shared/3d/bodies/')
GAMES = ('icons_tcg/scenes/tcg_main.tscn', 'icons_td/scenes/td_main.tscn', 'empire_icon/scenes/ei_main.tscn', 'icon_arena/scenes/ia_main.tscn', 'icon_brawl/scenes/ib_main.tscn')

def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def resolved(z: zipfile.ZipFile, source: str) -> str:
    name = 'assets/' + source.removeprefix('res://')
    for suffix in ('.import', '.remap'):
        if name + suffix in z.namelist():
            text = z.read(name + suffix).decode().rstrip('\0')
            # Export metadata can contain several texture formats; the selected path
            # or any platform-specific path must point to a real packaged resource.
            paths = re.findall(r'^path(?:\.[^=]+)?="res://([^\"]+)"$', text, re.M)
            available = ['assets/' + p for p in paths if 'assets/' + p in z.namelist()]
            if available:
                return available[0]
            raise ValueError('Unresolved export remap: ' + source)
    if name not in z.namelist():
        raise ValueError('Absent resource: ' + source)
    return name

def inspect(apk: Path, source: Path, baseline: Path | None = None) -> dict:
    with zipfile.ZipFile(apk) as z:
        names = z.namelist()
        if len(names) != len(set(names)) or z.testzip() is not None:
            raise ValueError('Duplicate or corrupt ZIP entries')
        libraries = sorted(n for n in names if n.startswith('lib/') and n.endswith('.so'))
        if libraries != ['lib/arm64-v8a/libc++_shared.so', 'lib/arm64-v8a/libgodot_android.so']:
            raise ValueError('Unexpected ABI or native payload: ' + repr(libraries))
        forbidden = ('assets/private_elements_audio/', 'assets/mods/iconic_elements/native/', 'assets/empire_export_validation/', 'assets/tools/')
        if any(n.startswith(forbidden) or n.endswith('.gd') for n in names):
            raise ValueError('Unsupported/private/diagnostic or uncompiled source in product')
        if 'assets/mods/iconic_elements/mod.json' in names:
            raise ValueError('Mini3D unexpectedly includes built-in Elements mod')
        project = z.read('assets/project.binary')
        if b'icons_mini/scenes/mini_main.tscn' not in project or b'mobile_art' not in project:
            raise ValueError('Not the expected mobile-art Mini3D launcher product')
        if b'mini_2d' in project or b'private_elements_audio_bundled' in project:
            raise ValueError('Unexpected Mini2D/private feature')
        provenance = json.loads(z.read(MANIFEST))
        if provenance != generate(source, []):
            raise ValueError('Packaged recovery provenance differs from exact staged sources')
        manifest = json.loads(z.read('assets/shared/data/asset_manifest.json'))
        advertised = manifest.get('images', []) + manifest.get('models', [])
        for path in advertised:
            resolved(z, path)
        for path in GAMES:
            resolved(z, path)
        cards = sorted(n for n in names if n.startswith('assets/assets/card_art/s25/') and n.endswith('.png.import'))
        if not cards:
            raise ValueError('S25 card art absent')
        encoded_card_bytes = 0
        for n in cards:
            if b'type="PortableCompressedTexture2D"' not in z.read(n):
                raise ValueError('Card omitted mobile customization: ' + n)
            path = resolved(z, n.removeprefix('assets/').removesuffix('.import'))
            encoded_card_bytes += z.getinfo(path).compress_size
        report = {'pass': True, 'apk': str(apk.resolve()), 'bytes': apk.stat().st_size,
                  'sha256': digest(apk.read_bytes()), 'uncompressed_zip_bytes': sum(i.file_size for i in z.infolist()),
                  'native_libraries': libraries, 'provenance_sources': len(provenance['record']['sources']),
                  'provenance_checksum': provenance['checksum'], 'asset_references': len(advertised),
                  'card_textures': len(cards), 'encoded_card_payload_bytes': encoded_card_bytes,
                  'device_tested': False}
        if baseline:
            with zipfile.ZipFile(baseline) as old:
                before = json.loads(old.read(MANIFEST))
                if before['record']['sources'] != provenance['record']['sources']:
                    raise ValueError('Game-owned recovery/rules source identity changed from stock product')
                scripts = sorted(n for n in names if n.endswith('.gdc'))
                expected_changes = {'assets/shared/ui/audio_clip_preview.gdc', 'assets/addons/iconic_elements_export/iconic_elements_export_plugin.gdc', 'assets/addons/lowres_art/lowres_art_export_plugin.gdc'}
                if scripts != sorted(n for n in old.namelist() if n.endswith('.gdc')):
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
                                      'unchanged_gdc': len(scripts) - len(expected_changes), 'expected_changed_scripts': sorted(expected_changes), 'unchanged_3d_concept_imports': len(preserved),
                                      'unchanged_game_identity': True}
        return report

def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--apk', type=Path, required=True)
    p.add_argument('--source', type=Path, required=True)
    p.add_argument('--baseline', type=Path)
    p.add_argument('--output', type=Path, required=True)
    a = p.parse_args()
    report = inspect(a.apk, a.source, a.baseline)
    a.output.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
