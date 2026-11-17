## Scene-owned lighting: explicit references only, no groups, map routing or settings singletons.
## The owner advances its clock and provides quality options; resources must belong to its world.
class_name DayNightLighting
extends RefCounted

var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var profile = preload("res://shared/3d/day_night_lighting_profile.gd").new()
var time_of_day := 0.3
var _options: Dictionary = {}
const FOG_HAZE_DENSITY_MULT := 2.2
const VOLUMETRIC_CLOUD_AMOUNT := 0.5

func bind(sun: DirectionalLight3D, environment: WorldEnvironment) -> void:
	sun_light = sun
	world_env = environment
	apply_static_environment()

func _get_interpolated_properties() -> Dictionary:
	return profile.sample(time_of_day)

func update_sun(time: float) -> void:
	time_of_day = time
	if not sun_light:
		return

	# Rotate the light: full 360° over one cycle.
	# At noon (0.5): sun high above. At midnight (0.0): from below/opposite side.
	var angle: float = time_of_day * TAU
	sun_light.rotation.x = -angle + profile.orbit_offset

	# Interpolate sun color and energy.
	var props: Dictionary = _get_interpolated_properties()
	sun_light.light_color = props["sun_color"]
	sun_light.light_energy = props["sun_energy"]


## Writes the Environment properties that never vary with the time of day. Applied once
## per environment resolve (startup / map swap) rather than every physics frame — the
## per-frame _update_environment only touches the genuinely time-varying properties.
func apply_static_environment() -> void:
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


func update_environment(time: float, options: Dictionary = {}) -> void:
	time_of_day = time
	_options = options
	if not world_env or not world_env.environment:
		return

	var env: Environment = world_env.environment
	var props: Dictionary = _get_interpolated_properties()

	# Fog. The "Volumetric Fog" toggle thickens the haze so the distant ocean fades into the sky
	# shader's horizon band (sea + sky blur together). It stays off by default (budget-safe).
	env.fog_enabled = bool(_options.get("fog", true))
	if env.fog_enabled:
		env.fog_enabled = true
		var base_fog: Color = props["fog_color"]
		var tint: Color = _options.get("fog_tint", Color.WHITE)
		env.fog_light_color = Color(
			base_fog.r * tint.r,
			base_fog.g * tint.g,
			base_fog.b * tint.b
		)
		env.fog_density = props["fog_density"] * float(_options.get("fog_density_scale", 1.0))
		# Let the phase's sunrise/sunset sky gradient read through a strong uniform fog tint (the island):
		# see SKY_FOG_AFFECT_OVERRIDE. Distant sea geometry still fogs — this only governs the sky.
		env.fog_sky_affect = float(_options.get("sky_fog_affect", 1.0))
		if bool(_options.get("haze", false)):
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
	env.glow_enabled = bool(_options.get("glow", false))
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
	mat.set_shader_parameter(&"cloud_amount", VOLUMETRIC_CLOUD_AMOUNT if bool(_options.get("clouds", false)) else 0.0)
	var lit: Color = Color(1, 1, 1).lerp(props["fog_color"], 0.12)
	var cloud_col: Color = lit * (0.35 + 0.65 * day_factor)
	if _options.has("cloud_clock"):
		mat.set_shader_parameter(&"cloud_clock", float(_options.cloud_clock))
	mat.set_shader_parameter(&"cloud_color", cloud_col)
	mat.set_shader_parameter(&"cloud_dark", cloud_col * 0.5)

	# Volumetric fog (opt-in): the horizon haze band, matched to the live fog colour so the sea and
	# sky blur to the same tone at the horizon.
	mat.set_shader_parameter(&"haze_strength", 0.7 if bool(_options.get("haze", false)) else 0.0)
	mat.set_shader_parameter(&"haze_color", env.fog_light_color)
