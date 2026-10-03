#!/usr/bin/env python3
"""Check the public ABI, then package only this release's files."""
from pathlib import Path
import hashlib
import ctypes
import re
import subprocess
import sys
import tarfile

out, version = Path(sys.argv[1]), sys.argv[2]
core = out / 'iconsmini_libretro.so'
class SystemInfo(ctypes.Structure):
    _fields_ = [('name', ctypes.c_char_p), ('version', ctypes.c_char_p),
                ('extensions', ctypes.c_char_p), ('fullpath', ctypes.c_bool),
                ('block_extract', ctypes.c_bool)]
lib = ctypes.CDLL(str(core.resolve()))
info = SystemInfo()
lib.retro_get_system_info(ctypes.byref(info))
assert info.version.decode().startswith(version + ' / '), 'Core version is stale; rebuild without --package-only'

symbols = subprocess.check_output(['nm', '-D', '--defined-only', str(core)], text=True)
required = '''retro_api_version retro_init retro_deinit retro_get_system_info retro_get_system_av_info
retro_set_environment retro_set_video_refresh retro_set_audio_sample retro_set_audio_sample_batch
retro_set_input_poll retro_set_input_state retro_set_controller_port_device retro_load_game
retro_load_game_special retro_unload_game retro_run retro_reset retro_get_region retro_serialize_size
retro_serialize retro_unserialize retro_cheat_reset retro_cheat_set retro_get_memory_data retro_get_memory_size'''.split()
exported = {line.split()[-1] for line in symbols.splitlines()}
assert set(required) <= exported, f'Missing libretro symbols: {set(required) - exported}'
versions = set()
for binary in (core, out / 'iconsmini_godot.runtime'):
    abi = subprocess.check_output(['readelf', '--version-info', str(binary)], text=True)
    versions.update(tuple(map(int, m.split('.'))) for m in re.findall(r'GLIBC_([0-9.]+)', abi))
    header = binary.read_bytes()[:20]
    assert header[:5] == b'\x7fELF\x02' and header[18:20] == b'\x3e\x00', 'Expected Linux x86-64 ELF'
assert versions and max(versions) <= (2, 35), f'Core/runtime needs glibc {max(versions)}'
files = ['iconsmini_libretro.so', 'iconsmini_godot.runtime', 'iconsmini_libretro.info', f'IconsMini2D-{version}.pck', 'README.md']
files += [str(p.relative_to(out)) for p in sorted((out / 'licenses').iterdir())]
for f in files:
    assert (out / f).stat().st_size > 0, f'Empty artifact: {f}'
checksums = ''.join(f'{hashlib.sha256((out/f).read_bytes()).hexdigest()}  {f}\n' for f in files)
(out / 'SHA256SUMS').write_text(checksums)
files.append('SHA256SUMS')
with tarfile.open(out / f'IconsMini2D-{version}-RetroArch-linux-x86_64.tar.gz', 'w:gz') as archive:
    for f in files:
        archive.add(out / f, arcname=f'IconsMini2D-RetroArch/{f}')
print(f'All 25 libretro exports present; maximum glibc requirement: {".".join(map(str,max(versions)))}')
