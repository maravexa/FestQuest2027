#!/usr/bin/env bash
#
# build_no3d_templates.sh — build the custom Godot export templates the Icons TCG micro build ships on.
#
# The stock Godot 4.7.1 templates are 70 MiB (Linux) and 104 MiB (Windows), which is most of the
# shipped standalone. Icons & Minions is a 2D card game, so it is built against templates compiled
# with `disable_3d=yes` instead: 41 MiB and 44 MiB. See docs/systems/build/icons-tcg.md.
#
# Output lands in build/templates/, which is git-ignored and is exactly where the
# "Icons TCG — Linux/Windows" presets' custom_template/release paths point. Re-run this after
# bumping the engine version; nothing else needs to change.
#
#   Usage:  tools/build_no3d_templates.sh [godot-version]      (default: 4.7.1-stable)
#
# Requirements: git, python3 (for a scons venv), gcc, and x86_64-w64-mingw32-gcc for the Windows
# cross-compile. Roughly 10 minutes on 12 cores and ~3 GB of scratch space.
set -euo pipefail

VERSION="${1:-4.7.1-stable}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${TMPDIR:-/tmp}/festquest-godot-build"
SRC="$WORK/godot-$VERSION"
VENV="$WORK/venv"
OUT="$REPO_ROOT/build/templates"
JOBS="$(( $(nproc) > 4 ? $(nproc) - 4 : 2 ))"

mkdir -p "$WORK" "$OUT"

if [[ ! -d "$SRC" ]]; then
	echo "==> cloning godot $VERSION"
	git clone --depth 1 --branch "$VERSION" https://github.com/godotengine/godot.git "$SRC"
fi

if [[ ! -x "$VENV/bin/scons" ]]; then
	echo "==> installing scons into $VENV"
	python3 -m venv "$VENV"
	"$VENV/bin/pip" -q install scons
fi

cd "$SRC"

# Shared flags. disable_3d is the point; the module opt-outs are 3D-only subsystems that
# disable_3d does not remove on its own. optimize=size trades a little speed for a smaller binary,
# which is the right trade for a 2D card game on integrated graphics.
COMMON=(
	target=template_release
	arch=x86_64
	production=yes
	disable_3d=yes
	optimize=size
	module_openxr_enabled=no
	module_webxr_enabled=no
	module_mobile_vr_enabled=no
	module_lightmapper_rd_enabled=no
	module_xatlas_unwrap_enabled=no
	module_raycast_enabled=no
)

echo "==> linux template"
"$VENV/bin/scons" platform=linuxbsd "${COMMON[@]}" -j"$JOBS"

echo "==> windows template (mingw cross-compile)"
# d3d12=no: project.godot pins renderer/rendering_method="gl_compatibility" on every profile, so the
#   Direct3D 12 driver is never selected and its SDK is not worth installing.
# lto=none: mingw GCC 16.1 hits an internal compiler error in the LTO link stage
#   ("internal compiler error: in binds_to_current_def_p"). production=yes would otherwise force
#   lto=full. Costs a few MiB; drop this override once the toolchain is fixed.
"$VENV/bin/python3" misc/scripts/install_accesskit.py >/dev/null
"$VENV/bin/python3" misc/scripts/install_winrt.py >/dev/null
"$VENV/bin/scons" platform=windows use_mingw=yes d3d12=no lto=none "${COMMON[@]}" -j"$JOBS"

cp -f bin/godot.linuxbsd.template_release.x86_64 "$OUT/"
cp -f bin/godot.windows.template_release.x86_64.exe "$OUT/"
cp -f bin/godot.windows.template_release.x86_64.console.exe "$OUT/"

echo
echo "==> installed into $OUT"
ls -la "$OUT"
