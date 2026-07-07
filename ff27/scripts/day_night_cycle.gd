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
const PHASES: Array[Dictionary] = [
	{  # NIGHT: 0.0 – 0.2 (and wraps from 0.85 – 1.0)
		"name": "night",
		"time_center": 0.0,
		"sun_color": Color(0.4, 0.5, 0.8),
		"sun_energy": 0.16,
		"fog_color": Color(0.1, 0.1, 0.2),
		"fog_density": 0.004,
		"sky_top": Color(0.03, 0.03, 0.09),
		"sky_horizon": Color(0.06, 0.06, 0.13),
		"ambient_color": Color(0.16, 0.16, 0.28),
		"ambient_energy": 0.11,
		"glow_intensity": 0.6,
		"exposure": 0.55,
	},
	{  # DAWN / SUNRISE: 0.2 – 0.35 — a sunny YELLOW → ORANGE → BLUE gradient. Warm yellow at the horizon,
		# an orange haze band (fog_color doubles as the mid horizon band the sky shader draws), and clear
		# blue overhead. Cinematic: the same warm-to-blue ramp flows into the fog for a bright sunrise.
		"name": "dawn",
		"time_center": 0.25,
		"sun_color": Color(1.0, 0.82, 0.5),
		"sun_energy": 0.6,
		"fog_color": Color(0.98, 0.6, 0.3),
		"fog_density": 0.0032,
		"sky_top": Color(0.28, 0.55, 0.92),
		"sky_horizon": Color(1.0, 0.82, 0.35),
		"ambient_color": Color(0.66, 0.56, 0.46),
		"ambient_energy": 0.3,
		"glow_intensity": 0.4,
		"exposure": 0.82,
	},
	{  # DAY: 0.35 – 0.65
		"name": "day",
		"time_center": 0.5,
		"sun_color": Color(1.0, 0.95, 0.8),
		"sun_energy": 1.0,
		"fog_color": Color(0.75, 0.7, 0.6),
		# Floor tuned against WorldBuilder.VEG_VISIBILITY_RANGE: the scattered vegetation
		# pops out of rendering at that distance, and this density keeps the cull boundary
		# inside the day haze so the pop reads as fog, not vanishing plants. Retune together.
		"fog_density": 0.0025,
		"sky_top": Color(0.3, 0.5, 0.9),
		"sky_horizon": Color(0.7, 0.75, 0.8),
		"ambient_color": Color(0.7, 0.7, 0.75),
		"ambient_energy": 0.4,
		"glow_intensity": 0.4,
		"exposure": 1.0,
	},
	{  # DUSK / SUNSET: 0.65 – 0.85 — a dreamy ORANGE-RED → ORANGE → PINK gradient. Orangish-red at the
		# horizon, a warm orange haze band (fog_color = the mid horizon band), and soft dreamy pink
		# overhead. Cinematic: the warm sunset ramp bleeds into the fog for a hazy, dreamy dusk.
		"name": "dusk",
		"time_center": 0.75,
		"sun_color": Color(1.0, 0.42, 0.24),
		"sun_energy": 0.5,
		"fog_color": Color(0.95, 0.5, 0.38),
		"fog_density": 0.0034,
		"sky_top": Color(0.72, 0.4, 0.6),
		"sky_horizon": Color(0.92, 0.32, 0.2),
		"ambient_color": Color(0.56, 0.36, 0.42),
		"ambient_energy": 0.25,
		"glow_intensity": 0.5,
		"exposure": 0.8,
	},
]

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
	# Object shadow casting is a separate experiment toggle (the "simple shadows on objects"
	# pass): walk the streamed/scattered content and switch its meshes' cast_shadow to match.
	VideoSettings.apply_object_shadows_to_tree(get_tree())


func _on_video_setting_changed(key: StringName) -> void:
	if key == &"shadow_quality" or key == &"object_shadows" or key == &"":
		_apply_shadow_settings()
	# The volumetric fog / cloud toggles change fog density + sky uniforms, and the Glow toggle gates
	# the bloom pass — re-apply the environment so they take effect immediately (skipped underground,
	# where the sky/fog are the interior look).
	if key == &"volumetric_fog" or key == &"volumetric_clouds" or key == &"clouds" or key == &"glow" or key == &"":
		if not _interior:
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
	if paused or _interior:
		return   # interior (dungeon) mode freezes the cycle; torches do the lighting.

	time_of_day = fposmod(time_of_day + delta * time_scale / cycle_duration, 1.0)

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
	_jump_to(time_of_day + hours / HOURS_PER_CYCLE)


## Jumps forward to a named time of day: &"morning" (the sunrise), &"noon" (mid-day),
## &"evening" (the sunset) or &"midnight" (the moon's peak). Always lands on the NEXT
## occurrence, so skipping to "morning" at noon rolls through the coming night.
func skip_to_phase(phase: StringName) -> void:
	if not SKIP_TARGETS.has(phase):
		push_warning("DayNightCycle: unknown skip target '%s'" % String(phase))
		return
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
	time_of_day = fposmod(target, 1.0)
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
	if not sun_light:
		return

	# Rotate the light: full 360° over one cycle.
	# At noon (0.5): sun high above. At midnight (0.0): from below/opposite side.
	var angle: float = time_of_day * TAU
	sun_light.rotation.x = -angle + PI * 0.25

	# Interpolate sun color and energy.
	var props: Dictionary = _get_interpolated_properties()
	sun_light.light_color = props["sun_color"]
	sun_light.light_energy = props["sun_energy"]


## Writes the Environment properties that never vary with the time of day. Applied once
## per environment resolve (startup / map swap) rather than every physics frame — the
## per-frame _update_environment only touches the genuinely time-varying properties.
func _apply_static_environment() -> void:
	if not world_env or not world_env.environment:
		return
	var env: Environment = world_env.environment

	env.fog_sun_scatter = 0.3

	# Glow/bloom constants (intensity varies per phase and stays in _update_environment).
	env.glow_bloom = 0.3
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 1.0
	# Enable only the two cheapest levels for performance.
	env.set_glow_level(0, true)
	env.set_glow_level(1, true)
	for i: int in range(2, 7):
		env.set_glow_level(i, false)

	# Tonemap (nice-to-have, may not fully work on Compatibility).
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.0

	# Adjustments.
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.9
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.05


func _update_environment() -> void:
	if not world_env or not world_env.environment:
		return

	var env: Environment = world_env.environment
	var props: Dictionary = _get_interpolated_properties()

	# Fog. The "Volumetric Fog" toggle thickens the haze so the distant ocean fades into the sky
	# shader's horizon band (sea + sky blur together). It stays off by default (budget-safe).
	if _fog_enabled:
		env.fog_enabled = true
		var base_fog: Color = props["fog_color"]
		env.fog_light_color = Color(
			base_fog.r * _zone_fog_tint.r,
			base_fog.g * _zone_fog_tint.g,
			base_fog.b * _zone_fog_tint.b
		)
		env.fog_density = props["fog_density"] * _zone_fog_density_scale
		# Let the phase's sunrise/sunset sky gradient read through a strong uniform fog tint (the island):
		# see SKY_FOG_AFFECT_OVERRIDE. Distant sea geometry still fogs — this only governs the sky.
		env.fog_sky_affect = _sky_fog_affect
		if _volumetric_fog_active():
			env.fog_density *= FOG_HAZE_DENSITY_MULT

	# Sky — drive the custom sky shader (sun/moon/stars/clouds/haze), or fall back to a per-map
	# ProceduralSkyMaterial's two gradient colours. Runs after the fog block so the haze band can
	# read the freshly-tinted fog colour.
	_update_sky(env, props)

	# Ambient light.
	env.ambient_light_color = props["ambient_color"]
	env.ambient_light_energy = props["ambient_energy"]

	# Brightness curve: tonemap exposure peaks at noon and dips at night (see PHASES.exposure).
	env.tonemap_exposure = props.get("exposure", 1.0)

	# Glow intensity varies with the phase keyframes; the rest of the glow setup is
	# static (see _apply_static_environment). The glow/bloom pass itself is gated by the Video
	# panel's Glow toggle (the Low quality preset drops it to save fill-rate).
	env.glow_enabled = VideoSettings.glow_enabled()
	env.glow_intensity = props["glow_intensity"]


## Feeds the current sky look to the environment's sky material. The shell uses the custom Sky shader
## (overworld_sky.gdshader) — gradient + a glowing sun disk where the light points, an opposing full
## moon, a night star field, and the two opt-in Video layers (volumetric clouds / horizon-haze fog).
## A per-map ProceduralSkyMaterial (no custom shader) still gets its two gradient colours.
func _update_sky(env: Environment, props: Dictionary) -> void:
	if env.sky == null:
		return
	if env.sky.sky_material is ProceduralSkyMaterial:
		var pm: ProceduralSkyMaterial = env.sky.sky_material as ProceduralSkyMaterial
		pm.sky_top_color = props["sky_top"]
		pm.sky_horizon_color = props["sky_horizon"]
		return
	if not (env.sky.sky_material is ShaderMaterial):
		return
	var mat: ShaderMaterial = env.sky.sky_material as ShaderMaterial

	var sky_horizon: Color = props["sky_horizon"]
	mat.set_shader_parameter(&"sky_top_color", props["sky_top"])
	mat.set_shader_parameter(&"sky_horizon_color", sky_horizon)
	mat.set_shader_parameter(&"ground_color", sky_horizon * 0.4)

	# Sun/moon directions: the light shines along its -Z, so +Z of its basis points TOWARD the sun.
	# The moon rides the opposite side of the sky. star_intensity / a day factor follow the sun's
	# elevation so stars fade in after dusk and the clouds darken at night.
	var sun_dir: Vector3 = Vector3(0.0, 1.0, 0.0)
	if sun_light:
		sun_dir = sun_light.global_transform.basis.z.normalized()
	var night: float = clampf((0.08 - sun_dir.y) / 0.25, 0.0, 1.0)
	var day_factor: float = 1.0 - night

	mat.set_shader_parameter(&"sun_direction", sun_dir)
	mat.set_shader_parameter(&"sun_color", props["sun_color"])
	mat.set_shader_parameter(&"moon_direction", -sun_dir)
	mat.set_shader_parameter(&"moon_brightness", 0.35 + 0.95 * night)
	mat.set_shader_parameter(&"star_intensity", night)

	# Volumetric clouds (opt-in): coverage on/off, tinted by daylight so they grey down at night.
	mat.set_shader_parameter(&"cloud_amount", VOLUMETRIC_CLOUD_AMOUNT if _volumetric_clouds_active() else 0.0)
	var lit: Color = Color(1, 1, 1).lerp(props["fog_color"], 0.12)
	var cloud_col: Color = lit * (0.35 + 0.65 * day_factor)
	mat.set_shader_parameter(&"cloud_color", cloud_col)
	mat.set_shader_parameter(&"cloud_dark", cloud_col * 0.5)

	# Volumetric fog (opt-in): the horizon haze band, matched to the live fog colour so the sea and
	# sky blur to the same tone at the horizon.
	mat.set_shader_parameter(&"haze_strength", 0.7 if _volumetric_fog_active() else 0.0)
	mat.set_shader_parameter(&"haze_color", env.fog_light_color)


## Whether the "Volumetric Clouds" look is active: the master Clouds toggle on AND the volumetric
## variant selected. When active the sky shader draws the layered cover and SkyClouds stands down.
func _volumetric_clouds_active() -> bool:
	return VideoSettings.is_clouds_enabled() and VideoSettings.is_volumetric_clouds_enabled()


## Whether the "Volumetric Fog" horizon haze is active.
func _volumetric_fog_active() -> bool:
	return VideoSettings.is_volumetric_fog_enabled()


## Returns interpolated properties between the two nearest phase keyframes.
func _get_interpolated_properties() -> Dictionary:
	# Find which two phases we're between by sorting phases by circular distance.
	var best_a: Dictionary = PHASES[0]
	var best_b: Dictionary = PHASES[0]
	var best_a_dist: float = 1.0
	var best_b_dist: float = 1.0

	# Find two closest phase centers.
	var sorted_phases: Array[Dictionary] = []
	for phase: Dictionary in PHASES:
		var dist: float = _circular_distance(time_of_day, phase["time_center"])
		sorted_phases.append({"phase": phase, "dist": dist})

	sorted_phases.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])

	best_a = sorted_phases[0]["phase"]
	best_b = sorted_phases[1]["phase"]

	# Calculate blend factor between the two closest phases.
	var dist_a: float = sorted_phases[0]["dist"]
	var dist_b: float = sorted_phases[1]["dist"]
	var total: float = dist_a + dist_b
	var blend: float = 0.0
	if total > 0.001:
		blend = dist_a / total  # 0 = fully A, 1 = fully B

	var result: Dictionary = {}
	for key: String in best_a.keys():
		if key == "name" or key == "time_center":
			continue
		var val_a: Variant = best_a[key]
		var val_b: Variant = best_b[key]
		if val_a is Color:
			result[key] = (val_a as Color).lerp(val_b as Color, blend)
		elif val_a is float:
			result[key] = lerpf(val_a as float, val_b as float, blend)
	return result


## Circular distance on [0, 1) range, accounting for wrap-around.
func _circular_distance(a: float, b: float) -> float:
	var d: float = absf(a - b)
	return minf(d, 1.0 - d)


func _get_phase_name() -> String:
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
