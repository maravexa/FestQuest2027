## SwimMover — the aquatic counterpart of WanderMover: drifts its host through 3D water between the
## seabed and the surface, picking gentle wander targets within a home territory. Where WanderMover snaps
## to the ground and tests slope, SwimMover moves in full 3D and tests WATER DEPTH (it keeps a clearance
## above the seabed and below the surface, so a fish never beaches or breaches). Kinematic, not a physics
## body; frozen when far from the player (off-screen cull) like WanderMover.
class_name SwimMover
extends Node3D

## Cruise speed (world units / sec).
@export var swim_speed: float = 1.2
## How far the host may stray from its spawn point.
@export var home_radius: float = 60.0
## Distance range of one wander leg.
@export var step_min: float = 12.0
@export var step_max: float = 36.0
## Stay at least this far above the seabed AND below the surface.
@export var clearance: float = 1.5
## Freeze (skip processing) when farther than this from the player.
@export var active_range: float = 170.0
## How quickly the host turns to face its travel direction (0..1 per frame-ish).
@export var turn_rate: float = 2.0
## Mutual separation: push the host away from another aquatic body closer than this, so schooling fish and
## passing sharks don't clip through one another. Kinematic (no physics body) — a boid-style nudge.
@export var separation_radius: float = 3.0
@export var separation_speed: float = 2.5

var _host: Node3D = null
var _home: Vector3 = Vector3.ZERO
var _target: Vector3 = Vector3.ZERO
var _has_target: bool = false
var _idle: float = 0.0


## Attaches a SwimMover to `host` (added as a child). Call AFTER the host is in the tree so its
## global_position (the home anchor) is valid.
static func attach(host: Node3D, p_home_radius: float = 60.0, p_speed: float = 1.2) -> SwimMover:
	var m: SwimMover = SwimMover.new()
	m.home_radius = p_home_radius
	m.swim_speed = p_speed
	host.add_child(m)
	m._host = host
	m._home = host.global_position
	return m


func _physics_process(delta: float) -> void:
	if _host == null or not is_instance_valid(_host):
		queue_free()
		return
	if MapContext.instance == null:
		return
	var player: Node3D = MapContext.instance.player
	if player != null and _host.global_position.distance_to(player.global_position) > active_range:
		return   # off-screen freeze
	_separate(delta)
	if _idle > 0.0:
		_idle -= delta
		return
	if not _has_target:
		_choose_target()
		return
	_step_toward(delta)


## Pushes the host away from any other aquatic body within separation_radius, then re-clamps it into the
## swim band so it never gets shoved out of the water or into the seabed. Runs only while active (the
## early off-screen freeze above skips distant schools).
func _separate(delta: float) -> void:
	var push: Vector3 = Vector3.ZERO
	for other: Node in get_tree().get_nodes_in_group(&"aquatic_body"):
		if other == _host or not (other is Node3D):
			continue
		var to: Vector3 = _host.global_position - (other as Node3D).global_position
		var d: float = to.length()
		if d > 0.001 and d < separation_radius:
			push += (to / d) * ((separation_radius - d) / separation_radius)
	if push == Vector3.ZERO:
		return
	var p: Vector3 = _host.global_position + push * separation_speed * delta
	var band: Vector2 = _swim_band(p.x, p.z)
	if band.x < band.y:
		p.y = clampf(p.y, band.x, band.y)
	_host.global_position = p


## Picks a new 3D wander target within the home territory, at a valid swim depth for that spot.
func _choose_target() -> void:
	var ang: float = randf() * TAU
	var dist: float = lerpf(step_min, step_max, randf())
	var cand: Vector2 = Vector2(_host.global_position.x, _host.global_position.z) + Vector2(cos(ang), sin(ang)) * dist
	var from_home: Vector2 = cand - Vector2(_home.x, _home.z)
	if from_home.length() > home_radius:
		cand = Vector2(_home.x, _home.z) + from_home.normalized() * home_radius
	var band: Vector2 = _swim_band(cand.x, cand.y)   # (min_y, max_y)
	if band.x >= band.y:
		_idle = 0.6   # not navigable here (too shallow / no water) — pause, then try elsewhere
		return
	_target = Vector3(cand.x, lerpf(band.x, band.y, randf()), cand.y)
	_has_target = true


## The valid vertical swim band (min_y, max_y) at (x, z): from clearance above the seabed to clearance
## below the still surface. Returns an inverted band (min > max) when there's no navigable water.
func _swim_band(x: float, z: float) -> Vector2:
	var surf: float = WaterSurface.base_level_at(x, z)
	if not WaterSurface.has_water(surf):
		return Vector2(1.0, 0.0)
	var terrain: TerrainGenerator = MapContext.instance.terrain if MapContext.instance else null
	var seabed: float = terrain.get_height_at(x, z) if terrain != null else surf - 100.0
	return Vector2(seabed + clearance, surf - clearance)


func _step_toward(delta: float) -> void:
	var to: Vector3 = _target - _host.global_position
	var d: float = to.length()
	if d < 1.0:
		_has_target = false
		_idle = randf_range(0.4, 1.8)
		return
	var dir: Vector3 = to / d
	_host.global_position += dir * swim_speed * delta
	# Turn smoothly to face travel (the GLB's facing offset is its model_yaw). Skip near-vertical dirs
	# where looking_at's up vector degenerates.
	if absf(dir.y) < 0.95:
		var look_at: Vector3 = _host.global_position + dir
		var desired: Transform3D = _host.global_transform.looking_at(look_at, Vector3.UP)
		_host.global_transform = _host.global_transform.interpolate_with(desired, clampf(turn_rate * delta, 0.0, 1.0))
