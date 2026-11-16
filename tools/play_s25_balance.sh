#!/usr/bin/env bash
set -euo pipefail
repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
godot_bin="${GODOT_BIN:-$HOME/.local/opt/godot-4.7.2/godot}"
if [[ ! -x "$godot_bin" ]]; then godot_bin="$(command -v godot)"; fi
if [[ "$("$godot_bin" --version)" != 4.7.2.* ]]; then
    echo 'This playtest requires Godot 4.7.2.' >&2
    exit 1
fi
export TCG_BALANCE_TEST_ROOT="${TCG_BALANCE_TEST_ROOT:-${XDG_STATE_HOME:-$HOME/.local/state}/festquest-s25-balance}"
export XDG_DATA_HOME="$TCG_BALANCE_TEST_ROOT/data"
export XDG_CONFIG_HOME="$TCG_BALANCE_TEST_ROOT/config"
export XDG_CACHE_HOME="$TCG_BALANCE_TEST_ROOT/cache"
mkdir -p -- "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
"$godot_bin" --headless --path "$repo_dir" tools/prepare_s25_balance_profile.tscn -- --no-mods --tcg-only --seasons=s25
if [[ "${1:-}" == --prepare-only ]]; then exit 0; fi
exec "$godot_bin" --path "$repo_dir" -- --tcg-only --seasons=s25 --no-mods
