#!/usr/bin/env bash
# Replay the Rochester roadside pass on the same checkout, one isolated
# profile per test. Headless physics/geometry gate; inspect native captures
# separately for readability, alignment and material quality.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
godot=${FQ_AUDIT_GODOT:-$(command -v godot || true)}
if [[ ! -x "$godot" ]]; then
  printf '%s\n' 'Point FQ_AUDIT_GODOT at the project’s Godot executable.' >&2
  exit 2
fi
if [[ "${1:-}" == "--impact" ]]; then
  set -- tools/verify_rochester_vehicle_crashes.tscn \
    tools/verify_rochester_traffic_crash.tscn \
    tools/verify_rochester_breakaway_props.tscn \
    tools/verify_rochester_actor_impacts.tscn \
    tools/verify_rochester_impact_integration.tscn
elif (( $# == 0 )); then
  set -- tools/verify_rochester_braking.tscn \
    tools/verify_festquest_rochester_motorcycle.tscn \
    tools/verify_rochester_stop_signs.tscn \
    tools/verify_rochester_curb_ramps.tscn \
    tools/verify_festquest_rochester_streetscape.tscn \
    tools/verify_rochester_bridge_framing.tscn \
    tools/verify_rochester_inventory_drive.tscn
fi
logs=$(mktemp -d "${TMPDIR:-/tmp}/fq-roadside-pass.XXXXXX")
printf 'Rochester roadside gate at %s\nLogs: %s\n' "$(git -C "$root" rev-parse --short HEAD)" "$logs"
fail=0
for scene; do
  # Accept project-local fixture scene paths only.
  if [[ ! "$scene" =~ ^tools/verify_[a-z0-9_]+\.tscn$ || ! -f "$root/$scene" ]]; then
    printf 'Invalid or missing verification scene: %s\n' "$scene" >&2
    fail=$((fail+1))
    continue
  fi
  id=${scene##*/}
  id=${id%.tscn}
  scratch=$(mktemp -d "$logs/$id.XXXXXX")
  if FQ_CONTRACT_USER_ROOT="$scratch" XDG_DATA_HOME="$scratch/data" \
      XDG_CACHE_HOME="$scratch/cache" XDG_CONFIG_HOME="$scratch/config" \
      timeout 150s "$godot" --headless --path "$root" "res://$scene" \
      >"$scratch/run.log" 2>&1 &&
      ! grep -Eq '^SCRIPT ERROR:|^ERROR: Shader compilation failed' "$scratch/run.log"; then
    printf 'PASS %s\n' "$id"
  else
    printf 'FAIL %s (%s/run.log)\n' "$id" "$scratch" >&2
    grep -E '(^FAIL|ERROR:|[[:space:]]FAIL[[:space:]])' "$scratch/run.log" | tail -20 >&2 || true
    fail=$((fail+1))
  fi
done
(( fail == 0 ))
