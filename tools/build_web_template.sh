#!/usr/bin/env bash
# Build the Icons TCG custom Web template from the pinned engine source.
# Usage: tools/build_web_template.sh [godot-tag] [threads:yes|no]
# The default tag comes from .godot-version; threads must match the export preset.
# Requires git/python3. The exact Emscripten release comes from that engine tag's CI config.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-$(cat "$REPO_ROOT/.godot-version")-stable}"
THREADS="${2:-yes}"
[[ "$THREADS" == "yes" || "$THREADS" == "no" ]] || { echo "threads must be yes or no" >&2; exit 2; }
WORK="${TMPDIR:-/tmp}/festquest-godot-build"
SRC="$WORK/godot-$VERSION"
VENV="$WORK/venv"
EMSDK="$WORK/emsdk"
OUT="$REPO_ROOT/build/templates"

# See tools/build_web.sh: build/ must never be scanned by the editor, and .gdignore cannot be
# committed because build/ is git-ignored.
mkdir -p "$WORK" "$OUT" && : > "$REPO_ROOT/build/.gdignore"

if [[ ! -d "$SRC" ]]; then
	echo "==> cloning godot $VERSION"
	git clone --depth 1 --branch "$VERSION" https://github.com/godotengine/godot.git "$SRC"
fi

if [[ ! -x "$VENV/bin/scons" ]]; then
	echo "==> installing scons into $VENV"
	python3 -m venv "$VENV"
	"$VENV/bin/pip" -q install scons
fi

# Emscripten version: read it out of the engine's own web CI workflow rather than pinning a number
# here, so bumping VERSION picks up the matching toolchain automatically.
EM_VERSION="$(python3 - "$SRC/.github/workflows/web_builds.yml" <<'PY_VERSION'
import pathlib, re, sys
match = re.search(r'^\s*EM_VERSION:\s*["\']?([0-9]+\.[0-9]+\.[0-9]+)', pathlib.Path(sys.argv[1]).read_text(), re.M)
if not match:
    raise SystemExit("Cannot read exact Emscripten version from engine source CI")
print(match.group(1))
PY_VERSION
)"
echo "==> emscripten $EM_VERSION (from godot CI config)"

if ! command -v emcc >/dev/null 2>&1 || ! emcc --version | head -1 | grep -Fq "$EM_VERSION"; then
	if [[ ! -d "$EMSDK" ]]; then
		echo "==> cloning emsdk"
		git clone --depth 1 https://github.com/emscripten-core/emsdk.git "$EMSDK"
	fi
	"$EMSDK/emsdk" install "$EM_VERSION"
	"$EMSDK/emsdk" activate "$EM_VERSION"
	# shellcheck disable=SC1091
	source "$EMSDK/emsdk_env.sh"
fi
emcc --version | head -1

cd "$SRC"

# Keep the checked no-3D/module configuration aligned with BuildProfile and exported smoke tests.
# Removing a module can break parsing even when a product hides the corresponding UI.
"$VENV/bin/scons" platform=web \
	target=template_release \
	production=yes \
	threads="$THREADS" \
	disable_3d=yes \
	disable_physics_2d=yes \
	disable_navigation_2d=yes \
	disable_xr=yes \
	optimize=size_extra \
	module_openxr_enabled=no \
	module_webxr_enabled=no \
	module_mobile_vr_enabled=no \
	module_lightmapper_rd_enabled=no \
	module_xatlas_unwrap_enabled=no \
	module_raycast_enabled=no \
	module_theora_enabled=no \
	module_upnp_enabled=no \
	module_websocket_enabled=no \
	module_webrtc_enabled=no \
	module_camera_enabled=no \
	module_mp3_enabled=no \
	module_tinyexr_enabled=no \
	module_dds_enabled=no \
	module_ktx_enabled=no \
	module_hdr_enabled=no \
	module_bmp_enabled=no \
	module_tga_enabled=no \
	module_basis_universal_enabled=no \
	module_astcenc_enabled=no \
	module_etcpak_enabled=no \
	module_interactive_music_enabled=no \
	module_visual_shader_enabled=no \
	-j"$(( $(nproc) > 4 ? $(nproc) - 2 : 2 ))"

SUFFIX=""
[[ "$THREADS" == "no" ]] && SUFFIX="_nothreads"
cp -f "bin/godot.web.template_release.wasm32${SUFFIX}.zip" "$OUT/web${SUFFIX}_release_no3d.zip"

python3 "$REPO_ROOT/tools/write_tcg_template_manifest.py" --kind web --source "$SRC" \
	--output "$OUT" --version "$VERSION" --threads "$THREADS"

echo
echo "==> installed into $OUT"
ls -la "$OUT"
echo "==> wasm size inside the template:"
unzip -l "$OUT/web${SUFFIX}_release_no3d.zip"
