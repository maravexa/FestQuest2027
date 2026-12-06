#!/usr/bin/env bash
# Linux, Godot 4.7 and KWin. A PRIVATE virtual compositor, never the interactive session.
# Each run gets a temporary Godot profile, save and captures. GPU sharing with the real
# session is possible. Present intervals are diagnostic, NOT GPU time or live game FPS.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd -P)
case "${1:-}" in
  "") capture=tools/capture_rochester_road_audit.gd; required=result.json ;;
  --pavement-release) export FQ_PAVEMENT_CAPTURE=1; capture=tools/verify_rochester_pavement_lighting.gd; required=jefferson-atlas.png ;;
  --street-release) capture=tools/capture_rochester_street_integration.gd; required=result.json ;;
  --footway-pavement) capture=tools/verify_rochester_footway_pavement.gd; required=state-allens-candidate.png ;;
  --sidewalk-seams) export FQ_SIDEWALK_CAPTURE=1; capture=tools/verify_rochester_sidewalk_seams_live.gd; required=thurston_road.png ;;
  --curb-ramps) capture=tools/verify_rochester_curb_ramps.gd; required=network-crosswalk-fit.png ;;
  --stop-sign) capture=tools/verify_rochester_stop_signs.gd; required=result.json ;;
  --cold-release) export FQ_LOADING_COLD_ONLY=1; capture=tools/verify_festquest_loading_veil.gd; required=run.log ;;
  --fixture-clearance) export FQ_FIXTURE_CAPTURE=1; capture=tools/verify_rochester_fixture_clearance.gd; required=result.json ;;
  --waypoints) export FQ_ROCHESTER_CAPTURE=1; capture=tools/verify_festquest_rochester_waypoints.gd; required=map-fast-travel-prompt.png ;;
  --movement-hud) export FQ_NATIVE_MOVEMENT_HUD=1; capture=tools/verify_rochester_movement_hud.gd; required=cruise.png ;;
  --corridor-drive) export FQ_BROAD_NATIVE=1; capture=tools/verify_rochester_broad_south.gd; required=result.json ;;
  --aqueduct-shell) capture=tools/verify_rochester_aqueduct_shell.gd; required=result.json ;;
  --high-falls) capture=tools/verify_rochester_high_falls.gd; required=result.json ;;
  --terrace-trail) export FQ_ROCHESTER_CAPTURE=1; capture=tools/verify_rochester_terrace_trail.gd; required=result.json ;;
  --park-actors) export FQ_PARK_LOD_PRODUCTION=1 FQ_PARK_LOD_CAPTURE=1; capture=tools/verify_rochester_park_actor_lod.gd; required=park-oak-near.png ;;
  --residential-frontage) export FQ_RESIDENTIAL_CAPTURE=1 FQ_RESIDENTIAL_DIAGNOSTICS=1; capture=tools/verify_rochester_residential_frontage.gd; required=neighborhood_house-exterior.png ;;
  --building-units) export FQ_BUILDING_CAPTURE=1; capture=tools/verify_rochester_enterable_buildings.gd; required=victorian-exterior.png ;;
  --followup-bridges) export FQ_FOLLOWUP_CAPTURE=1; capture=tools/verify_rochester_followup_bridge_physics.gd; required=bridge-3368180.png ;;
  --dewitt) export FQ_DEWITT_CAPTURE=1; capture=tools/verify_rochester_dewitt_physics.gd; required=dewitt-ny104.png ;;
  --aerial) export FQ_ROAD_AUDIT_AERIAL=1; export FQ_ROAD_AUDIT_SKIP_DRIVE=1; capture=tools/capture_rochester_road_audit.gd; required=result.json ;;
  --corridor) export FQ_ROAD_AUDIT_CORRIDOR=1; export FQ_ROAD_AUDIT_SKIP_DRIVE=1; capture=tools/capture_rochester_road_audit.gd; required=result.json ;;
  --noise-walls) export FQ_ROCHESTER_CAPTURE=1; capture=tools/verify_rochester_noise_walls.gd; required=i490-sound-walls-at-road.png ;;
  --radio-cameras) export FQ_ROCHESTER_CAPTURE=1; capture=tools/verify_rochester_tower_cameras.gd; required=radio-camera-regional.png ;;
  --star-atlas) capture=tools/verify_rochester_star_atlas.gd; required=03-full-moon.png ;;
  --celestials) capture=tools/verify_rochester_celestials.gd; required=07-moon-detail-1080p.png ;;
  --window-city) capture=tools/capture_rochester_city_windows.gd; required=result.json ;;
  *) echo "Usage: $0 [--footway-pavement|--sidewalk-seams|--curb-ramps|--fixture-clearance|--pavement-release|--cold-release|--waypoints|--street-release|--stop-sign|--movement-hud|--aerial|--corridor|--noise-walls|--radio-cameras|--corridor-drive|--aqueduct-shell|--high-falls|--terrace-trail|--park-actors|--building-units|--residential-frontage|--followup-bridges|--dewitt|--celestials|--star-atlas|--window-city]" >&2; exit 2 ;;
esac
export FQ_AUDIT_RENDERER="${FQ_AUDIT_RENDERER:-gl_compatibility}"
case "$FQ_AUDIT_RENDERER" in gl_compatibility|forward_plus) ;; *) exit 2 ;; esac
godot=${FQ_AUDIT_GODOT:-$(command -v godot || true)}
test -x "$godot" || { echo "Set FQ_AUDIT_GODOT to the pinned Godot executable." >&2; exit 2; }
for tool in dbus-run-session kwin_wayland timeout; do command -v "$tool" > /dev/null || exit 2; done
# These retained captures contain traces, screenshots and shader caches. Keep
# the default on disk rather than consuming the desktop's shared /tmp quota.
scratch_root=${TMPDIR:-${XDG_CACHE_HOME:-$HOME/.cache}/festquest/qa}
if [[ -z "${TMPDIR:-}" ]]; then
  (umask 077; mkdir -p -- "$scratch_root")
fi
p=$(mktemp -d "$scratch_root/fq-road-audit.XXXXXX")
mkdir -m 700 "$p"/{runtime,config,cache,data,compositor}
echo "Audit screenshots and counters: $p"
# Optional video preferences only; the private capture never reads player saves.
if [[ -n "${FQ_AUDIT_VIDEO_FILE:-}" ]]; then
  test -f "$FQ_AUDIT_VIDEO_FILE"
  mkdir -p "$p/data/godot/app_userdata/FestQuest 2027/settings"
  cp -- "$FQ_AUDIT_VIDEO_FILE" "$p/data/godot/app_userdata/FestQuest 2027/settings/video.json"
fi
cp "$repo/$capture" "$p/capture.gd"
cat > "$p/bootstrap.gd" <<'GD'
extends SceneTree
func _initialize() -> void:
	call_deferred("_start")
func _start() -> void:
	var script: Script = load(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/capture.gd")
	if not script or not script.can_instantiate():
		quit(2)
		return
	root.add_child(script.new())
GD
env -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u DISPLAY -u XAUTHORITY \
  XDG_RUNTIME_DIR="$p/runtime" XDG_CURRENT_DESKTOP=KDE \
  dbus-run-session -- bash -s "$p" "$repo" "$godot" >"$p/session.log" 2>&1 <<'INNER'
set -eu
p=$1; repo=$2; godot=$3
virtual_w=1980
virtual_h=1160
if [[ "${FQ_WINDOW_AUDIT_1440P:-}" == 1 ]]; then
  virtual_w=2680
  virtual_h=1560
fi
XDG_CONFIG_HOME="$p/compositor" XDG_DATA_HOME="$p/compositor" XDG_CACHE_HOME="$p/compositor" \
  kwin_wayland --virtual --no-lockscreen --socket=wayland-fq-audit --width="$virtual_w" --height="$virtual_h" >"$p/compositor.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
for ((i=0; i<70; i++)); do
  [[ -S "$XDG_RUNTIME_DIR/wayland-fq-audit" ]] && break
  kill -0 "$pid"; sleep 0.15
done
test -S "$XDG_RUNTIME_DIR/wayland-fq-audit"
WAYLAND_DISPLAY=wayland-fq-audit XDG_DATA_HOME="$p/data" XDG_CONFIG_HOME="$p/config" XDG_CACHE_HOME="$p/cache" \
 FQ_CONTRACT_USER_ROOT="$p" timeout --kill-after=8s "${FQ_AUDIT_TIMEOUT_SECONDS:-480}s" "$godot" --display-driver wayland --rendering-method "$FQ_AUDIT_RENDERER" \
 --audio-driver Dummy --path "$repo" --script "$p/bootstrap.gd" >"$p/run.log" 2>&1
INNER
test -s "$p/$required"
if [[ "$required" == result.json ]]; then
  cat "$p/result.json"
else
  grep -E '^FQ_(FOOTWAY_PAVEMENT|SIDEWALK_LIVE|PARK_LOD|CELESTIAL|ROC|RESIDENTIAL|LOADING|PAVEMENT|FOLLOWUP|DEWITT)' "$p/run.log"
fi
