#!/usr/bin/env bash
# Regenerate clearance for default Rochester roads only, using an isolated save profile.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
godot=${FQ_AUDIT_GODOT:-$(command -v godot)}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/fq-pavement-bake.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
cat >"$tmp/bootstrap.gd" <<'GD'
extends SceneTree
func _initialize()->void: call_deferred("_run")
func _run()->void:
	# This script references project autoloads through the production road
	# loader. Resolve it only after those autoloads have been registered.
	var exporter: Script = load("res://tools/export_rochester_pavement_envelope.gd")
	if exporter==null or not exporter.can_instantiate():
		quit(2)
		return
	root.add_child(exporter.new())
GD
export FQ_CONTRACT_USER_ROOT="$tmp" XDG_DATA_HOME="$tmp/data" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache" FQ_PAVEMENT_EXPORT="$tmp/faces"
if ! timeout 220s "$godot" --headless --path "$root" --script "$tmp/bootstrap.gd" >"$tmp/bake.log" 2>&1 || grep -q '^SCRIPT ERROR:' "$tmp/bake.log"; then
  cat "$tmp/bake.log" >&2
  exit 1
fi
grep '^FQ_PAVEMENT_FACES ' "$tmp/bake.log"
c++ -std=c++17 -O3 -Wall -Wextra "$root/tools/bake_rochester_pavement_envelope.cpp" -o "$tmp/compiler"
"$tmp/compiler" "$tmp/faces" "$tmp/faces.grids" "$tmp/cap"
python3 - "$root" "$tmp" <<'PY'
import gzip,pathlib,sys
root,p=map(pathlib.Path,sys.argv[1:])
for tier in range(3):
    data=(p/f'cap{tier}.raw').read_bytes()
    (root/f'ff27/data/rochester/rochester-pavement-seat-{tier}.bin.gz').write_bytes(gzip.compress(data, compresslevel=9, mtime=0))
PY
