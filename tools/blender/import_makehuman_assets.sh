#!/usr/bin/env bash
# import_makehuman_assets.sh — one-command wardrobe import: download CC0 MakeHuman community
# assets, convert them to body_v1-conforming GLBs, and register them so they appear in the
# Character Creator (hair/eyebrow cyclers + Clothing tab).
#
# Pipeline (see docs/systems/character/README.md → "Sourced wardrobe assets"):
#   1. fetch_makehuman_assets.py  — download <pack>_cc0.zip packs -> mh_assets_staging/ + manifest.json
#   2. mhclo_to_glb.py (Blender)  — .mhclo -> plain GLB at body_v1 scale -> _converted/ + convert_report.json
#   3. wardrobe_register.py       — autofit each -> hair_fitted/ + shared/data/{cosmetics,outfits}/  (+ CREDITS)
#
# The raw staging tree (mh_assets_staging/) is gitignored; only the conformed GLBs + .tres under
# shared/ get committed. Re-runnable: cached zips and extracted packs are reused.
#
# Usage (run from the repo root):
#   tools/blender/import_makehuman_assets.sh                 # full default CC0 set
#   tools/blender/import_makehuman_assets.sh --packs hair01,eyebrows01
#   tools/blender/import_makehuman_assets.sh --only toigo_blunt_bob,cortu_t-bar
#   tools/blender/import_makehuman_assets.sh --tex-size 1024 --qa
#   tools/blender/import_makehuman_assets.sh --skip-fetch     # reuse already-staged assets
#
# Env: BLENDER (default /snap/bin/blender).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO"
BLENDER="${BLENDER:-/snap/bin/blender}"
TOOLS="tools/blender"
STAGING="$TOOLS/mh_assets_staging"
MANIFEST="$STAGING/manifest.json"
REPORT="$STAGING/_converted/convert_report.json"

PACKS=""; ONLY=""; TEX_SIZE="512"; QA=""; SKIP_FETCH=""; SKIP_CONVERT=""
while [[ $# -gt 0 ]]; do
	case "$1" in
		--packs) PACKS="$2"; shift 2 ;;
		--only) ONLY="$2"; shift 2 ;;
		--tex-size) TEX_SIZE="$2"; shift 2 ;;
		--qa) QA="--qa"; shift ;;
		--skip-fetch) SKIP_FETCH=1; shift ;;
		--skip-convert) SKIP_CONVERT=1; shift ;;
		*) echo "unknown arg: $1" >&2; exit 2 ;;
	esac
done

echo "== [1/3] fetch CC0 packs =="
if [[ -z "$SKIP_FETCH" ]]; then
	python3 "$TOOLS/fetch_makehuman_assets.py" ${PACKS:+--packs "$PACKS"}
else
	echo "  (skipped; reusing $MANIFEST)"
fi

echo "== [2/3] convert .mhclo -> body_v1-scale GLB =="
if [[ -z "$SKIP_CONVERT" ]]; then
	"$BLENDER" --background --python "$TOOLS/mhclo_to_glb.py" -- \
		--manifest "$MANIFEST" ${ONLY:+--only "$ONLY"} 2>&1 | grep -E "\[mhclo2glb\]" || true
else
	echo "  (skipped; reusing $REPORT)"
fi

echo "== [3/3] autofit + register =="
python3 "$TOOLS/wardrobe_register.py" \
	--report "$REPORT" --manifest "$MANIFEST" \
	--tex-size "$TEX_SIZE" ${ONLY:+--only "$ONLY"} $QA --blender "$BLENDER"

echo "== done. New wardrobe under shared/3d/bodies/hair_fitted/ + shared/data/{cosmetics,outfits}/ =="
echo "   Provenance: shared/data/CREDITS_makehuman.json"
echo "   Re-run Godot import once, then check the Character Creator (STYLE cyclers + Clothing tab)."
