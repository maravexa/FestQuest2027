#!/usr/bin/env python3
"""Losslessly compress ETC2 CTEX entries in a NEW unsigned Mini3D APK.

Run before zipalign/signing. Image bytes, sparse index and native libraries do not
change. Physical Android performance acceptance is separate from this byte check.
"""
from __future__ import annotations
import argparse
import copy
import hashlib
import json
from pathlib import Path
import zipfile
import zlib


def signature(name: str) -> bool:
    parts = name.upper().split('/')
    return len(parts) == 2 and parts[0] == 'META-INF' and (parts[1] == 'MANIFEST.MF' or parts[1].endswith(('.SF', '.RSA', '.DSA', '.EC')))


def repack(source: Path, output: Path, level: int = 6) -> dict:
    if not 1 <= level <= 9 or source.resolve() == output.resolve() or output.exists():
        raise ValueError('Choose a compression level 1–9 and a new output file')
    changed = []
    with zipfile.ZipFile(source) as old:
        if len(old.namelist()) != len(set(old.namelist())) or old.testzip() is not None:
            raise ValueError('Duplicate or corrupt input ZIP')
        with source.open('rb') as file:
            file.seek(max(0, old.start_dir - 16))
            if file.read(16) == b'APK Sig Block 42' or any(signature(n) for n in old.namelist()):
                raise ValueError('Input must be unsigned; never modify a signed release')
        if 'assets/shared/data/texture_dedup.json' not in old.namelist() or b'texture_dedup' not in old.read('assets/project.binary'):
            raise ValueError('Expected a reviewed deduplicated Mini3D export')
        with zipfile.ZipFile(output, 'x') as new:
            for info in old.infolist():
                data = old.read(info.filename)
                target = copy.copy(info)
                if info.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
                    raise ValueError('Unsupported APK compression method')
                if (info.filename.startswith('assets/.godot/imported/')
                        and info.filename.endswith('.etc2.ctex') and info.compress_type == zipfile.ZIP_STORED):
                    if data[:4] != b'GST2':
                        raise ValueError('Invalid imported texture header')
                    encoder = zlib.compressobj(level, zlib.DEFLATED, -15)
                    estimate = encoder.compress(data) + encoder.flush()
                    if len(estimate) < len(data):
                        target.compress_type = zipfile.ZIP_DEFLATED
                        changed.append({'path': info.filename, 'before': info.compress_size, 'after': len(estimate)})
                new.writestr(target, data, compresslevel=level)
    with zipfile.ZipFile(source) as old, zipfile.ZipFile(output) as new:
        if old.namelist() != new.namelist() or new.testzip() is not None:
            raise ValueError('Output ZIP entry set/corruption changed')
        for name in old.namelist():
            if old.read(name) != new.read(name):
                raise ValueError('Resource bytes changed: ' + name)
    with output.open('rb') as file:
        output_sha256 = hashlib.file_digest(file, 'sha256').hexdigest()
    return {'input': str(source.resolve()), 'output': str(output.resolve()), 'level': level,
            'input_bytes': source.stat().st_size, 'output_bytes': output.stat().st_size,
            'saved_bytes': source.stat().st_size - output.stat().st_size,
            'changed_texture_entries': changed, 'all_resource_bytes_identical': True,
            'sha256': output_sha256,
            'unsigned': True, 'zip_alignment_required': True, 'android_performance_verified': False}


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('source', type=Path)
    p.add_argument('output', type=Path)
    p.add_argument('--level', type=int, default=6)
    p.add_argument('--report', type=Path, required=True)
    a = p.parse_args()
    report = repack(a.source, a.output, a.level)
    a.report.write_text(json.dumps(report, indent=2) + '\n')
    print(f"Lossless ETC2 repack: {len(report['changed_texture_entries'])} textures; {report['saved_bytes']:,} bytes saved. Unsigned; Android timing unverified.")
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
