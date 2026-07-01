## SharkCreature — one shark in the tutorial island's circling SWARM. Idle, the sharks glide in a slow
## ring AROUND the island (orbiting patrol_center at orbit_radius), minding their own business. The moment
## the player SWIMS out past the shallows, any shark in range breaks the ring and BEELINES them, biting for
## BITE_DAMAGE on a cooldown — the boatless castaway's "fence" back onto the beach.
##
## Self-contained — it loads + loops the Shark GLB, swims itself within the deep-water band (queried from
## WaterSurface + the active terrain), and damages PlayerVitals on a bite. No SwimMover / spawner needed:
## just `add_child(SharkCreature.new())` and set patrol_center / orbit_radius / orbit_angle for its slot in
## the ring. The model scale / facing are eyeballed in-engine (see MODEL_SCALE / MODEL_YAW).
class_name SharkCreature
extends Node3D

const MODEL_PATH: String = "res://ff27/assets/creatures/Shark.glb"
## Doubled (was 23) — a shark bite is a serious threat that punishes lingering in deep water.
const BITE_DAMAGE: int = 46
## A bite lands when the snout is this close to the swimmer.
const BITE_RANGE: float = 3.2
## The bite test is taken from a point this far in FRONT of the shark's origin (its snout), so damage
## lands the instant the nose reaches the swimmer rather than when the body-centre does.
const NOSE_OFFSET: float = 2.2
## Shared group for aquatic bodies that separate from each other (see _separate). Sharks + swim-mover fish.
const AQUATIC_BODY_GROUP: StringName = &"aquatic_body"
## Mutual separation: push apart from another aquatic body closer than this (world units), so the hunting
## swarm no longer clips through itself.
const SEPARATION_RADIUS: float = 4.0
const SEPARATION_SPEED: float = 4.0
## How far the shark senses a swimmer.
const DETECT_RANGE: float = 70.0
const BITE_COOLDOWN: float = 1.4
const PATROL_SPEED: float = 5.0
## Speed while beelining the player (see _chase) — 20% faster than the old 9.5 so a fleeing swimmer
## can't simply out-crawl the shark back to shore.
const CHASE_SPEED: float = 11.4
## Stay this far below the surface / above the seabed while swimming.
const CLEARANCE: float = 1.6
## Only hunts the player while they are over water at least this deep (i.e. past the shallows), so the
## shark never beaches itself chasing a wader on the sand.
const MIN_HUNT_DEPTH: float = 3.0
## A swarm shark is much smaller than the old lone giant.
const MODEL_SCALE: float = 0.95
## The Shark GLB's nose points +Z; looking_at aims -Z down travel, so it needs a 180° flip to swim
## FORWARD (nose-first) instead of tail-first.
const MODEL_YAW_DEG: float = 180.0

## The point the idle ring is centred on (the island origin) and the radius this shark orbits it at. Set
## by the spawner; defaults keep a lone shark circling the world origin.
var patrol_center: Vector3 = Vector3.ZERO
var orbit_radius: float = 100.0
## This shark's current bearing around patrol_center, and which way it circles (+1 / -1). The spawner
## seeds the angle so the swarm is spread around the ring; the whole swarm shares a direction.
var orbit_angle: float = 0.0
var orbit_dir: float = 1.0

var _bite_timer: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	add_to_group(AQUATIC_BODY_GROUP)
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
	_separate(delta)


## The player IF they are valid prey — swimming in deep water within DETECT_RANGE — else null.
func _hunt_target() -> Node3D:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var player: Node = tree.get_first_node_in_group(&"player")
	if not (player is Node3D):
		return null
	var pp: Vector3 = (player as Node3D).global_position
	# Shadow DETECTION perks shrink the range at which the shark senses the player (×1.0 with no perk).
	var detect_range: float = DETECT_RANGE * SkillEffects.get_mult(SkillEffectDef.Channel.DETECTION)
	if global_position.distance_to(pp) > detect_range:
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
	# Bite from the SNOUT (a point NOSE_OFFSET ahead, along the shark's forward -Z), so the hit lands the
	# instant the nose reaches the swimmer instead of waiting for the body-centre to overlap them.
	var nose: Vector3 = global_position - global_transform.basis.z * NOSE_OFFSET
	if nose.distance_to(pp) <= BITE_RANGE and _bite_timer <= 0.0:
		_bite_timer = BITE_COOLDOWN
		PlayerVitals.damage(BITE_DAMAGE)


## Idle: glide along the ring around the island. Advance the bearing so the shark's linear pace is ~
## PATROL_SPEED, aim a little ahead on the circle and steer toward it — so the swarm reads as slowly
## circling the island rather than darting to random spots.
func _patrol(delta: float) -> void:
	var ang_vel: float = orbit_dir * PATROL_SPEED / maxf(orbit_radius, 1.0)
	orbit_angle = wrapf(orbit_angle + ang_vel * delta, 0.0, TAU)
	var ahead: float = orbit_angle + orbit_dir * 0.25
	var cx: float = patrol_center.x + cos(ahead) * orbit_radius
	var cz: float = patrol_center.z + sin(ahead) * orbit_radius
	var surf: float = WaterSurface.base_level_at(cx, cz)
	var want_y: float = (surf - CLEARANCE) if WaterSurface.has_water(surf) else global_position.y
	_move_toward(Vector3(cx, _clamp_y(cx, cz, want_y), cz), PATROL_SPEED, delta)


## Nudges this shark away from any other aquatic body within SEPARATION_RADIUS so the hunting swarm reads
## as separate sharks instead of overlapping meshes. Kinematic boid-style separation (these creatures carry
## no physics body): sum the push-aparts, apply to the position, then re-clamp into the swim band.
func _separate(delta: float) -> void:
	var push: Vector3 = Vector3.ZERO
	for other: Node in get_tree().get_nodes_in_group(AQUATIC_BODY_GROUP):
		if other == self or not (other is Node3D):
			continue
		var to: Vector3 = global_position - (other as Node3D).global_position
		var d: float = to.length()
		if d > 0.001 and d < SEPARATION_RADIUS:
			push += (to / d) * ((SEPARATION_RADIUS - d) / SEPARATION_RADIUS)
	if push == Vector3.ZERO:
		return
	global_position += push * SEPARATION_SPEED * delta
	global_position.y = _clamp_y(global_position.x, global_position.z, global_position.y)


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
