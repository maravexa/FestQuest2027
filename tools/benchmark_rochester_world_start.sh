#!/usr/bin/env bash
# Matched native startup observations with a private GPU compositor and fresh user/shader profiles.
# Run at rest; this deliberately does not flush the system's page cache or change live user settings.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd -P)
runs=${FQ_BENCH_RUNS:-3}
case "$runs" in 1|2|3|4|5) ;; *) echo "FQ_BENCH_RUNS must be 1 through 5." >&2; exit 2 ;; esac
: "${FQ_AUDIT_GODOT:?Set the pinned Godot binary}"
: "${FQ_AUDIT_VIDEO_FILE:?Set the exact video settings snapshot for this comparison}"
test -f "$FQ_AUDIT_VIDEO_FILE"
if [[ "${FQ_BENCH_ALLOW_DIRTY:-0}" != 1 ]] && [[ -n "$(git -C "$repo" status --porcelain)" ]]; then
  echo "Require a committed checkout for attribution (FQ_BENCH_ALLOW_DIRTY=1 labels exploratory runs)." >&2
  exit 2
fi
umask 077
out=$(mktemp -d "${TMPDIR:-$HOME/.cache}/fq-startup-benchmark.XXXXXX")
echo "Startup benchmark: $out"
cp -- "$FQ_AUDIT_VIDEO_FILE" "$out/video.json"
git -C "$repo" rev-parse HEAD >"$out/commit"
git -C "$repo" status --porcelain >"$out/worktree"
sha256sum "$out/video.json" | cut -d' ' -f1 >"$out/video.sha256"
export FQ_AUDIT_RENDERER=${FQ_AUDIT_RENDERER:-forward_plus}
export FQ_LOADING_TRACE=1 FQ_LOADING_POST_SECONDS=${FQ_LOADING_POST_SECONDS:-6}
printf '%s\n' "$FQ_AUDIT_RENDERER" >"$out/renderer"
uname -sm >"$out/platform"
"$FQ_AUDIT_GODOT" --version >"$out/godot"
for ((i=1; i<=runs; i++)); do
  printf 'Cold run %s/%s\n' "$i" "$runs"
  code=0
  env TMPDIR="$out" FQ_AUDIT_VIDEO_FILE="$out/video.json" \
    bash "$repo/tools/capture_rochester_road_audit.sh" --cold-release >"$out/run-$i.log" 2>&1 || code=$?
  printf '%s\n' "$code" >"$out/run-$i.exit"
done
python3 "$repo/tools/summarize_rochester_world_start.py" "$out"
