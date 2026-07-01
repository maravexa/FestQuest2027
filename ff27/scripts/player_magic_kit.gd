class_name PlayerMagicKit
extends RefCounted

## Self-contained Magelight subsystem extracted from PlayerController. Owns the floating amber orb
## (a glowing sphere + OmniLight3D) and its timer/bob state. The orb is parented to the player node
## passed into `start()` (which never rotates) so it follows the player around the dungeons.
##
## Behaviour is identical to the former inline PlayerController implementation: same orb mesh/light,
## same colour, same duration, same bob motion, same height, added to the same parent.

const _EMISSIVE_SHADER: Shader = preload("res://ff27/shaders/emissive.gdshader")
const MAGELIGHT_HEIGHT: float = 2.2     # how high above the body centre the Magelight orb floats
const MAGELIGHT_RANGE: float = 12.0     # the orb's OmniLight3D range — modest for the iGPU / Compatibility budget
const MAGELIGHT_ENERGY: float = 2.0     # the orb's OmniLight3D energy

var _orb: Node3D = null                 # the floating amber light, null when Magelight is inactive
var _timer: float = 0.0                 # seconds of Magelight remaining
var _bob: float = 0.0                   # phase accumulator for the orb's gentle hover


## Magelight: conjures (or refreshes the timer on) the floating amber orb above the player. The orb is
## parented to `owner` (the body, which never rotates) so it follows the player around the dungeons.
func start(owner: Node3D, duration: float, color: Color) -> void:
	_timer = duration
	if _orb != null and is_instance_valid(_orb):
		return  # already lit — the refreshed timer just extends it
	_orb = _build_orb(color)
	owner.add_child(_orb)
	_orb.position = Vector3(0.0, MAGELIGHT_HEIGHT, 0.0)


## Snuffs out the Magelight orb.
func stop() -> void:
	_timer = 0.0
	if _orb != null and is_instance_valid(_orb):
		_orb.queue_free()
	_orb = null


## True while the Magelight orb is lit (timer running).
func is_active() -> bool:
	return _timer > 0.0


## Advances the Magelight each frame: floats the orb and expires it when the timer runs out.
func tick(delta: float) -> void:
	if _timer > 0.0:
		_timer -= delta
		if _timer <= 0.0:
			stop()
		elif _orb != null and is_instance_valid(_orb):
			_bob += delta
			_orb.position.y = MAGELIGHT_HEIGHT + sin(_bob * 2.0) * 0.12


## Builds the Magelight orb: a small glowing sphere plus an OmniLight3D (shadows off for the iGPU budget).
func _build_orb(color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "MagelightOrb"
	var orb := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	mesh.radial_segments = 8
	mesh.rings = 4
	orb.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = _EMISSIVE_SHADER
	mat.set_shader_parameter("emission_color", color)
	mat.set_shader_parameter("emission_energy", 2.5)
	mat.set_shader_parameter("pulse_speed", 1.5)
	mat.set_shader_parameter("pulse_min", 0.6)
	orb.material_override = mat
	root.add_child(orb)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = MAGELIGHT_ENERGY
	light.omni_range = MAGELIGHT_RANGE
	light.shadow_enabled = false
	light.add_to_group(ProfilerGroups.LIGHTS)
	root.add_child(light)
	return root
