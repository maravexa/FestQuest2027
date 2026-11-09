#!/usr/bin/env python3
"""Offline platform preflight and unsigned Android package validation; never installs or deploys."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import zipfile
from recovery_build_manifest import generate, canonical, NATIVE_LIBRARIES
from repair_android_export import repair

ROOT = Path(__file__).resolve().parents[1]
ERROR = re.compile(r'SCRIPT ERROR:|(?:^|\s)ERROR:|^FAIL\b', re.M)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def elf_arch(data: bytes) -> int:
    if len(data) < 64 or data[:6] != b'\x7fELF\x02\x01':
        raise ValueError('Expected little-endian ELF64 native library')
    if struct.unpack_from('<H', data, 16)[0] != 3:
        raise ValueError('Native library is not an ELF shared object')
    return struct.unpack_from('<H', data, 18)[0]


def android_elf_alignment(data: bytes) -> list[int]:
    if elf_arch(data) != 183:
        raise ValueError('Android library is not arm64')
    offset = struct.unpack_from('<Q', data, 32)[0]
    size, count = struct.unpack_from('<HH', data, 54)
    if size < 56 or count == 0 or offset + size*count > len(data):
        raise ValueError('Invalid ELF program headers')
    alignments = []
    for index in range(count):
        start = offset + index*size
        if struct.unpack_from('<I', data, start)[0] != 1:
            continue
        file_offset, address = struct.unpack_from('<QQ', data, start+8)
        alignment = struct.unpack_from('<Q', data, start+48)[0]
        if alignment < 16384 or alignment & (alignment-1) or file_offset % 16384 != address % 16384:
            raise ValueError('Android ELF load segment is not 16KiB compatible')
        alignments.append(alignment)
    if not alignments:
        raise ValueError('ELF has no load segments')
    return alignments


def validate_apk(apk: Path, source: Path) -> dict:
    expected = generate(source, ['android'])
    native_name = NATIVE_LIBRARIES['android']
    with zipfile.ZipFile(apk) as archive:
        names = archive.namelist()
        if len(names) != len(set(names)):
            raise ValueError('Duplicate APK entries')
        required = ['assets/shared/persistence/recovery-build.json',
                    'assets/icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gdc',
                    'assets/icons_tcg/scripts/persistence/tcg_session_coordinator.gdc',
                    'assets/mods/iconic_elements/scripts/match_recovery.gdc',
                    'assets/mods/iconic_elements/native/bin/iconic_elements.gdextension',
                    'lib/arm64-v8a/' + native_name, 'lib/arm64-v8a/libgodot_android.so']
        missing = set(required) - set(names)
        if missing:
            raise ValueError('Missing APK recovery dependencies: ' + ', '.join(sorted(missing)))
        if 'assets/icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd' in names:
            raise ValueError('Recovery source was not stripped')
        provenance = json.loads(archive.read(required[0]))
        if provenance != expected or provenance['checksum'] != sha(canonical(provenance['record'])):
            raise ValueError('Packaged recovery provenance differs from staged source/native bytes')
        library = archive.read('lib/arm64-v8a/' + native_name)
        if elf_arch(library) != 183 or sha(library) != expected['record']['native'][native_name]['sha256']:
            raise ValueError('Android native library ABI or digest mismatch')
        abis = sorted({name.split('/')[1] for name in names if name.startswith('lib/') and name.endswith('.so')})
        if abis != ['arm64-v8a']:
            raise ValueError('Unexpected APK ABI set: ' + repr(abis))
        alignments = {name: android_elf_alignment(archive.read(name)) for name in names if name.startswith('lib/') and name.endswith('.so')}
        return {'elf_load_alignments': alignments, 'required_entries': required, 'abis': abis, 'recovery_checksum': provenance['checksum'],
                'native_sha256': sha(library), 'apk_sha256': sha(apk.read_bytes()), 'runtime_tested': False}


def preflight(source: Path, templates: Path, sdk: Path, java: Path) -> dict:
    result = {}
    for target, library in NATIVE_LIBRARIES.items():
        artifact = source / 'mods/iconic_elements/native/bin' / library
        failures = []
        detail = {'runtime_tested': False, 'native_library': str(artifact)}
        try:
            record = generate(source, [target])
            data = artifact.read_bytes()
            metadata = json.loads((artifact.parent/'build-info.json').read_text())['artifacts'][library]
            triples = {'linux': 'x86_64-unknown-linux-gnu', 'android': 'aarch64-linux-android', 'windows': 'x86_64-pc-windows-gnu'}
            accepted_targets = [triples[target]] + (['x86_64-pc-windows-msvc'] if target == 'windows' else [])
            if metadata.get('target') not in accepted_targets or metadata.get('profile') != 'release':
                raise ValueError('Native artifact target/profile metadata mismatch')
            if target in ('linux', 'android') and elf_arch(data) != (62 if target == 'linux' else 183):
                raise ValueError('Native ELF architecture mismatch')
            if target == 'windows':
                offset = struct.unpack_from('<I', data, 60)[0] if len(data) >= 64 else len(data)
                if data[:2] != b'MZ' or len(data) < offset+26 or data[offset:offset+4] != b'PE\0\0' or struct.unpack_from('<H', data, offset+4)[0] != 0x8664:
                    raise ValueError('Expected x86_64 Windows PE library')
            detail['native_verified'] = record['record']['native'][library]
        except (OSError, ValueError, KeyError) as error:
            failures.append(str(error))
        template_name = {'linux': 'linux_release.x86_64', 'windows': 'windows_release_x86_64.exe', 'android': 'android_release.apk'}[target]
        detail['official_template_present'] = (templates / template_name).is_file()
        if not detail['official_template_present']:
            failures.append('Missing official export template ' + template_name)
        if target == 'windows':
            targets = sorted(Path.home().glob('.rustup/toolchains/*/lib/rustlib/x86_64-pc-windows-gnu/lib'))
            detail['installed_gnu_rust_targets'] = [str(path) for path in targets]
            detail['gnu_linker'] = shutil.which('x86_64-w64-mingw32-gcc')
            detail['gnu_crt_present'] = bool(list(Path('/usr').glob('x86_64-w64-mingw32/lib/crt2.o')) + list(Path('/usr/lib/gcc').glob('x86_64-w64-mingw32/*/crt2.o')))
            detail['wine'] = shutil.which('wine')
            if not artifact.is_file() and (not targets or not detail['gnu_linker'] or not detail['gnu_crt_present']):
                failures.append('Offline Windows GNU rebuild needs installed Rust target, MinGW linker and CRT')
        if target == 'android':
            detail['sdk'] = str(sdk)
            detail['java_present'] = (java / 'bin/java').is_file()
            detail['build_tools'] = [str(path) for path in sorted((sdk / 'build-tools').glob('*')) if (path / 'aapt').is_file() and (path / 'zipalign').is_file()]
            if not detail['java_present'] or not detail['build_tools']:
                failures.append('Android package export needs Java and SDK build tools')
        detail['blockers'] = failures
        detail['package_inputs_ready'] = not failures
        result[target] = detail
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=ROOT)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--templates', type=Path, default=Path.home()/'.local/share/godot/export_templates/4.7.2.stable')
    parser.add_argument('--sdk', type=Path, default=Path.home()/'Android/Sdk')
    parser.add_argument('--java', type=Path, default=Path.home()/'.local/opt/temurin-17.0.21+9')
    parser.add_argument('--godot', type=Path)
    parser.add_argument('--export-android', action='store_true')
    args = parser.parse_args()
    output, source = args.output.resolve(), args.source.resolve()
    if output.exists() or output == source or source in output.parents:
        parser.error('Output must be new and outside source')
    if args.export_android and not args.godot:
        parser.error('--export-android requires --godot')
    output.mkdir(parents=True)
    report = {'scope': 'Offline preflight and optional unsigned Android static package checks; no device execution or deployment',
              'preflight': preflight(source, args.templates, args.sdk, args.java), 'stages': []}
    def save():
        (output/'report.json').write_text(json.dumps(report, indent=2)+'\n')
    save()
    if not args.export_android:
        return 0
    if not report['preflight']['android']['package_inputs_ready']:
        return 1
    environment = os.environ.copy()
    environment['JAVA_HOME'] = str(args.java)
    environment['ANDROID_HOME'] = str(args.sdk)
    environment['PATH'] = str(args.java/'bin') + os.pathsep + environment.get('PATH', '')
    for key, folder in [('XDG_DATA_HOME', 'data'), ('XDG_CONFIG_HOME', 'config'), ('XDG_CACHE_HOME', 'cache')]:
        environment[key] = str(output/folder)
        (output/folder).mkdir()
    def run(label, command):
        log = output/(label+'.log')
        with log.open('w') as stream:
            process = subprocess.run(command, env=environment, stdout=stream, stderr=subprocess.STDOUT, timeout=600)
        passed = process.returncode == 0 and not ERROR.search(log.read_text())
        report['stages'].append({'stage': label, 'command': command, 'passed': passed, 'returncode': process.returncode, 'log': str(log)})
        save()
        print(label, 'PASS' if passed else 'FAIL', flush=True)
        if not passed:
            raise ValueError(label+' failed; see '+str(log))
    try:
        prepared = output/'source'
        run('prepare', ['python3', str(source/'tools/prepare_tcg_release_source.py'), '--source', str(source), '--output', str(prepared), '--native-targets', 'android'])
        presets = prepared/'export_presets.cfg'
        text = presets.read_text()
        block = re.search(r'^\[preset\.(\d+)\]\n(?:(?!^\[).)*?^name="Icons TCG — Android".*?(?=^\[preset\.\d+\]|\Z)', text, re.M|re.S)
        if not block:
            raise ValueError('Missing Android product preset')
        section = re.sub(r'^custom_template/release="[^\n]*"$', 'custom_template/release='+json.dumps(str(args.templates/'android_release.apk')), block[0], flags=re.M)
        section = section.replace('package/signed=true', 'package/signed=false')
        presets.write_text(text[:block.start()]+section+text[block.end():])
        settings = output/'config/godot/editor_settings-4.7.tres'
        settings.parent.mkdir()
        settings.write_text('[gd_resource type="EditorSettings" format=3]\n\n[resource]\nexport/android/android_sdk_path = '+json.dumps(str(args.sdk))+'\nexport/android/java_sdk_path = '+json.dumps(str(args.java))+'\n')
        run('import', [str(args.godot), '--headless', '--editor', '--path', str(prepared), '--quit'])
        raw = output/'IconsTCG-unsigned-raw.apk'
        run('export', [str(args.godot), '--headless', '--path', str(prepared), '--export-release', 'Icons TCG — Android', str(raw)])
        repaired = output/'IconsTCG-unsigned-repaired.apk'
        repair(raw, args.templates/'android_release.apk', repaired, 'com.maravexa.iconstcg')
        build_tools = Path(report['preflight']['android']['build_tools'][-1])
        aligned = output/'IconsTCG-unsigned-aligned.apk'
        run('align', [str(build_tools/'zipalign'), '-P', '16', '-f', '4', str(repaired), str(aligned)])
        run('check-align', [str(build_tools/'zipalign'), '-c', '-P', '16', '4', str(aligned)])
        run('manifest', [str(build_tools/'aapt'), 'dump', 'xmltree', str(aligned), 'AndroidManifest.xml'])
        manifest = (output/'manifest.log').read_text()
        if 'com.maravexa.iconstcg.androidx-startup' not in manifest:
            raise ValueError('Missing repaired package-specific Startup authority')
        report['android_package'] = validate_apk(aligned, prepared)
        report['pass'] = True
        save()
        print('ANDROID STATIC RECOVERY PACKAGE: PASS (runtime not tested)', flush=True)
        return 0
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        report['error'] = str(error)
        report['pass'] = False
        save()
        print(error, flush=True)
        return 1

if __name__ == '__main__':
    raise SystemExit(main())
