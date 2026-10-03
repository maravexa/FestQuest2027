#!/usr/bin/env bash
# Build the Linux x86-64 Icons Mini 2D core and its separate content pack.
# Host prerequisites: bash, bubblewrap, curl, git, python3, tar, Godot 4.7.2.
# All compiler packages are installed in an ignored Ubuntu sysroot, never on the host.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
WORK="$ROOT/build/retroarch-work"
SYSROOT="$WORK/sysroot"
ENGINE="$WORK/godot"
OUT="$ROOT/build/retroarch"
GODOT_REV=ed1daf0bf001b61586d9930840f2f1394092c079
BASE_URL=https://cdimage.ubuntu.com/ubuntu-base/releases/22.04/release/ubuntu-base-22.04.5-base-amd64.tar.gz
BASE_SHA=242cd8898b33ea806ef5f13b1076ed7c76f9f989d18384452f7166692438ff1a
VERSION="$(sed -n 's/^const BUILD_VERSION: String = "\(.*\)"$/\1/p' autoloads/constants/constants.gd)"
[[ -n "$VERSION" ]] || { echo 'Cannot read BUILD_VERSION' >&2; exit 1; }
JOBS="${RETROARCH_BUILD_JOBS:-6}"
PACKAGE_ONLY=0
if [[ "${1:-}" == --package-only ]]; then PACKAGE_ONLY=1; shift; fi
[[ $# == 0 ]] || { echo 'Usage: tools/build_retroarch.sh [--package-only]' >&2; exit 2; }
mkdir -p "$WORK" "$OUT"
touch build/.gdignore

if (( ! PACKAGE_ONLY )); then
    for tool in bwrap curl git python3; do command -v "$tool" >/dev/null; done
    if [[ ! -x "$SYSROOT/usr/bin/g++" || ! -x "$SYSROOT/usr/local/bin/scons" ]]; then
        if [[ ! -f "$SYSROOT/etc/os-release" ]]; then
            curl --fail --location "$BASE_URL" --output "$WORK/ubuntu-base.tar.gz"
            printf '%s  %s\n' "$BASE_SHA" "$WORK/ubuntu-base.tar.gz" | sha256sum --check
            mkdir -p "$SYSROOT"
            tar --no-same-owner -xf "$WORK/ubuntu-base.tar.gz" -C "$SYSROOT"
        fi
        bwrap --unshare-user --uid 0 --gid 0 --bind "$SYSROOT" / --proc /proc --dev /dev \
            --ro-bind /etc/resolv.conf /etc/resolv.conf --setenv DEBIAN_FRONTEND noninteractive \
            /bin/bash -ec 'apt-get -o APT::Sandbox::User=root update
                apt-get -o APT::Sandbox::User=root install -y --no-install-recommends g++ python3-pip pkg-config ca-certificates binutils
                python3 -m pip install scons==4.8.1'
    fi
    if [[ ! -d "$ENGINE/.git" ]]; then
        git clone --depth 1 --branch 4.7.2-stable https://github.com/godotengine/godot.git "$ENGINE"
    fi
    [[ "$(git -C "$ENGINE" rev-parse HEAD)" == "$GODOT_REV" ]] || {
        echo "Unexpected engine checkout: expected $GODOT_REV" >&2; exit 1;
    }
    python3 tools/retroarch/patch_engine.py "$ENGINE"
    bwrap --unshare-user --uid 0 --gid 0 --bind "$SYSROOT" / --bind "$ROOT" /work \
        --proc /proc --dev /dev --tmpfs /tmp --setenv HOME /tmp \
        --setenv PATH /usr/local/bin:/usr/bin:/bin --chdir /work/build/retroarch-work/godot \
        /usr/local/bin/scons platform=linuxbsd target=template_release arch=x86_64 \
        library_type=shared_library disable_path_overrides=no disable_3d=yes optimize=size lto=none debug_symbols=no \
        use_static_cpp=yes x11=no wayland=no vulkan=no opengl3=yes alsa=no pulseaudio=no \
        dbus=no speechd=no fontconfig=no udev=no sdl=no use_sowrap=no accesskit=no \
        module_openxr_enabled=no module_webxr_enabled=no module_mobile_vr_enabled=no \
        module_lightmapper_rd_enabled=no module_xatlas_unwrap_enabled=no module_raycast_enabled=no \
        -j"$JOBS"
    cp "$ENGINE/bin/libgodot.linuxbsd.template_release.x86_64.so" "$OUT/iconsmini_godot.runtime"
    strip --strip-unneeded "$OUT/iconsmini_godot.runtime"
    bwrap --unshare-user --uid 0 --gid 0 --bind "$SYSROOT" / --bind "$ROOT" /work \
        --proc /proc --dev /dev --tmpfs /tmp --setenv PATH /usr/bin:/bin --chdir /work \
        /usr/bin/gcc -std=c11 -O2 -Wall -Wextra -Werror -fPIC -shared \
        -I/work/build/retroarch-work/godot/platform/linuxbsd tools/retroarch/loader.c \
        -o /work/build/retroarch/iconsmini_libretro.so -ldl
    strip --strip-unneeded "$OUT/iconsmini_libretro.so"
fi
[[ -s "$OUT/iconsmini_libretro.so" ]] || { echo 'Build the core first.' >&2; exit 1; }
# This preset supplies the product tags and the same filters as Icons Mini 2D Linux.
godot --headless --export-pack 'Icons Mini 2D — RetroArch Linux' "$OUT/IconsMini2D-$VERSION.pck"
cp tools/retroarch/iconsmini_libretro.info "$OUT/"
cp tools/retroarch/STEAM_DECK.md "$OUT/README.md"
mkdir -p "$OUT/licenses"
cp tools/retroarch/LICENSE "$OUT/licenses/adapter-MIT.txt"
cp "$ENGINE/LICENSE.txt" "$OUT/licenses/Godot-MIT.txt"
cp "$ENGINE/COPYRIGHT.txt" "$OUT/licenses/Godot-third-party.txt"
cp "$SYSROOT/usr/share/doc/libstdc++6/copyright" "$OUT/licenses/GCC-runtime.txt"
cp tools/retroarch/libretro.h "$OUT/licenses/libretro.h"
python3 tools/retroarch/package.py "$OUT" "$VERSION"
echo "Package: $OUT/IconsMini2D-$VERSION-RetroArch-linux-x86_64.tar.gz"
