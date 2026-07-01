## FallingTrunk — the kinematic simulation that topples a felled tree/palm trunk, replacing the old fixed
## Tween in WorldHarvest. It follows the codebase's no-RigidBody pattern (like PalmFallingCoconut's manual
## integrator and the boat's WaterSurface ride): a lightweight component attached to the trunk that drives
## it each physics frame.
##
## Lifecycle:
##   TOPPLING — the trunk hinges about its base under GRAVITY-like angular acceleration (a real tree leans,
##              then whips down), instead of a constant-time eased tween. Each frame the trunk's swept body
##              is sampled against the DAMAGEABLE layer, so any OTHER tree it falls across is chopped, and a
##              player caught under the arc is bonked once.
##   land     — on reaching the rest angle it asks WorldHarvest to finalise the felled log (FELLED meta,
##              coconuts, palm crown collider). If it came to rest OVER WATER it FLOATS; otherwise it seats
##              on the terrain and the component retires.
##   FLOATING — the log rides the live water surface (bobbing with the swell) and drifts slowly in the fall
##              direction, so a trunk felled into the sea floats away. It settles + retires if it drifts
##              back onto dry ground.
##
## Attach via FallingTrunk.begin(trunk, …); it frees itself once the trunk has settled (or the chunk
## unloads the trunk, taking this child with it).
class_name FallingTrunk
extends Node

# ── Topple (pendulum about the base) ──────────────────────────────────────────────────────────────
## Peak angular acceleration (rad/s², reached as the trunk nears horizontal). Tuned for a ~1.5–2s fall
## that starts as a slow lean and accelerates into the ground — the Valheim feel the old tween chased.
const TOPPLE_ACCEL: float = 3.4
## A small initial lean so the cut trunk begins to tip (sin(0) would otherwise stall it upright).
const START_LEAN: float = 0.05
## Cap so a very tall trunk can't spin unrealistically fast.
const MAX_ANG_VEL: float = 4.5

# ── Collision sweep (tree-on-tree damage + player bonk) ───────────────────────────────────────────
## Chop dealt to another tree the falling trunk sweeps across (once per tree).
const FALL_TREE_CHOP: int = 5
## The sweep places one overlap sphere per ~this many trunk-units (a tall palm ≈ 39u gets many; a short
## tree a few), clamped to [MIN, MAX], so long and short trunks both get gap-free coverage.
const SWEEP_SPACING: float = 2.5
const SWEEP_SAMPLES_MIN: int = 4
const SWEEP_SAMPLES_MAX: int = 20
const SWEEP_RADIUS: float = 0.6
## Harvestables within this horizontal distance of the trunk BASE are skipped — they're the trunk's own
## clustered-palm splits / stump, not a neighbour it's falling onto.
const CLUSTER_SKIP_DIST: float = 1.3

# ── Float (drift on water) ────────────────────────────────────────────────────────────────────────
## How fast a floating log drifts along the fall direction (m/s) — a gentle "washed out to sea" glide.
const DRIFT_SPEED: float = 0.4
## How far the log sits below the water line (so it reads as half-submerged, not skating on top).
const FLOAT_SUBMERGE: float = 0.22
## How quickly the log eases to the water line (per-second lerp) — smooths the drop when a trunk topples
## off a beach into the sea instead of snapping down.
const FLOAT_SETTLE: float = 3.0
## Gentle roll about the log's long axis as it bobs.
const ROLL_FREQ: float = 1.4
const ROLL_AMP: float = 0.09

enum Phase { TOPPLING, FLOATING, DONE }

var _trunk: Node3D = null
var _dir: Vector3 = Vector3.FORWARD      # horizontal fall direction (the trunk's lie direction)
var _axis: Vector3 = Vector3.RIGHT       # horizontal hinge axis (UP × dir)
var _start_q: Quaternion = Quaternion.IDENTITY
var _trunk_len: float = 4.0
var _is_palm: bool = false

var _target_angle: float = 0.0           # rest tilt (WorldHarvest.FALL_ANGLE_DEG)
var _theta: float = 0.0                  # current tilt from upright
var _ang_vel: float = 0.0
var _rest_q: Quaternion = Quaternion.IDENTITY   # pose captured when it lands (for the float roll)

var _hit_trees: Dictionary = {}          # instance ids already chopped by this fall
var _player_hit: bool = false
var _float_time: float = 0.0
var _phase: int = Phase.TOPPLING


## Attaches a topple simulation to `trunk` and starts it. `dir`/`axis`/`start_q`/`trunk_len` come from
## WorldHarvest (the seeded fall direction, hinge axis, upright pose and world trunk length); `is_palm`
## keeps the frond crown world-flat during the fall.
static func begin(trunk: Node3D, dir: Vector3, axis: Vector3, start_q: Quaternion, trunk_len: float,
		is_palm: bool) -> void:
	var ft: FallingTrunk = FallingTrunk.new()
	ft.name = "FallingTrunk"
	ft._trunk = trunk
	ft._dir = dir
	ft._axis = axis
	ft._start_q = start_q
	ft._trunk_len = maxf(trunk_len, 0.5)
	ft._is_palm = is_palm
	ft._target_angle = deg_to_rad(WorldHarvest.FALL_ANGLE_DEG)
	trunk.add_child(ft)


func _physics_process(delta: float) -> void:
	if _trunk == null or not is_instance_valid(_trunk):
		queue_free()
		return
	match _phase:
		Phase.TOPPLING:
			_tick_topple(delta)
		Phase.FLOATING:
			_tick_float(delta)
		_:
			queue_free()


## One topple step: accelerate the hinge under (pendulum) gravity, rotate the trunk about its base, keep a
## palm's crown flat, and sweep for trees/player in the arc. Lands on reaching the rest angle.
func _tick_topple(delta: float) -> void:
	var accel: float = TOPPLE_ACCEL * sin(_theta + START_LEAN)
	_ang_vel = minf(_ang_vel + accel * delta, MAX_ANG_VEL)
	_theta += _ang_vel * delta
	var landed: bool = _theta >= _target_angle
	if landed:
		_theta = _target_angle
	_trunk.quaternion = Quaternion(_axis, _theta) * _start_q
	if _is_palm:
		PalmMeshBuilder.orient_head_flat(_trunk, _start_q)
	_sweep_impacts()
	if landed:
		_land()


## Samples spheres along the trunk (base→tip) against the DAMAGEABLE layer: chops each OTHER wood tree it
## overlaps (once), and bonks the player once if they're under the trunk.
func _sweep_impacts() -> void:
	var space: PhysicsDirectSpaceState3D = _trunk.get_world_3d().direct_space_state
	if space == null:
		return
	var base: Vector3 = _trunk.global_position
	var up: Vector3 = _trunk.global_transform.basis.y.normalized()
	# Player bonk (continuous, one-time): distance from the player to the trunk segment.
	if not _player_hit:
		var player: Node = get_tree().get_first_node_in_group(&"player")
		if player is Node3D:
			var d: float = _dist_point_segment(player.global_position, base, base + up * _trunk_len)
			if d <= WorldHarvest.IMPACT_RADIUS:
				_player_hit = true
				PlayerVitals.damage(WorldHarvest.IMPACT_DAMAGE)
	# Tree-on-tree chop: sphere-overlap the DAMAGEABLE layer at samples along the trunk.
	var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	var sph: SphereShape3D = SphereShape3D.new()
	sph.radius = SWEEP_RADIUS
	params.shape = sph
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.collision_mask = 1 << (WorldHarvest.DAMAGEABLE_LAYER - 1)
	var samples: int = clampi(roundi(_trunk_len / SWEEP_SPACING), SWEEP_SAMPLES_MIN, SWEEP_SAMPLES_MAX)
	for k in range(1, samples + 1):
		var t: float = float(k) / float(samples)
		params.transform = Transform3D(Basis(), base + up * (_trunk_len * t))
		for hit: Dictionary in space.intersect_shape(params, 8):
			_try_chop_tree(hit.get("collider"), base)


## Chops `col` if it's another standing/felled wood tree (not this trunk, not its own cluster, not already
## hit this fall).
func _try_chop_tree(col: Object, base: Vector3) -> void:
	if col == null or col == _trunk or not is_instance_valid(col):
		return
	var id: int = col.get_instance_id()
	if _hit_trees.has(id) or not WorldHarvest.is_harvestable(col):
		return
	var node: Node3D = col as Node3D
	if StringName(node.get_meta(SceneAssetRegistry.HARVEST_KIND_META, &"")) != SceneAssetRegistry.HARVEST_WOOD:
		return
	# Skip the trunk's own clustered splits / stump sitting right at its base.
	var flat: Vector2 = Vector2(node.global_position.x - base.x, node.global_position.z - base.z)
	if flat.length() < CLUSTER_SKIP_DIST:
		return
	_hit_trees[id] = true
	WorldHarvest.chop(node, FALL_TREE_CHOP, _trunk)


## The trunk reached its rest angle: finalise the felled log and either FLOAT (over water) or seat + retire.
func _land() -> void:
	_rest_q = _trunk.quaternion
	var center: Vector3 = _trunk.global_position + _dir * (_trunk_len * 0.5)
	var floats: bool = WaterSurface.has_water(WaterSurface.base_level_at(center.x, center.z))
	WorldHarvest.finish_topple(_trunk, _dir, _trunk_len, _is_palm, not floats)
	if floats:
		_phase = Phase.FLOATING
	else:
		_phase = Phase.DONE
		queue_free()


## One float step: drift along the fall direction, ride the live (bobbing) water surface, and roll gently.
## Settles on the ground + retires if it drifts back onto dry land.
func _tick_float(delta: float) -> void:
	_float_time += delta
	var pos: Vector3 = _trunk.global_position + _dir * DRIFT_SPEED * delta
	var lvl: float = WaterSurface.level_at(pos.x, pos.z)
	if not WaterSurface.has_water(lvl):
		_trunk.global_position = pos
		WorldHarvest.seat_fallen_trunk(_trunk, _dir, _trunk_len)
		_phase = Phase.DONE
		queue_free()
		return
	pos.y = lerpf(pos.y, lvl - FLOAT_SUBMERGE, clampf(FLOAT_SETTLE * delta, 0.0, 1.0))
	_trunk.global_position = pos
	_trunk.quaternion = Quaternion(_dir, sin(_float_time * ROLL_FREQ) * ROLL_AMP) * _rest_q


## Shortest distance from point `p` to the segment a→b, in 3D.
static func _dist_point_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab: Vector3 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)
