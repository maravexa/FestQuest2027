# Icons Mini 2D libretro adapter

[`tools/build_retroarch.sh`](../../tools/build_retroarch.sh) builds a Linux x86-64 core and exports the separate Icons
Mini 2D PCK. Run from any directory; output is under `build/retroarch/`.

Host requirements: Linux x86-64, bubblewrap with unprivileged user namespaces,
Python 3, curl, git, tar, binutils, and the project's Godot 4.7.2 editor/import
cache. The script downloads a checksum-verified Ubuntu 22.04 base and installs
build packages inside `build/retroarch-work/sysroot/`, without modifying the host.
Allow several GB of disk space. `RETROARCH_BUILD_JOBS` defaults to 6.

Godot is pinned to `ed1daf0bf001b61586d9930840f2f1394092c079` (4.7.2-stable).
`patch_engine.py` copies the adapter into that ignored checkout and links the adapter into the Linux shared library, resolves GL
functions through RetroArch, restricts exports to the libretro API, and wraps
thread-local destructors so the runtime can unload completely. It rejects mismatched patch contexts. The public
libretro header is vendored at the commit in `libretro-header-revision.txt`.

The public core is a small C loader (`iconsmini_libretro.so`). Its companion
`iconsmini_godot.runtime` must be installed beside it. The loader opens a fresh
runtime for each content session because Godot 4.7.2 cannot safely reinitialize
its class registries after shutdown. API export restriction prevents GNU-unique
C++ symbols from pinning the runtime in memory; explicit thread-local cleanup
prevents main-thread destructors from keeping it resident. Hardware and keyboard
callbacks are dispatched through the loader so frontend-retained pointers remain
valid after unloading. If the frontend recreates its graphics context, the loader
restarts the runtime at the title with the existing profile. See [ADR 0004](../architecture/decisions/0004-libretro-runtime-lifetime.md).

The adapter derives from Godot's headless display implementation for its window
stubs, but uses the real GLES3 compatibility renderer with the frontend's OpenGL
3.3 context and framebuffer. It pumps the non-threaded dummy audio driver into
Libretro at 48 kHz, stereo, 800 frames per video frame. Godot runs at fixed 60 Hz;
RetroArch owns wall-clock pacing. Input and libretro callbacks run on the main
thread. Normal Godot worker threads remain available to the game.

`--package-only` re-exports content and packages an already built core. Use a full
build after changing adapter or engine source. `package.py` checks all required
libretro entry points and rejects glibc requirements newer than 2.35. It writes
checksums and a versioned archive containing only the current release.

See [Steam Deck installation](../../tools/retroarch/STEAM_DECK.md) and
[ADR 0003](../architecture/decisions/0003-icons-mini-libretro.md).

## Verification

The OpenGL smoke host `smoke.cpp` loads the actual shared core and PCK, exercises
two load/run/reset/unload cycles in one process, checks nonblank rendered frames
and audio callback counts, and saves screenshots. It requires SDL2 development
headers, OpenGL, and a display (or Xvfb). It is separate from the game build.

```sh
c++ -std=c++17 tools/retroarch/smoke.cpp -o build/retroarch-work/smoke \
    $(pkg-config --cflags --libs sdl2) -lGL -ldl
xvfb-run -a -s '-screen 0 1280x800x24' build/retroarch-work/smoke \
    "$PWD/build/retroarch/iconsmini_libretro.so" \
    "$PWD/build/retroarch/IconsMini2D-0.6.5-Alpha.pck" \
    "$PWD/build/retroarch-work/smoke-results"
```

Optional arguments are an input script (or `-`) and frame count. Input script
rows are `frame mouse_x mouse_y retropad_bitmask retro_keycode`; state persists
until the next row. The second lifecycle cycle intentionally uses no script.
Always also test inside RetroArch itself: the smoke host cannot prove frontend
integration or Steam Deck controls.

`SMOKE_CYCLES=20` exercises repeated unloading beyond the dynamic linker's
namespace limit. `SMOKE_CONTEXT_RESET=1` recreates the engine through the hardware
callbacks mid-session. `SMOKE_KEYBOARD_CALLBACK=1` exercises the keyboard callback
path instead of keyboard polling.
