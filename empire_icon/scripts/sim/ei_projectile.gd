## EIProjectile — a small homing projectile fired by a garrisoned outpost, a ship, or a RANGED unit.
##
## Flies toward its target (a unit OR a building); on arrival it applies its damage (if the target is
## still a valid, non-garrisoned, living enemy) and frees itself. If the target dies or garrisons
## mid-flight, the bolt finishes its arc to the last-known point and expires harmlessly. Kept
## deliberately simple (no collision shapes) to stay cheap on the Compatibility renderer.
class_name EIProjectile
extends Node3D

const SPEED: float = 24.0
const LIFETIME: float = 3.0
const HIT_DISTANCE: float = 0.5

var _target = null            # EIUnit
var _damage: int = 0
var _life: float = LIFETIME
var _last_target_pos: Vector3 = Vector3.ZERO


func setup(target, damage: int, color: Color) -> void:
	_target = target
	_damage = damage
	if target != null and is_instance_valid(target):
		_last_target_pos = target.global_position + Vector3(0.0, 0.6, 0.0)
	_build_visual(color)


func _build_visual(color: Color) -> void:
	var sph := SphereMesh.new()
	sph.radius = 0.18
	sph.height = 0.36
	sph.radial_segments = 8
	sph.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	add_child(mi)


func _physics_process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return

	var tpos: Vector3 = _last_target_pos
	var target_live: bool = _is_target_live()
	if target_live:
		tpos = _target.global_position + Vector3(0.0, 0.6, 0.0)
		_last_target_pos = tpos

	var to: Vector3 = tpos - global_position
	var d: float = to.length()
	var step: float = SPEED * delta
	if d <= maxf(step, HIT_DISTANCE):
		if target_live:
			_target.take_hit(_damage, self)
		queue_free()
		return
	global_position += to / d * step


## True if the target can still take this hit. Units expose is_targetable() (a garrisoned unit is
## not); buildings expose only is_alive(). Checking is_targetable() first keeps the unit garrison rule.
func _is_target_live() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	if _target.has_method("is_targetable"):
		return _target.is_targetable()
	if _target.has_method("is_alive"):
		return _target.is_alive()
	return false
