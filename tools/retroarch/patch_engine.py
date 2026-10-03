#!/usr/bin/env python3
"""Apply the adapter to an isolated, pinned Godot 4.7.2 checkout (never the game)."""
from pathlib import Path
import re
import shutil
import sys

root = Path(sys.argv[1]).resolve()
source = Path(__file__).resolve().parent

def replace(path, before, after):
    target = root / path
    text = target.read_text()
    if after in text:
        return
    if text.count(before) != 1:
        raise SystemExit(f'Engine patch no longer applies uniquely: {path}')
    target.write_text(text.replace(before, after, 1))

for name in ('retroarch_core.cpp', 'thread_local_cleanup.cpp', 'retroarch.exports.map', 'libretro.h'):
    shutil.copy2(source / name, root / 'platform/linuxbsd' / name)
replace('platform/linuxbsd/SCsub', 'common_linuxbsd = [', 'common_linuxbsd = [\n    "retroarch_core.cpp",')
replace('platform/linuxbsd/SCsub', '    "retroarch_core.cpp",', '    "retroarch_core.cpp",\n    "thread_local_cleanup.cpp",')
replace('platform/linuxbsd/SCsub', 'import platform_linuxbsd_builders',
        'import platform_linuxbsd_builders\nenv.Append(LINKFLAGS=["-Wl,--wrap=__cxa_thread_atexit", "-Wl,--version-script=platform/linuxbsd/retroarch.exports.map"])')
replace('drivers/gles3/rasterizer_gles3.cpp', '\tbool glad_loaded = false;',
        '\textern void (*festquest_gl_proc(const char *))();\n\tbool glad_loaded = gladLoadGL((GLADloadfunc)festquest_gl_proc) != 0;')

version = re.search(r'^const BUILD_VERSION: String = "([^"]+)"', (source.parents[1] / 'autoloads/constants/constants.gd').read_text(), re.M)[1]
(root / 'platform/linuxbsd/retroarch_version.h').write_text(f'#define ICONSMINI_BUILD_VERSION "{version}"\n')
