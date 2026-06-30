## SharkCreature — a predatory shark that patrols the deep ocean and BEELINES any player swimming past
## the shallows, biting for BITE_DAMAGE on a cooldown. It is the tutorial island's "fence": with no boats
## moored, a player who tries to swim out to sea is harried and chewed back toward the beach.
##
## Self-contained — it loads + loops the Shark GLB, swims itself within the deep-water band (queried from
## WaterSurface + the active terrain), and damages PlayerVitals on a bite. No SwimMover / spawner needed:
## just `add_child(SharkCreature.new())` with `home` set to the patrol centre. The model scale / facing are
## first-pass values to eyeball in-engine (see MODEL_SCALE / MODEL_YAW), per the no-Godot build constraint.
class_name SharkCreature
extends Node3D

const MODEL_PATH: String = "res://ff27/assets/creatures/Shark.glb"
const BITE_DAMAGE: int = 23
## A bite lands when the snout is this close to the swimmer.
const BITE_RANGE: float = 3.2
## How far the shark senses a swimmer.
const DETECT_RANGE: float = 70.0
const BITE_COOLDOWN: float = 1.4
const PATROL_SPEED: float = 6.0
const CHASE_SPEED: float = 9.5
## Stay this far below the surface / above the seabed while swimming.
const CLEARANCE: float = 1.6
## Only hunts the player while they are over water at least this deep (i.e. past the shallows), so the
## shark never beaches itself chasing a wader on the sand.
const MIN_HUNT_DEPTH: float = 3.0
## First-pass model placement — tune in-engine.
const MODEL_SCALE: float = 2.2
const MODEL_YAW_DEG: float = 0.0

## Patrol centre + leash radius (set by the spawner; defaults to the spawn position).
@export var home: Vector3 = Vector3.INF
@export var home_radius: float = 130.0

var _bite_timer: float = 0.0
var _target: Vector3 = Vector3.ZERO
var _has_target: bool = false
var _idle: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	if home == Vector3.INF:
		home = global_position
	_rng.randomize()
	_build_model()


func _build_model() -> void:
	var packed: PackedScene = load(MODEL_PATH) as PackedScene
	if packed == null:
		return
	var model: Node3D = packed.instantiate() as Node3D
	if model == null:
		return
	model.scale = Vector3.ONE * MODEL_SCALE
	model.rotation.y = deg_to_rad(MODEL_YAW_DEG)
	add_child(model)
	var ap: AnimationPlayer = _find_anim_player(model)
	if ap == null:
		return
	var clips: PackedStringArray = ap.get_animation_list()
	if clips.is_empty():
		return
	var clip: String = clips[0]
	for c: String in clips:
		var lc: String = c.to_lower()
		if lc.contains("swim") or lc.contains("idle"):
			clip = c
			break
	var anim: Animation = ap.get_animation(clip)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR
	ap.play(clip)


func _physics_process(delta: float) -> void:
	if _bite_timer > 0.0:
		_bite_timer -= delta
	var prey: Node3D = _hunt_target()
	if prey != null:
		_chase(prey, delta)
	else:
		_patrol(delta)


## The player IF they are valid prey — swimming in deep water within DETECT_RANGE — else null.
func _hunt_target() -> Node3D:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var player: Node = tree.get_first_node_in_group(&"player")
	if not (player is Node3D):
		return null
	var pp: Vector3 = (player as Node3D).global_position
	if global_position.distance_to(pp) > DETECT_RANGE:
		return null
	var surf: float = WaterSurface.base_level_at(pp.x, pp.z)
	if not WaterSurface.has_water(surf):
		return null
	# Past the shallows only: water column under the player must be deep, and the player must be in it.
	if surf - _seabed(pp.x, pp.z) < MIN_HUNT_DEPTH:
		return null
	if pp.y > surf + 0.5:
		return null
	return player as Node3D


func _chase(prey: Node3D, delta: float) -> void:
	var pp: Vector3 = prey.global_position
	_move_toward(Vector3(pp.x, _clamp_y(pp.x, pp.z, pp.y), pp.z), CHASE_SPEED, delta)
	if global_position.distance_to(pp) <= BITE_RANGE and _bite_timer <= 0.0:
		_bite_timer = BITE_COOLDOWN
		PlayerVitals.damage(BITE_DAMAGE)


func _patrol(delta: float) -> void:
	if _idle > 0.0:
		_idle -= delta
		return
	if not _has_target:
		_choose_target()
	if _has_target:
		_move_toward(_target, PATROL_SPEED, delta)
		if global_position.distance_to(_target) < 2.0:
			_has_target = false
			_idle = _rng.randf_range(0.5, 2.0)


func _choose_target() -> void:
	var ang: float = _rng.randf() * TAU
	var dist: float = _rng.randf_range(15.0, 45.0)
	var cand: Vector2 = Vector2(home.x, home.z) + Vector2(cos(ang), sin(ang)) * dist
	var from_home: Vector2 = cand - Vector2(home.x, home.z)
	if from_home.length() > home_radius:
		cand = Vector2(home.x, home.z) + from_home.normalized() * home_radius
	var surf: float = WaterSurface.base_level_at(cand.x, cand.y)
	if not WaterSurface.has_water(surf):
		_idle = 0.6   # not water here — pause, then pick elsewhere.
		return
	_target = Vector3(cand.x, _clamp_y(cand.x, cand.y, surf - CLEARANCE), cand.y)
	_has_target = true


## Glides toward `dest` at `speed`, kept inside the swim band, turning smoothly to face travel.
func _move_toward(dest: Vector3, speed: float, delta: float) -> void:
	var to: Vector3 = dest - global_position
	var d: float = to.length()
	if d < 0.01:
		return
	var dir: Vector3 = to / d
	global_position += dir * speed * delta
	global_position.y = _clamp_y(global_position.x, global_position.z, global_position.y)
	if absf(dir.y) < 0.95:
		var desired: Transform3D = global_transform.looking_at(global_position + dir, Vector3.UP)
		global_transform = global_transform.interpolate_with(desired, clampf(3.0 * delta, 0.0, 1.0))


## Clamps `want_y` into the navigable band (above seabed, below surface) at (x, z).
func _clamp_y(x: float, z: float, want_y: float) -> float:
	var surf: float = WaterSurface.base_level_at(x, z)
	if not WaterSurface.has_water(surf):
		return want_y
	var top: float = surf - CLEARANCE
	var bottom: float = _seabed(x, z) + CLEARANCE
	if bottom > top:
		return surf - CLEARANCE
	return clampf(want_y, bottom, top)


func _seabed(x: float, z: float) -> float:
	var terrain: Node = MapContext.instance.terrain if MapContext.instance else null
	if terrain != null and terrain.has_method("get_height_at"):
		return float(terrain.call("get_height_at", x, z))
	return WaterSurface.base_level_at(x, z) - 100.0


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c: Node in node.get_children():
		var r: AnimationPlayer = _find_anim_player(c)
		if r != null:
			return r
	return null
