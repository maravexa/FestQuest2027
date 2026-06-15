## WanderMover — a reusable component that makes its host node wander aimlessly across nearby
## traversable flat ground. Attached to NPCs and (un-ridden) horses so the overworld feels alive.
##
## It moves the host KINEMATICALLY: each step nudges the host toward a random nearby target and
## snaps its Y to the terrain height (keeping the seat offset its spawner gave it), rather than
## running a physics body. This works uniformly for StaticBody3D NPCs and the Node3D horse, on both
## the finite map (TerrainGenerator) and the streamed infinite map (ChunkTerrain) — the terrain is
## reached through MapContext.terrain, whose get_height_at is valid everywhere.
##
## "Traversable flat ground" = the path from here to a candidate target never exceeds `max_slope`
## (so a wanderer never tries to climb a wall it couldn't walk up). Targets stay within `home_radius`
## of the spawn point, so a wanderer mills around its home rather than drifting to the horizon.
##
## Performance: wandering is skipped while the host is farther than `active_range` from the player,
## so off-screen ambient creatures freeze in place and cost nothing. Physics-process only (so it
## halts cleanly while the tree is paused).
class_name WanderMover
extends Node

## Stroll speed in world units / second (kept slow — this is idle ambience).
@export var move_speed: float = 1.2
## Optional faster "run" gait. When run_speed > 0, each new leg has a run_chance of being travelled
## at run_speed instead of move_speed, so a wanderer occasionally bursts into a run between strolls.
## Left at 0 (disabled) for villagers; the ambient creatures opt in so their Gallop animation
## actually triggers (the host reads its own movement speed to pick the matching clip).
@export var run_speed: float = 0.0
@export var run_chance: float = 0.0
## How far the host may stray from its spawn home.
@export var home_radius: float = 16.0
## New-target distance range from the host's current position.
@export var step_min: float = 4.0
@export var step_max: float = 11.0
## Idle pause range (seconds) between walks.
@export var idle_min: float = 1.5
@export var idle_max: float = 6.0
## Turn rate (lerp factor) toward the heading.
@export var turn_speed: float = 6.0
## Distance at which a target counts as reached.
@export var arrive_dist: float = 0.5
## Max traversable slope as rise/run. tan(48°) ≈ 1.11, matching the player's ~50° floor limit.
@export var max_slope: float = 1.1
## Wandering is skipped beyond this distance from the player (off-screen freeze for cheap ambience).
@export var active_range: float = 130.0
## How many points along a candidate path are slope-checked.
@export var path_samples: int = 4
## How many candidate targets to try before giving up and idling.
@export var place_attempts: int = 6
## Optional node to rotate to face travel (e.g. an NPC's MeshRoot). Defaults to the host itself.
@export var face_node_path: NodePath = NodePath()

var _host: Node3D = null
var _face: Node3D = null
var _terrain: TerrainGenerator = null
var _home: Vector3 = Vector3.ZERO
var _target: Vector3 = Vector3.ZERO
var _has_target: bool = false
## True while the current leg is being travelled at run_speed (rolled per target in _choose_target).
var _running: bool = false
var _idle: float = 0.0
var _foot_offset: float = 0.0
var _started: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## Convenience factory: builds a WanderMover with the given tuning and adds it under `host`. Used by
## the spawners so wandering is opt-in (hand-placed and special NPCs stay put).
static func attach(host: Node3D, face_node: Node3D = null, p_home_radius: float = 16.0,
		p_move_speed: float = 1.2) -> WanderMover:
	var mover: WanderMover = WanderMover.new()
	mover.home_radius = p_home_radius
	mover.move_speed = p_move_speed
	if face_node != null:
		mover.face_node_path = face_node.get_path()
	host.add_child(mover)
	return mover


func _ready() -> void:
	_host = get_parent() as Node3D
	if _host == null:
		set_physics_process(false)
		return
	_rng.randomize()
	# Capture the home/seat after the spawner has anchored the host to the ground (deferred so the
	# host's final spawn position is read, not its pre-anchor one).
	call_deferred("_capture_home")


func _capture_home() -> void:
	if _host == null or not is_instance_valid(_host):
		return
	if face_node_path.is_empty():
		_face = _host
	else:
		_face = get_node_or_null(face_node_path) as Node3D
		if _face == null:
			_face = _host
	_home = _host.global_position
	_terrain = _resolve_terrain()
	if _terrain != null:
		_foot_offset = _host.global_position.y - _terrain_height(_home.x, _home.z)
	_idle = _rng.randf_range(0.0, idle_max)
	_started = true


## Lets the host be picked up and carried (e.g. a horse being mounted): pauses wandering and re-homes
## to wherever it is set down so it resumes milling about its new spot.
func set_active(active: bool) -> void:
	set_physics_process(active)
	if active:
		_has_target = false
		_idle = _rng.randf_range(idle_min, idle_max)
		if _host != null and is_instance_valid(_host):
			_home = _host.global_position
			if _terrain != null:
				_foot_offset = _host.global_position.y - _terrain_height(_home.x, _home.z)


func _physics_process(delta: float) -> void:
	if not _started or _host == null or not is_instance_valid(_host):
		return
	if _terrain == null or not is_instance_valid(_terrain):
		_terrain = _resolve_terrain()
		if _terrain == null:
			return
	# Off-screen freeze: don't wander while far from the player.
	var player: Node3D = MapContext.instance.player if MapContext.instance else null
	if player != null and _host.global_position.distance_squared_to(player.global_position) > active_range * active_range:
		return

	if _idle > 0.0:
		_idle -= delta
		return
	if not _has_target:
		if not _choose_target():
			_idle = _rng.randf_range(idle_min, idle_max)
			return
	_step_toward(delta)


## Picks a random nearby target on traversable ground within home_radius of home. False when no
## valid target was found this attempt (the caller then idles a beat and retries later).
func _choose_target() -> bool:
	var origin: Vector3 = _host.global_position
	for _i in range(place_attempts):
		var ang: float = _rng.randf() * TAU
		var dist: float = _rng.randf_range(step_min, step_max)
		var cand: Vector3 = origin + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
		if Vector2(cand.x - _home.x, cand.z - _home.z).length() > home_radius:
			continue
		if _path_traversable(origin, cand):
			_target = cand
			_has_target = true
			# Roll this leg's gait: an opted-in runner occasionally bursts into a run. The host reads
			# its resulting speed from its own movement to drive a speed-matched animator.
			_running = run_speed > 0.0 and _rng.randf() < run_chance
			return true
	return false


## True when every step from `from` to `to` stays within max_slope — i.e. the wanderer could
## actually walk the whole way without scaling a steep wall.
func _path_traversable(from: Vector3, to: Vector3) -> bool:
	var run: float = Vector2(to.x - from.x, to.z - from.z).length() / float(path_samples)
	if run <= 0.001:
		return false
	var prev_h: float = _terrain_height(from.x, from.z)
	for s in range(1, path_samples + 1):
		var t: float = float(s) / float(path_samples)
		var h: float = _terrain_height(lerpf(from.x, to.x, t), lerpf(from.z, to.z, t))
		if absf(h - prev_h) / run > max_slope:
			return false
		prev_h = h
	return true


func _step_toward(delta: float) -> void:
	var pos: Vector3 = _host.global_position
	var to: Vector3 = _target - pos
	to.y = 0.0
	var d: float = to.length()
	if d < arrive_dist:
		_has_target = false
		_idle = _rng.randf_range(idle_min, idle_max)
		return
	var dir: Vector3 = to / d
	var speed: float = run_speed if _running else move_speed
	var new_pos: Vector3 = pos + dir * speed * delta
	new_pos.y = _terrain_height(new_pos.x, new_pos.z) + _foot_offset
	_host.global_position = new_pos
	if _face != null and is_instance_valid(_face):
		_face.rotation.y = lerp_angle(_face.rotation.y, atan2(dir.x, dir.z), turn_speed * delta)


func _terrain_height(x: float, z: float) -> float:
	return float(_terrain.get_height_at(x, z))


func _resolve_terrain() -> TerrainGenerator:
	if MapContext.instance and MapContext.instance.terrain:
		return MapContext.instance.terrain
	return null
