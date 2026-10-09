#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
snapshot="${1:?usage: bootstrap_contract_project.sh SNAPSHOT EVIDENCE [--native-linux]}"
evidence="${2:?usage: bootstrap_contract_project.sh SNAPSHOT EVIDENCE [--native-linux]}"
native_option="${3:-}"
if [[ -n "$native_option" && "$native_option" != "--native-linux" ]]; then
  echo "unsupported option: $native_option" >&2
  exit 2
fi

mkdir -p "$evidence/data" "$evidence/config" "$evidence/cache"
prepare=(python3 "$repo_root/tools/ci/prepare_contract_project.py" --source "$repo_root" --output "$snapshot")
if [[ -n "$native_option" ]]; then
  prepare+=("$native_option")
fi
"${prepare[@]}" 2>&1 | tee "$evidence/preparation.log"
cp "$snapshot/build/ci-preparation.json" "$evidence/preparation.json"
XDG_DATA_HOME="$evidence/data" XDG_CONFIG_HOME="$evidence/config" XDG_CACHE_HOME="$evidence/cache" \
  timeout 300 godot --headless --editor --path "$snapshot" --quit 2>&1 | tee "$evidence/import.log"
if grep -E 'SCRIPT ERROR:|(^|[[:space:]])ERROR:|^[[:space:]]*FAIL([[:space:]]|$)|^RESULT: FAIL' "$evidence/import.log"; then
  echo "Godot import emitted a failing log line" >&2
  exit 1
fi
