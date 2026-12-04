## Rochester's representative local solar path. The full moon is visual only:
## no second shadow map, no below-horizon light, and no live astronomical claims.
extends RefCounted

const LATITUDE_RAD := 0.7532250589756869 # Rochester, approximately 43.1566° N
const FULL_DIRECT_ALTITUDE_RAD := 0.0523598775598299 # First 3 degrees: direct light fades in/out.
const SKY_SHADER := preload("res://ff27/shaders/rochester_celestial_sky.gdshader")
const MOON_DISK := preload("res://ff27/assets/rochester_celestials/moon_full_nasa_svs_5415.webp")

var active := false
var _env: Environment
var _original_sky: Sky
var _sun: DirectionalLight3D
var _original_sun_basis := Basis.IDENTITY


func bind(enabled: bool, sun: DirectionalLight3D, world_env: WorldEnvironment) -> void:
	_restore()
	active = enabled
	if not active:
		return
	_sun = sun
	if is_instance_valid(_sun):
		_original_sun_basis = _sun.basis
	if not is_instance_valid(world_env) or world_env.environment == null or world_env.environment.sky == null:
		return
	_env = world_env.environment
	_original_sky = _env.sky
	var local_sky := _original_sky.duplicate() as Sky
	var local_material := ShaderMaterial.new()
	local_material.shader = SKY_SHADER
	local_material.set_shader_parameter(&"lunar_disk", MOON_DISK)
	local_material.set_shader_parameter(&"sun_size", deg_to_rad(0.55))
	local_material.set_shader_parameter(&"moon_size", deg_to_rad(0.90))
	local_sky.sky_material = local_material
	_env.sky = local_sky


func _restore() -> void:
	if _env and _original_sky:
		_env.sky = _original_sky
	if is_instance_valid(_sun):
		_sun.basis = _original_sun_basis
	_env = null
	_original_sky = null
	_sun = null


static func solar_direction(time: float) -> Vector3:
	# Equinox hour angle. World X is east, world Z is south. Using a circular
	# path tilted by latitude keeps dawn/evening at the horizon and noon south.
	var hour_angle := (time - 0.5) * TAU
	return Vector3(-sin(hour_angle), cos(hour_angle) * cos(LATITUDE_RAD), cos(hour_angle) * sin(LATITUDE_RAD))


func apply_sun(time: float, shadow_quality: int) -> void:
	if not active or not is_instance_valid(_sun):
		return
	var direction := solar_direction(time)
	_sun.global_basis = Basis.looking_at(-direction, Vector3.UP)
	var altitude_sin := direction.y
	# Exact 06:00/18:00 can round to +/-e-17; treat both as on the horizon.
	var direct := smoothstep(0.00001, sin(FULL_DIRECT_ALTITUDE_RAD), altitude_sin)
	_sun.light_energy *= direct
	update_shadow_gate(shadow_quality)


func update_shadow_gate(shadow_quality: int) -> void:
	if active and is_instance_valid(_sun):
		_sun.shadow_enabled = shadow_quality > 0 and _sun.light_energy > 0.00001 and _sun.global_basis.z.y > 0.00001
