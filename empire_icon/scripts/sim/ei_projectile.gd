## EIProjectile — a small homing projectile fired by a garrisoned outpost, a ship, or a RANGED unit.
##
## Flies toward its target (a unit OR a building); on arrival it applies its damage (if the target is
## still a valid, non-garrisoned, living enemy) and frees itself. If the target dies or garrisons
## mid-flight, the bolt finishes its arc to the last-known point and expires harmlessly. Kept
## deliberately simple (no collision shapes) to stay cheap on the Compatibility renderer.
class_name EIProjectile
extends Node3D

## Stable identity within the owned match; never a process instance ID.
var sim_id: int = 0

const SPEED: float = 24.0
const LIFETIME: float = 3.0
const HIT_DISTANCE: float = 0.5

## One bolt mesh + one material per bolt color, shared across every projectile (the geometry is
## identical and the color material never animates), so firing a bolt allocates no RenderingServer
## resources — only reuses a pooled node. See EIWorld's projectile pool.
static var _shared_mesh: SphereMesh = null
static var _mats: Dictionary = {}  # color rgba32 int → StandardMaterial3D

var world = null
var _color: Color = Color.WHITE
var _target = null            # EIUnit
var _damage: int = 0
## Who fired this bolt (an EIUnit or EIBuilding), passed to the target's take_hit so combat XP is
## credited to the shooter — not to the projectile. null when no source was supplied.
var _source = null
var _life: float = LIFETIME
var _last_target_pos: Vector3 = Vector3.ZERO
var _mi: MeshInstance3D = null
## Set by EIWorld so a spent bolt returns to the pool instead of freeing; null → queue_free.
var recycler: Callable = Callable()


func setup(target, damage: int, color: Color, source = null) -> void:
	_color = color
	_target = target
	_damage = damage
	_source = source
	_life = LIFETIME  # reset for pooled reuse
	if target != null and is_instance_valid(target):
		_last_target_pos = target.global_position + Vector3(0.0, 0.6, 0.0)
	_build_visual(color)


func _build_visual(color: Color) -> void:
	if _mi == null:
		_mi = MeshInstance3D.new()
		_mi.mesh = _bolt_mesh()
		add_child(_mi)
	_mi.material_override = _bolt_mat(color)


static func _bolt_mesh() -> SphereMesh:
	if _shared_mesh == null:
		var sph := SphereMesh.new()
		sph.radius = 0.18
		sph.height = 0.36
		sph.radial_segments = 8
		sph.rings = 4
		_shared_mesh = sph
	return _shared_mesh


static func _bolt_mat(color: Color) -> StandardMaterial3D:
	var key: int = color.to_rgba32()
	var mat: StandardMaterial3D = _mats.get(key, null)
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = color
		mat.emission_enabled = true
		mat.emission = color
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mats[key] = mat
	return mat


## Spent (hit / expired): return to the pool if EIWorld gave us a recycler, else free.
func _expire() -> void:
	_target = null
	_source = null
	if recycler.is_valid():
		recycler.call(self)
	else:
		queue_free()


func simulation_tick(delta: float) -> void:
	_life -= delta
	if _life <= 0.0:
		_expire()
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
			# Credit the hit to the ORIGINAL shooter (for XP), not the bolt; fall back to the bolt when the
			# source is gone so take_hit still gets a non-null attacker arg.
			var src: Variant = _source if _source != null and is_instance_valid(_source) else self
			_target.take_hit(_damage, src)
		_expire()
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
