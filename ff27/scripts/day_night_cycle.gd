## Day/night cycle controller for the FF27 overworld.
## Manages the single DirectionalLight3D and WorldEnvironment over time.
## Rotates a sun/moon light, interpolates environment properties across four phases,
## and blends zone-specific fog tinting on territory changes.
class_name DayNightCycle
extends Node

@export var cycle_duration: float = 600.0  ## Seconds for one full day (10 minutes).
@export var start_time: float = 0.3  ## 0.0–1.0, start at morning (0.3 = mid-morning).
@export var paused: bool = false
## Time speed multiplier applied on top of cycle_duration: 2.0 makes the day pass twice as
## fast, 0.5 at half speed. Drive it through set_time_scale (which clamps).
@export var time_scale: float = 1.0

var time_of_day: float = 0.3  ## 0.0 = midnight, 0.25 = dawn, 0.5 = noon, 0.75 = dusk.

signal time_changed(time_of_day: float)
signal phase_changed(phase_name: String)

## Clamps for the time-speed multiplier (set_time_scale).
const TIME_SCALE_MIN: float = 0.0625
const TIME_SCALE_MAX: float = 32.0
## In-game hours per full cycle, the unit skip_hours() works in.
const HOURS_PER_CYCLE: float = 24.0
## Skip-to targets (skip_to_phase): the sunrise, the mid-day sun, the sunset, and the
## middle-of-the-night moon at its peak.
const SKIP_TARGETS: Dictionary = {
	&"morning": 0.25,
	&"noon": 0.5,
	&"evening": 0.75,
	&"midnight": 0.0,
}

## Node references — assigned in _ready from the scene tree.
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment

## Current phase name for signal dedup.
var _current_phase: String = ""

## Interior mode: true while the active map is a dungeon. The overworld sun/sky/fog/clouds/weather are
## swapped for a dark static environment (torches do the lighting); the animated cycle is suspended.
var _interior: bool = false
## Dark interior look (dim ambient + torch pools — see ModularDungeonBuilder lights).
const INTERIOR_BG: Color = Color(0.015, 0.015, 0.022)
const INTERIOR_AMBIENT: Color = Color(0.35, 0.38, 0.5)
const INTERIOR_AMBIENT_ENERGY: float = 0.12
## Short dark fog so the far grid edges melt into black instead of revealing the dungeon's bounds.
const INTERIOR_FOG_DENSITY: float = 0.012

## Zone fog tinting.
var _zone_fog_tint: Color = Color(1, 1, 1)
var _target_zone_fog_tint: Color = Color(1, 1, 1)
var _fog_tint_speed: float = 0.5  ## Lerp speed for zone fog transitions (~2-3 sec).

## Zone fog density scaling — eased toward the target on territory change so the
## fog reach shifts smoothly rather than snapping.
var _zone_fog_density_scale: float = 1.0
var _target_zone_fog_density_scale: float = 1.0

## How strongly the depth fog tints the SKY (Environment.fog_sky_affect). At the default 1.0 the fog
## fully repaints the sky at the horizon — which, on a map with a strong uniform fog tint (the island's
## blue tropical haze), flattens the whole horizon to that tint and BURIES the phase's warm sunrise /
## sunset sky gradient. On such maps we drop it so the skybox's dawn/dusk colours read through the haze
## while the distant sea (geometry, unaffected by this) still fogs. 1.0 on every per-territory map.
const SKY_FOG_AFFECT_OVERRIDE: float = 0.35
var _sky_fog_affect: float = 1.0

## DEBUG — remove before release
var _fog_enabled: bool = true
var _debug_skip_order: Array[StringName] = [&"morning", &"noon", &"evening", &"midnight"]
var _debug_preset_idx: int = 0

## Phase keyframe structure.
## time_start/time_end define the phase window. Properties are interpolated between phases.
# The `exposure` key drives tonemap_exposure and is the primary "brightness curve" lever: it peaks
# at noon (1.0) and dips at night (0.55), with dawn/dusk in between, so the world is brightest at
# midday, dimmer in the morning/evening, and darkest — but not dungeon-black — at night. Night is
# also given darker sky/ambient/fog values so it reads as "harder to see" without going fully dark.
const PHASES = preload("res://shared/3d/day_night_lighting_profile.gd").DEFAULT_PHASES
var _lighting = preload("res://shared/3d/day_night_lighting.gd").new()
var _celestials := preload("res://ff27/scripts/rochester/rochester_celestials.gd").new()

## Depth-fog density multiplier applied when the "Volumetric Fog" video toggle is on, thickening the
## haze so the distant ocean melts into the horizon band the sky shader draws (sea + sky blur).
const FOG_HAZE_DENSITY_MULT: float = 2.2
## Cloud coverage fed to the sky shader when "Volumetric Clouds" is on (tropical ocean cover).
const VOLUMETRIC_CLOUD_AMOUNT: float = 0.5

# Per-territory fog tints and density multipliers live in ZoneProfiles (the editable
# zone-profile store behind the Dev Menu's Zone tab); the defaults there reproduce the
# constants that used to sit here. Density and reach are inversely related: a higher
# multiplier brings the fog *closer* (denser); a lower one pushes it *farther* away.
# Keep multipliers at or above 0.5 — thinner and the vegetation cull boundary
# (WorldBuilder.VEG_VISIBILITY_RANGE) sits in clear air, so distant plants would
# visibly pop instead of fading behind haze.


func _ready() -> void:
	add_to_group("day_night")
	time_of_day = start_time

	# Resolve the light + environment this cycle drives (per-map override, else shell default).
	_resolve_environment()

	# Connect to ZoneManager territory_changed signal. Resolved by group so it is not tied
	# to a fixed scene-tree location.
	var zone_mgr: Node = get_tree().get_first_node_in_group("zone_manager")
	if zone_mgr and zone_mgr.has_signal("territory_changed"):
		zone_mgr.territory_changed.connect(_on_territory_changed)

	# Re-resolve the (optionally per-map) environment when the router swaps maps.
	if MapContext.instance:
		MapContext.instance.map_changed.connect(_on_map_changed)

	# React to the Video panel's shadow settings (sun shadow quality + object shadow casting).
	VideoSettings.changed.connect(_on_video_setting_changed)

	# Initial update.
	_update_sun()
	_update_environment()
	_emit_phase_if_changed()
	# If the very first map is a dungeon, drop straight into interior mode.
	_update_interior()

	# A uniform-fog map (the island's tropical sea haze) applies from the first frame rather than
	# waiting for the initial territory change; per-territory maps are unaffected (no-op override).
	if not _map_fog_override().is_empty():
		refresh_zone_fog(-1)


## Resolves the directional light and world environment this cycle drives. A map may supply
## its own — a child WorldEnvironment / DirectionalLight3D under the active OverworldMap — for
## a per-map sky/lighting override; otherwise the shell's scene-level environment is used.
## (A map that ships its own WorldEnvironment should leave the shell without one, since a
## viewport renders a single environment.)
func _resolve_environment() -> void:
	# Default: the fog tints the sky fully (a per-territory map's near-neutral fog reads as atmosphere).
	# A uniform-fog map lowers this in refresh_zone_fog so its strong tint doesn't bury the sunrise/sunset.
	_sky_fog_affect = 1.0
	var map: Node = MapContext.instance.active_map if MapContext.instance else null
	var map_sun: Node = _find_child_of_type(map, "DirectionalLight3D") if map else null
	var map_env: Node = _find_child_of_type(map, "WorldEnvironment") if map else null

	sun_light = (map_sun if map_sun else _find_child_of_type(get_tree().current_scene, "DirectionalLight3D")) as DirectionalLight3D
	world_env = (map_env if map_env else _find_child_of_type(get_tree().current_scene, "WorldEnvironment")) as WorldEnvironment
	_celestials.bind(bool(map.get_meta(&"realistic_celestials", false)) if map else false, sun_light, world_env)
	if _celestials.active:
		time_of_day = _celestials.progression_fraction()

	# Sun shadows are off by default (performance budget) but can be enabled for experimentation
	# from the Video panel's Shadow Quality setting; see _apply_shadow_settings.
	_apply_shadow_settings()

	_apply_static_environment()


## Applies the Video panel's shadow settings: the sun DirectionalLight3D's shadow quality (Off /
## Low / High) and a tree-wide refresh of object shadow casting. Called on environment resolve
## (startup / map swap) and whenever the relevant settings change. Default is Off — the docs'
## performance budget keeps sun shadows disabled until the player opts in.
func _apply_shadow_settings() -> void:
	if sun_light:
		var q: int = VideoSettings.shadow_quality()
		sun_light.shadow_enabled = q > 0
		if q > 0:
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == 1 \
					else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun_light.directional_shadow_max_distance = 80.0 if q == 1 else 200.0
			sun_light.shadow_blur = 1.5 if q == 1 else 1.0
			sun_light.shadow_bias = 0.06
		_celestials.update_shadow_gate(q)
	# Object shadow casting is a separate experiment toggle (the "simple shadows on objects"
	# pass): walk the streamed/scattered content and switch its meshes' cast_shadow to match.
	VideoSettings.apply_object_shadows_to_tree(get_tree())


func _on_video_setting_changed(key: StringName) -> void:
	if key == &"shadow_quality" or key == &"object_shadows" or key == &"":
		_apply_shadow_settings()
	# The volumetric fog / cloud toggles change fog density + sky uniforms, and the Glow toggle gates
	# the bloom pass — re-apply the environment so they take effect immediately (skipped underground,
	# where the sky/fog are the interior look).
	if key in [&"volumetric_fog", &"volumetric_clouds", &"clouds", &"glow", &"rochester_rendering", &""]:
		if not _interior:
			_update_sun()
			_update_environment()


## A map swap may bring a different environment; re-resolve and re-apply the current time.
func _on_map_changed() -> void:
	_resolve_environment()
	# Dungeons are dark interiors: suspend the animated cycle and apply the static interior look.
	# Leaving one restores the outdoor sky/ambient before the normal updates below repaint them.
	_update_interior()
	if _interior:
		return
	_update_sun()
	_update_environment()
	# Apply a uniform-fog map's override immediately on entry rather than waiting for the first
	# territory change; per-territory maps are untouched (they keep easing on territory changes).
	if not _map_fog_override().is_empty():
		refresh_zone_fog(-1)


## Detects whether the active map is a dungeon and toggles interior mode: a dark static environment
## with the sun off and the cloud/weather layers hidden. Leaving a dungeon restores the outdoor sky +
## ambient source so the next _update_environment repaints daylight, and un-hides the atmosphere.
func _update_interior() -> void:
	var map: Node = MapContext.instance.active_map if MapContext.instance else null
	var id: StringName = map.map_id if map and "map_id" in map else &""
	var now_interior: bool = id != &"" and ProceduralMapRegistry.is_dungeon_id(id)
	if now_interior:
		_interior = true
		_apply_interior_environment()
		_set_atmosphere_visible(false)
	elif _interior:
		# Leaving a dungeon: restore the sky background + sky-derived ambient (the per-frame
		# _update_environment only repaints colours, not these source modes) and the atmosphere.
		_interior = false
		if world_env and world_env.environment:
			world_env.environment.background_mode = Environment.BG_SKY
			world_env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_set_atmosphere_visible(true)


## Writes the dark, flat interior environment (no sky, dim cool ambient, short dark fog) and kills the
## sun. The torch OmniLights placed by ModularDungeonBuilder are then the only meaningful light.
func _apply_interior_environment() -> void:
	if not world_env or not world_env.environment:
		return
	var env: Environment = world_env.environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = INTERIOR_BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = INTERIOR_AMBIENT
	env.ambient_light_energy = INTERIOR_AMBIENT_ENERGY
	env.fog_enabled = true
	env.fog_light_color = INTERIOR_BG
	env.fog_density = INTERIOR_FOG_DENSITY
	# Neutral exposure underground so the torch-lit interior doesn't inherit the night dip.
	env.tonemap_exposure = 1.0
	if sun_light:
		sun_light.light_energy = 0.0


## Hides (or restores) the shell's cloud + weather layers while underground. On restore, each layer's
## own enable logic re-evaluates the Video settings / current map rather than forcing it visible.
func _set_atmosphere_visible(vis: bool) -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var clouds: Node = scene.find_child("SkyClouds", true, false)
	if clouds is Node3D:
		if not vis:
			(clouds as Node3D).visible = false
		elif clouds.has_method("_apply_clouds_enabled"):
			clouds.call("_apply_clouds_enabled")   # re-applies the Video "Clouds" setting
		else:
			(clouds as Node3D).visible = true
	var weather: Node = scene.find_child("WeatherSystem", true, false)
	if weather is Node3D:
		(weather as Node3D).visible = vis


func _physics_process(delta: float) -> void:
	_celestials.poll_star_atlas()
	if paused or _interior:
		return   # interior (dungeon) mode freezes the cycle; torches do the lighting.

	var days := delta * time_scale / cycle_duration
	_celestials.advance(days * 86400.0)
	time_of_day = _celestials.progression_fraction() if _celestials.active else fposmod(time_of_day + days, 1.0)

	_update_sun()
	_update_environment()
	_emit_phase_if_changed()

	# Smooth zone fog tint + density transitions.
	_zone_fog_tint = _zone_fog_tint.lerp(_target_zone_fog_tint, _fog_tint_speed * delta)
	_zone_fog_density_scale = lerpf(
		_zone_fog_density_scale, _target_zone_fog_density_scale, _fog_tint_speed * delta
	)

	time_changed.emit(time_of_day)


# ── Time controls ────────────────────────────────────────────────────────────────
#
# The public API for manipulating game time, used by gameplay and exercised from the
# DEBUG keys below: a speed multiplier, an hour skip, skip-to-phase presets, and pause.

## Sets the time speed multiplier (clamped): 1.0 = normal, 2.0 = double speed, 0.5 = half.
func set_time_scale(scale_value: float) -> void:
	time_scale = clampf(scale_value, TIME_SCALE_MIN, TIME_SCALE_MAX)


## Pauses / resumes the passage of time. The sun holds still, and so does anything that
## integrates this cycle's time_changed signal (vegetation growth).
func set_time_paused(value: bool) -> void:
	paused = value


func toggle_time_paused() -> void:
	paused = not paused


## Skips `hours` in-game hours forward (one full day/night cycle = HOURS_PER_CYCLE).
## Non-positive values are ignored — time only moves forward. Note: time_changed only
## carries a clock position, so listeners integrating elapsed time see a skip modulo one
## day (a +24h skip lands on the same clock time and reads as zero elapsed).
func skip_hours(hours: float) -> void:
	if hours <= 0.0:
		return
	if _celestials.active:
		_celestials.advance(hours * 3600.0)
		_refresh_clock()
	else:
		_jump_to(time_of_day + hours / HOURS_PER_CYCLE)


## Jumps forward to a named time of day: &"morning" (the sunrise), &"noon" (mid-day),
## &"evening" (the sunset) or &"midnight" (the moon's peak). Always lands on the NEXT
## occurrence, so skipping to "morning" at noon rolls through the coming night.
func skip_to_phase(phase: StringName) -> void:
	if not SKIP_TARGETS.has(phase):
		push_warning("DayNightCycle: unknown skip target '%s'" % String(phase))
		return
	if _celestials.active:
		if _celestials.set_local_fraction(SKIP_TARGETS[phase], true):
			_refresh_clock()
	else:
		_jump_to(SKIP_TARGETS[phase])


## Forces the depth fog on or off (the `clearsky` cheat). Mirrors the KEY_G debug toggle: _update_environment
## only ever turns fog ON, so turning it OFF must set env.fog_enabled directly; turning it back on re-applies
## the phase-driven density/colour.
func set_fog_enabled(on: bool) -> void:
	_fog_enabled = on
	if world_env and world_env.environment:
		world_env.environment.fog_enabled = on
	if on:
		_update_environment()


## Lands the clock on `target` (wrapped into [0, 1)) and refreshes everything driven by it.
## time_changed is emitted with the new time, so listeners that integrate elapsed time
## (vegetation growth) see the skipped span as having passed rather than missing it.
func _jump_to(target: float) -> void:
	if _celestials.active:
		if not _celestials.set_local_fraction(target):
			return
	else:
		time_of_day = fposmod(target, 1.0)
	_refresh_clock()


## Developer/test entry and persisted property; UTC is the gameplay timeline.
func rochester_utc_seconds() -> float:
	return _celestials.utc_seconds if _celestials.has_calendar else NAN


func set_rochester_utc(utc: float) -> bool:
	if not _celestials.set_utc(utc):
		return false
	_refresh_clock()
	return true


func set_rochester_local_datetime(value: String) -> bool:
	if not _celestials.active or not _celestials.set_local_datetime(value):
		return false
	_refresh_clock()
	return true


func rochester_local_datetime() -> Dictionary:
	return _celestials.local_datetime() if _celestials.has_calendar else {}


## Geometric solar elevation in degrees for Rochester fixtures; legacy maps report NAN.
func rochester_solar_elevation() -> float:
	if not _celestials.active or _celestials.sample.is_empty():
		return NAN
	return rad_to_deg(asin(_celestials.sun_direction.y))


func day_night_save_state() -> Dictionary:
	var state := {"time_of_day": time_of_day, "paused": paused}
	if _celestials.has_calendar:
		state["rochester_utc"] = _celestials.utc_seconds
	return state


func restore_day_night_save_state(data: Dictionary, new_game: bool = false) -> void:
	time_of_day = fposmod(float(data.get("time_of_day",time_of_day)),1.0)
	paused = bool(data.get("paused",paused))
	if new_game:
		_celestials.reset_calendar()
	else:
		var saved_utc: Variant = data.get("rochester_utc")
		if not (saved_utc is float or saved_utc is int) or not _celestials.set_utc(float(saved_utc)):
			_celestials.restore_legacy_fraction(time_of_day)
	_refresh_clock()


func _refresh_clock() -> void:
	if _celestials.active:
		time_of_day = _celestials.progression_fraction()
	if _interior:
		return
	_update_sun()
	_update_environment()
	_emit_phase_if_changed()
	time_changed.emit(time_of_day)


# DEBUG — remove before release
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_T:  # Skip to the next preset: morning, noon, evening, midnight
				var phase: StringName = _debug_skip_order[_debug_preset_idx]
				_debug_preset_idx = (_debug_preset_idx + 1) % _debug_skip_order.size()
				skip_to_phase(phase)
				push_warning("DayNightCycle DEBUG: skipped to %s (%.2f)" % [String(phase), time_of_day])
			KEY_Y:  # Toggle time pause
				toggle_time_paused()
				push_warning("DayNightCycle DEBUG: paused = %s" % str(paused))
			KEY_MINUS:  # Halve time speed
				set_time_scale(time_scale * 0.5)
				push_warning("DayNightCycle DEBUG: time_scale = %sx" % str(time_scale))
			KEY_EQUAL:  # Double time speed
				set_time_scale(time_scale * 2.0)
				push_warning("DayNightCycle DEBUG: time_scale = %sx" % str(time_scale))
			KEY_H:  # Skip 1 in-game hour forward (Shift: 6 hours)
				var hours: float = 6.0 if event.shift_pressed else 1.0
				skip_hours(hours)
				push_warning("DayNightCycle DEBUG: skipped %.0fh to %.2f (%s)" % [hours, time_of_day, _get_phase_name()])
			KEY_G:  # Toggle fog
				_fog_enabled = not _fog_enabled
				if world_env and world_env.environment:
					world_env.environment.fog_enabled = _fog_enabled
				push_warning("DayNightCycle DEBUG: fog = %s" % str(_fog_enabled))


func _update_sun() -> void:
	_lighting.sun_light = sun_light
	if _celestials.active:
		_celestials.update_sample()
		var props: Dictionary = _lighting.profile.sample(_celestials.profile_time())
		_celestials.apply_sun(props, VideoSettings.shadow_quality(), _volumetric_clouds_active(), _volumetric_fog_active())
	else:
		_lighting.update_sun(time_of_day)

func _exit_tree() -> void:
	_celestials.bind(false, null, null)


func _apply_static_environment() -> void:
	_lighting.world_env = world_env
	_lighting.apply_static_environment()

func _update_environment() -> void:
	_lighting.sun_light = sun_light
	_lighting.world_env = world_env
	_lighting.update_environment(_celestials.profile_time() if _celestials.active else time_of_day, {
		"fog": _fog_enabled, "fog_tint": _zone_fog_tint,
		"fog_density_scale": _zone_fog_density_scale, "sky_fog_affect": _sky_fog_affect,
		"haze": _volumetric_fog_active(), "clouds": _volumetric_clouds_active(),
		"glow": VideoSettings.glow_enabled(),
	})
	_celestials.apply_sky(VideoSettings.rochester_rendering())


## Whether the "Volumetric Clouds" look is active: the master Clouds toggle on AND the volumetric
## variant selected. When active the sky shader draws the layered cover and SkyClouds stands down.
func _volumetric_clouds_active() -> bool:
	return VideoSettings.is_clouds_enabled() and VideoSettings.is_volumetric_clouds_enabled()


## Whether the "Volumetric Fog" horizon haze is active.
func _volumetric_fog_active() -> bool:
	return VideoSettings.is_volumetric_fog_enabled()


## Returns interpolated properties between the two nearest phase keyframes.
func _get_interpolated_properties() -> Dictionary:
	return _lighting.profile.sample(time_of_day)


## Circular distance on [0, 1) range, accounting for wrap-around.
func _circular_distance(a: float, b: float) -> float:
	var d: float = absf(a - b)
	return minf(d, 1.0 - d)


func _get_phase_name() -> String:
	if _celestials.active:
		return _celestials.phase_name()
	var best_name: String = "night"
	var best_dist: float = 1.0
	for phase: Dictionary in PHASES:
		var dist: float = _circular_distance(time_of_day, phase["time_center"])
		if dist < best_dist:
			best_dist = dist
			best_name = phase["name"]
	return best_name


func _emit_phase_if_changed() -> void:
	var new_phase: String = _get_phase_name()
	if new_phase != _current_phase:
		_current_phase = new_phase
		phase_changed.emit(_current_phase)


func _on_territory_changed(_old_territory: ZoneData.Territory, new_territory: ZoneData.Territory) -> void:
	refresh_zone_fog(new_territory)


## Re-reads `territory`'s fog tint + density scale from the (possibly just-edited) zone
## profiles and eases toward them. Called on territory changes and by the Zone tab so a
## fog edit applies live while the player stands in the edited territory.
##
## A map may force ONE uniform fog across every biome by implementing fog_override() (the
## island map's tropical sunny-blue sea haze); when present it overrides the per-territory
## zone profiles, so the fog reads the same from the volcano to the lagoon and the endless
## ocean melts into the horizon.
func refresh_zone_fog(territory: int) -> void:
	var ov: Dictionary = _map_fog_override()
	if not ov.is_empty():
		_target_zone_fog_tint = ov.get("tint", Color(1, 1, 1)) as Color
		_target_zone_fog_density_scale = float(ov.get("density", 1.0))
		# The uniform tint would otherwise repaint the whole horizon sky and hide the sunrise/sunset —
		# ease the fog's grip on the SKY so the dawn/dusk gradient shows through (the sea still fogs).
		_sky_fog_affect = SKY_FOG_AFFECT_OVERRIDE
		return
	_target_zone_fog_tint = ZoneProfiles.fog_tint(territory)
	_target_zone_fog_density_scale = ZoneProfiles.fog_density_scale(territory)
	_sky_fog_affect = 1.0


## The active map's uniform-fog override ({tint, density}), or an empty Dictionary when the
## map drives fog per-territory (every map but the island).
func _map_fog_override() -> Dictionary:
	var map: Node = MapContext.instance.active_map if MapContext.instance else null
	if map and map.has_method("fog_override"):
		return map.fog_override()
	return {}


## Recursively find a child node of a specific class.
func _find_child_of_type(node: Node, type_name: String) -> Node:
	if node.get_class() == type_name:
		return node
	for child: Node in node.get_children():
		var found: Node = _find_child_of_type(child, type_name)
		if found:
			return found
	return null
