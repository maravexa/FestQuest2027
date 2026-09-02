#!/usr/bin/env bash
#
# build_web.sh — export the Icons TCG web build and assemble a Cloudflare Pages deployment.
#
# WHAT IT PRODUCES
#
#   build/iconstcg_web/         the raw Godot web export (index.html/.js/.wasm/.pck/...)
#   build/iconstcg_web_dist/    what actually gets deployed:
#       _headers                cross-origin isolation + cache policy      (from deploy/web/)
#       _redirects              /  ->  /v/<version>/index.html             (generated)
#       v/<version>/            the export, under a path that never changes content
#
# WHY THE VERSIONED SUBDIRECTORY. The wasm and pck are ~20 MiB each and keep the same filenames
# every build, so caching them hard at the browser would pin a returning player to whatever build
# they first loaded. Putting them under /v/<version>/ makes every build a NEW url, which is what
# makes `Cache-Control: immutable` safe — and the single uncached hop is the redirect at /.
# (Cloudflare purges its own edge cache on each Pages deploy; it does not purge browsers.)
#
# THE HARD LIMIT. Cloudflare Pages refuses any single asset over 25 MiB, on every plan, and allows
# 20,000 files per deployment on the free plan. Both are checked below and both FAIL the build
# rather than failing the upload — see docs/systems/build/web.md for what to prune when one trips.
#
#   Usage:  tools/build_web.sh [--deploy] [--project-name NAME]
#
#           --deploy         publish with wrangler after a successful build
#           --project-name   Cloudflare Pages project (default: icons-tcg)
#
# Prerequisites: the custom web export template (tools/build_web_template.sh) and, for --deploy,
# wrangler on PATH or npx available, already authenticated (`npx wrangler login`).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

DEPLOY=0
PROJECT_NAME="icons-tcg"
while [[ $# -gt 0 ]]; do
	case "$1" in
		--deploy) DEPLOY=1; shift ;;
		--project-name) PROJECT_NAME="$2"; shift 2 ;;
		*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
done

# One source of truth for the version, the same constant the game shows on its title screen.
VERSION="$(sed -n 's/^const BUILD_VERSION: String = "\(.*\)"$/\1/p' autoloads/constants/constants.gd)"
[[ -n "$VERSION" ]] || { echo "could not read BUILD_VERSION from autoloads/constants/constants.gd" >&2; exit 1; }

TEMPLATE="build/templates/web_release_no3d.zip"
[[ -f "$TEMPLATE" ]] || {
	echo "missing $TEMPLATE — run tools/build_web_template.sh first" >&2; exit 1; }

# Godot imports anything it finds under res://, and the web export writes PNGs into build/ — which
# would then be imported and shipped inside EVERY product's pack (measured: 451 KiB of duplicate
# launcher icons in the desktop and Android builds). A .gdignore stops the editor scanning build/
# at all. It cannot be committed, because build/ is git-ignored, so every build script recreates it.
mkdir -p build && : > build/.gdignore

EXPORT_DIR="build/iconstcg_web"
DIST_DIR="build/iconstcg_web_dist"

echo "==> exporting Icons TCG — Web  ($VERSION)"
rm -rf "$EXPORT_DIR" "$DIST_DIR"
mkdir -p "$EXPORT_DIR"
godot --headless --export-release "Icons TCG — Web" "$EXPORT_DIR/index.html"

echo "==> assembling $DIST_DIR"
mkdir -p "$DIST_DIR/v/$VERSION"
cp -a "$EXPORT_DIR/." "$DIST_DIR/v/$VERSION/"
cp -f deploy/web/_headers "$DIST_DIR/_headers"
sed "s/@VERSION@/$VERSION/g" deploy/web/_redirects.template > "$DIST_DIR/_redirects"

echo
echo "==> payload"
find "$DIST_DIR" -type f -printf '%10s  %P\n' | sort -rn | head -20

# --- Cloudflare Pages limits, enforced here so a bad build fails locally, not on upload. ---
LIMIT=$((25 * 1024 * 1024))
FAIL=0
while IFS= read -r -d '' f; do
	size=$(stat -c%s "$f")
	if (( size >= LIMIT )); then
		printf 'FAIL  %s is %.1f MiB — over the 25 MiB Cloudflare Pages per-file limit\n' \
			"${f#"$DIST_DIR"/}" "$(echo "$size/1048576" | bc -l)"
		FAIL=1
	fi
done < <(find "$DIST_DIR" -type f -print0)

COUNT=$(find "$DIST_DIR" -type f | wc -l)
if (( COUNT > 20000 )); then
	echo "FAIL  $COUNT files — over the 20,000 file Cloudflare Pages free-plan limit"
	FAIL=1
fi

TOTAL=$(du -sb "$DIST_DIR" | cut -f1)
printf '\n==> %d files, %.1f MiB total, largest %.1f MiB\n' \
	"$COUNT" "$(echo "$TOTAL/1048576" | bc -l)" \
	"$(echo "$(find "$DIST_DIR" -type f -printf '%s\n' | sort -rn | head -1)/1048576" | bc -l)"
(( FAIL == 0 )) || { echo "==> NOT deployable as-is."; exit 1; }
echo "==> within Cloudflare Pages limits"

if (( DEPLOY == 1 )); then
	echo
	echo "==> deploying to Cloudflare Pages project '$PROJECT_NAME'"
	if command -v wrangler >/dev/null 2>&1; then
		wrangler pages deploy "$DIST_DIR" --project-name "$PROJECT_NAME"
	else
		npx --yes wrangler pages deploy "$DIST_DIR" --project-name "$PROJECT_NAME"
	fi
else
	echo
	echo "Deploy with:  tools/build_web.sh --deploy --project-name $PROJECT_NAME"
	echo "Or by hand:   npx wrangler pages deploy $DIST_DIR --project-name $PROJECT_NAME"
fi
