#!/usr/bin/env bash
# Private Linux compositor and clean player profile for the native airport proof.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
godot=${FQ_AUDIT_GODOT:-godot}
proof=$(mktemp -d "${TMPDIR:-/tmp}/fq-kroc.XXXXXX")
echo "$proof"
mkdir -m 700 "$proof"/{runtime,config,data,cache,compositor}
cat >"$proof/boot.gd" <<'GDSCRIPT'
extends SceneTree
func _initialize(): call_deferred("_start")
func _start():
	var script = load("res://tools/capture_kroc_world.gd")
	if not script or not script.can_instantiate():
		quit(2)
		return
	root.add_child(script.new())
GDSCRIPT
env -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u DISPLAY -u XAUTHORITY \
 XDG_RUNTIME_DIR="$proof/runtime" XDG_CURRENT_DESKTOP=KDE \
 dbus-run-session -- bash -s "$proof" "$repo" "$godot" <<'INNER'
set -eu
p=$1
XDG_CONFIG_HOME="$p/compositor" XDG_DATA_HOME="$p/compositor" XDG_CACHE_HOME="$p/compositor" \
 kwin_wayland --virtual --no-lockscreen --socket=wayland-kroc --width=1280 --height=800 >"$p/compositor.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
for ((i=0; i<100; i++)); do
  [[ -S "$XDG_RUNTIME_DIR/wayland-kroc" ]] && break
  kill -0 "$pid"
  sleep 0.1
done
test -S "$XDG_RUNTIME_DIR/wayland-kroc"
WAYLAND_DISPLAY=wayland-kroc XDG_CONFIG_HOME="$p/config" XDG_DATA_HOME="$p/data" XDG_CACHE_HOME="$p/cache" \
 FQ_CONTRACT_USER_ROOT="$p" timeout 360 "$3" --display-driver wayland --rendering-method gl_compatibility \
 --audio-driver Dummy --resolution 1152x720 --path "$2" --script "$p/boot.gd" >"$p/run.log" 2>&1
grep '^PASS KROC_NATIVE' "$p/run.log"
INNER
