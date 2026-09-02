#!/usr/bin/env bash
#
# build_web_template.sh — build the custom Godot Web export template the Icons TCG web build ships on.
#
# WHY THIS EXISTS. The stock Godot 4.7.1 web template's godot.wasm is 38.8 MiB. Cloudflare Pages
# (and Workers static assets) refuse any single file over 25 MiB, so the stock template cannot be
# deployed there at all — and 38.8 MiB is a miserable first-load even where it can. This builds the
# same `disable_3d` / `optimize=size` template the desktop standalones already ship on, for the web
# platform, and lands the wasm comfortably inside the limit.
#
# Output is a template ZIP in build/templates/, which is git-ignored and is exactly where the
# "Icons TCG — Web" preset's custom_template/release points (relative to the project, so the path is
# machine-independent). Like the desktop templates, this is a BUILD PREREQUISITE: without it the web
# preset fails to export.
#
#   Usage:  tools/build_web_template.sh [godot-version] [threads:yes|no]
#           (defaults: 4.7.1-stable, threads=yes)
#
# threads=yes needs cross-origin isolation (COOP/COEP) at the host — deploy/cloudflare/_headers
# ships those. Build with threads=no if the game must run inside a third-party iframe that cannot
# set them; then flip variant/thread_support=false on the preset to match.
#
# Requirements: git, python3, and ~4 GB of scratch space. Emscripten is installed here (emsdk) if
# it is not already on PATH — the version is read from Godot's own CI workflow so it always matches
# what that release was built and tested against.
set -euo pipefail

VERSION="${1:-4.7.1-stable}"
THREADS="${2:-yes}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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
EM_VERSION="$(grep -oP 'EM_VERSION:\s*\K[0-9][0-9.]*' "$SRC/.github/workflows/web_builds.yml" | head -1 || true)"
EM_VERSION="${EM_VERSION:-4.0.9}"
echo "==> emscripten $EM_VERSION (from godot CI config)"

if ! command -v emcc >/dev/null 2>&1; then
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

# Same size levers the desktop templates use (tools/build_no3d_templates.sh), plus the web-only ones.
# disable_3d is the point; the module opt-outs are subsystems disable_3d does not remove on its own.
# optimize=size trades a little speed for a smaller download, which is the right trade for a 2D card
# game that has to travel over the network before it can start.
#
# THE SIZE BUDGET IS A HARD HOST LIMIT, not a preference. Cloudflare Pages refuses any single
# asset over 25 MiB (26,214,400 bytes) on every plan, so godot.wasm has to fit under it or the build
# cannot be deployed there at all. Measured on 4.7.1, each lever below and what it bought:
#
#   stock template                                              37.02 MiB   (brotli 9.4)
#   + disable_3d, optimize=size, 3D module opt-outs             29.76 MiB
#   + optimize=size_extra (-Oz) + unused-module opt-outs        22.78 MiB   (brotli 5.78)
#   + disable_physics_2d / navigation_2d / xr   <- SHIPPED      21.15 MiB   (brotli 5.47)
#
# Two further levers were measured and DECLINED, recorded so nobody re-measures them:
#   deprecated=no                    -0.45 MiB raw / -0.08 brotli. Deprecated calls fail at RUN
#                                    time, not parse time, so the cost is a crash in a rarely-hit
#                                    path. Not worth 0.08 MiB over the wire.
#   module_text_server_adv_enabled=no  -1.53 MiB raw / -0.53 brotli, and it costs OpenType shaping,
#                                    GPOS kerning and every future non-Latin locale. Declined while
#                                    there is headroom under the limit.
#
# The module opt-outs are all VERIFIED-UNUSED against this repo, not guesses:
#   websocket / webrtc / camera   no reference anywhere in the project
#   mp3 / tinyexr / dds / ktx / hdr / bmp / tga   no file of that type in the repo
#   basis_universal / astcenc / etcpak   texture (de)compressors for VRAM-compressed imports; the
#                                        408 of those all live under ff27/assets, which this product
#                                        excludes, and the web preset disables VRAM compression
#   interactive_music / visual_shader    no AudioStreamInteractive and no VisualShader resource
#   theora / upnp                        no video file, no VideoStreamPlayer, no UPNP call
#
# disable_physics_2d / disable_navigation_2d / disable_xr are the same kind of claim at engine
# scale, and were checked the same way: the repo contains ZERO references to any 2D physics class
# (Area2D, RigidBody2D, CollisionShape2D, TileMap, ...), zero 2D navigation classes, and zero XR
# classes. A card game is Control nodes and tweens. Together they are the single largest remaining
# lever at -1.63 MiB.
#
# DELIBERATELY KEPT, and why — each of these is a tempting few hundred KB that would break something:
#   enet      MultiplayerSession names ENetMultiplayerPeer, and a bare type annotation is resolved
#             at PARSE time; removing the module takes the whole boot down exactly like a missing
#             3D class does (see docs/systems/build/icons-tcg.md -> "The rule this imposes on the code")
#   regex     card_text_markup.gd and combat_log_controller.gd use RegEx
#   zip       profile_archive.gd uses ZIPReader/ZIPPacker
#   svg       Godot rasterises its own default theme icons from compiled-in SVG at run time
#   webp      every piece of card and concept art is WebP inside its .ctex
#   deprecated=yes  left alone on purpose: `deprecated=no` is worth ~1 MiB but fails at RUN time,
#             not parse time, on any deprecated call that survives in a rarely-hit path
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

echo
echo "==> installed into $OUT"
ls -la "$OUT"
echo "==> wasm size inside the template:"
unzip -l "$OUT/web${SUFFIX}_release_no3d.zip"
