#!/usr/bin/env bash
# Build the Icons TCG Linux/Windows no-3D release templates from the pinned engine source.
# Usage: tools/build_no3d_templates.sh [godot-tag] (defaults to .godot-version + -stable)
# Requires git, python3/venv, a native C++ toolchain and MinGW x86_64 cross compiler.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-$(cat "$REPO_ROOT/.godot-version")-stable}"
WORK="${TMPDIR:-/tmp}/festquest-godot-build"
SRC="$WORK/godot-$VERSION"
VENV="$WORK/venv"
OUT="$REPO_ROOT/build/templates"
JOBS="$(( $(nproc) > 4 ? $(nproc) - 4 : 2 ))"

mkdir -p "$WORK" "$OUT"
: > "$REPO_ROOT/build/.gdignore"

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

python3 "$REPO_ROOT/tools/write_tcg_template_manifest.py" --kind native --source "$SRC" \
	--output "$OUT" --version "$VERSION"

echo
echo "==> installed into $OUT"
ls -la "$OUT"
