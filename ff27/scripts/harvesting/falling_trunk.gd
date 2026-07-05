## FallingTrunk — the RigidBody3D simulation that topples a felled tree/palm trunk. Per the tree-felling
## physics upgrade this is now a REAL rigid body (collisions + the engine solver) rather than the old scripted
## pendulum: the amount of trees felled at once is small, so the physics cost is well worth a core mechanic
## that feels fluid.
##
## It works as an INVISIBLE physics PROXY so the streamed harvestable node keeps owning the felled-log
## harvest model (HP metas, health bar, choppable-for-wood) exactly as before:
##   • begin() spawns a proxy RigidBody3D (a trunk-sized cylinder collider, no mesh) at the tree's base and
##     disables the visible node's own collider so only the proxy participates in physics.
##   • Each physics frame the visible tree node COPIES the proxy's pose (keeping its own scale + a palm's
##     world-flat crown), so the player sees the real tree fall.
##   • The proxy collides with the terrain, the player (a one-time bonk) and OTHER trees — a trunk crashing
##     across another wood tree CHOPS it (chain-fell), all through the solver's contacts instead of manual
##     sphere sweeps.
##   • On coming to rest it hands the felled log back to WorldHarvest.finish_topple. On the ground the node's
##     collider is re-enabled (a proper lying-down log) and the proxy is freed. Over water it keeps the proxy
##     as a kinematic float that rides the live swell and drifts out to sea.
##
## Attach via FallingTrunk.begin(node, …); it frees itself once the trunk has settled (or its chunk unloads,
## taking this sibling with it).
class_name FallingTrunk
extends RigidBody3D

# ── Topple (rigid-body fall) ───────────────────────────────────────────────────────────────────────
## Initial angular velocity (rad/s) given about the horizontal hinge axis to tip the upright trunk toward
## its fall direction; gravity + the ground contact at the base then pivot it over like a real felled tree.
const TOPPLE_KICK: float = 1.2
## ×project gravity — a touch heavier so a tall trunk whips down in ~1.5–2s instead of drifting.
const GRAVITY_SCALE: float = 1.5
## Trunk mass ≈ length × this, so a big palm carries the momentum to knock others down when it lands on them.
const MASS_PER_LENGTH: float = 6.0
## Proxy collider radius as a fraction of trunk length, clamped — a fat trunk for a tall palm, a thin one
## for a short tree.
const RADIUS_FRAC: float = 0.03
const RADIUS_MIN: float = 0.2
const RADIUS_MAX: float = 1.0
## Capsules in the HIGH-fidelity curve-following collider chain (palms only; see _add_curved_collider).
const CURVED_COLLIDER_SEGMENTS: int = 4
## Hard cap on the topple before it's force-settled, so a trunk that lands wedged can never spin forever.
const SETTLE_TIMEOUT: float = 8.0
## Once toppled past this tilt AND barely moving, it's treated as landed even if the solver hasn't slept it.
const REST_TILT_DOT: float = 0.35        # trunk up·world-up ≤ this ⇒ lying down enough
const REST_SPEED: float = 0.4            # linear+angular speed below which it's "stopped"

# ── Collision sweep (tree-on-tree damage + player bonk) ────────────────────────────────────────────
## Chop dealt to another tree the falling trunk crashes across (once per tree).
const FALL_TREE_CHOP: int = 5
## Harvestables within this horizontal distance of the trunk BASE are skipped — they're the trunk's own
## clustered-palm splits / stump, not a neighbour it's falling onto.
const CLUSTER_SKIP_DIST: float = 1.3

# ── Float (drift on water) ─────────────────────────────────────────────────────────────────────────
## How fast a floating log drifts along the fall direction (m/s) — a gentle "washed out to sea" glide.
const DRIFT_SPEED: float = 0.4
## How far the log sits below the water line (so it reads as half-submerged, not skating on top).
const FLOAT_SUBMERGE: float = 0.22
## Gentle roll about the log's long axis as it bobs.
const ROLL_FREQ: float = 1.4
const ROLL_AMP: float = 0.09

enum Phase { TOPPLING, FLOATING, RESTING, DONE }

var _node: Node3D = null                 # the visible harvestable tree that copies this proxy's pose
var _dir: Vector3 = Vector3.FORWARD      # horizontal fall direction (the trunk's lie direction)
var _axis: Vector3 = Vector3.RIGHT       # horizontal hinge axis (UP × dir)
var _start_q: Quaternion = Quaternion.IDENTITY
var _trunk_len: float = 4.0
var _is_palm: bool = false
var _node_layer: int = 0                 # the node's original collision layer, restored when it grounds

var _hit_trees: Dictionary = {}          # instance ids already chopped by this fall
var _player_hit: bool = false
var _age: float = 0.0
var _float_time: float = 0.0
var _rest_q: Quaternion = Quaternion.IDENTITY   # pose captured when it lands (for the float roll)
var _phase: int = Phase.TOPPLING


## Attaches a topple simulation to `node` and starts it. `dir`/`axis`/`start_q`/`trunk_len` come from
## WorldHarvest (the seeded fall direction, hinge axis, upright pose and world trunk length); `is_palm`
## keeps the frond crown world-flat during the fall.
static func begin(node: Node3D, dir: Vector3, axis: Vector3, start_q: Quaternion, trunk_len: float,
		is_palm: bool) -> void:
	var parent: Node = node.get_parent()
	if parent == null:
		return
	var ft: FallingTrunk = FallingTrunk.new()
	ft.name = "FallingTrunk"
	ft._node = node
	ft._dir = dir
	ft._axis = axis.normalized()
	ft._start_q = start_q
	ft._trunk_len = maxf(trunk_len, 0.5)
	ft._is_palm = is_palm
	# Disable the visible node's own collider so only the proxy drives the physics; remembered so a
	# grounded log gets a proper (now horizontal) collider back.
	ft._node_layer = node.collision_layer if node is CollisionObject3D else 0
	if node is CollisionObject3D:
		(node as CollisionObject3D).collision_layer = 0
	# Seat the proxy at the trunk base, upright (unit scale — the collider is already in world units). Set it
	# as a LOCAL transform before entering the tree, so it spawns exactly on the trunk without poking a
	# physics-server transform on an already-simulated body.
	var rot: Quaternion = node.global_transform.basis.get_rotation_quaternion()
	var world: Transform3D = Transform3D(Basis(rot), node.global_position)
	if parent is Node3D:
		ft.transform = (parent as Node3D).global_transform.affine_inverse() * world
	else:
		ft.transform = world
	parent.add_child(ft)


func _ready() -> void:
	var r: float = clampf(_trunk_len * RADIUS_FRAC, RADIUS_MIN, RADIUS_MAX)
	# Collider by the Tree Felling Physics tier (VideoSettings):
	#   LOW  — the palm trunk visually STRAIGHTENS to a perfect cylinder and falls with one straight
	#          capsule (Valheim-style; also every non-palm tree, which has no stored curve).
	#   HIGH — the palm keeps its curve and the proxy carries a chain of capsules sampled along it,
	#          so the bend shapes how the trunk tumbles and settles.
	if _is_palm and VideoSettings.felling_high():
		_add_curved_collider(r)
	else:
		if _is_palm:
			PalmMeshBuilder.straighten_for_fell(_node)
		_add_straight_collider(r)

	mass = maxf(_trunk_len * MASS_PER_LENGTH, 1.0)
	gravity_scale = GRAVITY_SCALE
	# Collide with the world (terrain, props, the player body) and the DAMAGEABLE layer (other trees), so it
	# lands on the ground, bonks the player and chops trees it crashes across.
	collision_layer = 1 << 0
	collision_mask = (1 << 0) | (1 << (WorldHarvest.DAMAGEABLE_LAYER - 1))
	contact_monitor = true
	max_contacts_reported = 12
	can_sleep = true

	# Tip toward the fall direction: +θ about axis (= UP × dir) rotates the trunk's up toward dir. The base
	# rests on the terrain, so gravity + that ground contact pivot the trunk over like a real felled tree.
	angular_velocity = _axis * TOPPLE_KICK

	body_entered.connect(_on_body_entered)


## A single CAPSULE running the whole trunk base→tip along local +Y. The rounded ends (vs the old
## flat cylinder rim) let BOTH ends settle onto the ground and stop the trunk catching an edge and
## spinning about its base. Origin at the base so the pose copy keeps the visible node's base
## pinned at the stump as it pivots.
func _add_straight_collider(r: float) -> void:
	var shape: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = r
	cap.height = maxf(_trunk_len, 2.0 * r)   # Godot requires height ≥ 2·radius (the two hemisphere caps)
	shape.shape = cap
	shape.position = Vector3(0.0, cap.height * 0.5, 0.0)
	add_child(shape)


## HIGH felling tier: a chain of capsules sampled along the palm's real curve (curve_point × the
## grown (r, h, r) trunk scale), matched per-segment to the tapering trunk radius. The proxy spawns
## at the node's base with the node's upright rotation and the node's root scale is 1 (palms carry
## their size on the Trunk child), so node-local curve points ARE proxy-local points.
func _add_curved_collider(fallback_r: float) -> void:
	var units: int = SceneAssetRegistry.growth_units_for(
			float(_node.get_meta(SceneAssetRegistry.GROWTH_MULT_META, 1.0)))
	var variant: int = int(_node.get_meta(PalmMeshBuilder.PALM_VARIANT_META, 0))
	var rs: float = PalmMeshBuilder.trunk_radius_for(units)
	for i in range(CURVED_COLLIDER_SEGMENTS):
		var t0: float = float(i) / float(CURVED_COLLIDER_SEGMENTS)
		var t1: float = float(i + 1) / float(CURVED_COLLIDER_SEGMENTS)
		var p0: Vector3 = PalmMeshBuilder.curve_point(variant, t0) * Vector3(rs, _trunk_len, rs)
		var p1: Vector3 = PalmMeshBuilder.curve_point(variant, t1) * Vector3(rs, _trunk_len, rs)
		var seg: Vector3 = p1 - p0
		var tmid: float = (t0 + t1) * 0.5
		var shape: CollisionShape3D = CollisionShape3D.new()
		var cap: CapsuleShape3D = CapsuleShape3D.new()
		cap.radius = clampf(lerpf(PalmMeshBuilder.TRUNK_BOTTOM_R, PalmMeshBuilder.TRUNK_TOP_R, tmid) * rs,
				RADIUS_MIN, maxf(fallback_r, RADIUS_MIN))
		cap.height = maxf(seg.length(), 2.0 * cap.radius)
		shape.shape = cap
		shape.transform = Transform3D(PalmMeshBuilder.segment_basis(seg), (p0 + p1) * 0.5)
		add_child(shape)


func _physics_process(delta: float) -> void:
	if _node == null or not is_instance_valid(_node):
		queue_free()
		return
	match _phase:
		Phase.TOPPLING:
			_tick_topple(delta)
		Phase.FLOATING:
			_tick_float(delta)
		Phase.RESTING:
			_tick_rest()
		_:
			queue_free()


## One topple step: drive the visible node onto the proxy's pose (keeping a palm's crown flat), then check
## whether it has come to rest.
func _tick_topple(delta: float) -> void:
	_age += delta
	_apply_pose_to_node()
	if _is_palm:
		PalmMeshBuilder.orient_head_flat(_node, _start_q)
	if _has_settled():
		_land()


## Copies the proxy's rotation + position onto the visible tree node, preserving the node's own scale.
func _apply_pose_to_node() -> void:
	var proxy_rot: Quaternion = global_transform.basis.get_rotation_quaternion()
	var b: Basis = Basis(proxy_rot).scaled(_node.scale)
	_node.global_transform = Transform3D(b, global_position)


## True once the trunk has tipped down far enough and (nearly) stopped, or the settle timeout has elapsed —
## belt-and-braces around the solver's own sleep so a wedged trunk still finalises.
func _has_settled() -> bool:
	if sleeping:
		return true
	if _age >= SETTLE_TIMEOUT:
		return true
	var up_dot: float = global_transform.basis.y.normalized().dot(Vector3.UP)
	var slow: bool = linear_velocity.length() + angular_velocity.length() < REST_SPEED
	return up_dot <= REST_TILT_DOT and slow


## A one-time player bonk and tree-on-tree chop, driven by the solver's contact reports as the trunk swings.
func _on_body_entered(body: Node) -> void:
	if _phase != Phase.TOPPLING:
		return
	if body is Node3D and (body as Node3D).is_in_group(&"player"):
		if not _player_hit:
			_player_hit = true
			PlayerVitals.damage(WorldHarvest.IMPACT_DAMAGE)
		return
	_try_chop_tree(body)


## Chops `col` if it's another standing/felled wood tree (not this trunk's own cluster, not already hit this
## fall). Reached through a solver contact rather than the old manual sweep.
func _try_chop_tree(col: Object) -> void:
	if col == null or col == _node or not is_instance_valid(col):
		return
	var id: int = col.get_instance_id()
	if _hit_trees.has(id) or not WorldHarvest.is_harvestable(col):
		return
	var node: Node3D = col as Node3D
	if StringName(node.get_meta(SceneAssetRegistry.HARVEST_KIND_META, &"")) != SceneAssetRegistry.HARVEST_WOOD:
		return
	# Skip the trunk's own clustered splits / stump sitting right at its base.
	var base: Vector3 = global_position
	var flat: Vector2 = Vector2(node.global_position.x - base.x, node.global_position.z - base.z)
	if flat.length() < CLUSTER_SKIP_DIST:
		return
	_hit_trees[id] = true
	WorldHarvest.chop(node, FALL_TREE_CHOP, _node)


## The trunk reached rest: finalise the felled log and either FLOAT (over water) or seat + retire the proxy.
func _land() -> void:
	_apply_pose_to_node()
	_rest_q = _node.quaternion
	var center: Vector3 = _node.global_position + _dir * (_trunk_len * 0.5)
	var floats: bool = WaterSurface.has_water(WaterSurface.base_level_at(center.x, center.z))
	WorldHarvest.finish_topple(_node, _dir, _trunk_len, _is_palm, not floats)
	if floats:
		# Ride the water as a kinematic float (set the mode BEFORE freezing) — the node keeps copying the
		# proxy. Its own collider stays off (it's drifting out to sea).
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		_phase = Phase.FLOATING
	elif _is_palm:
		# Grounded palm: split the trunk into pushable, choppable SEGMENT logs (Valheim-style) laid along the
		# fall line, and turn the crown into a gatherable frond bush. The original palm node — now redundant —
		# is removed (its felled state was already persisted by finish_topple). The proxy retires with it.
		var units: int = SceneAssetRegistry.growth_units_for(
				float(_node.get_meta(SceneAssetRegistry.GROWTH_MULT_META, 1.0)))
		var variant: int = int(_node.get_meta(PalmMeshBuilder.PALM_VARIANT_META, 0))
		var bend: float = PalmMeshBuilder.bend_for(variant)
		var radius: float = clampf(PalmMeshBuilder.TRUNK_BOTTOM_R * PalmMeshBuilder.trunk_radius_for(units),
				0.3, 1.2)
		WorldHarvest.spawn_felled_segments(_node.get_parent(), _node.global_position, _dir, _trunk_len,
				units, bend, radius)
		WorldHarvest.spawn_frond_bush(_node)
		_node.queue_free()
		_phase = Phase.DONE
		queue_free()
	else:
		# Grounded non-palm tree: KEEP the proxy alive as the felled log's body — a full-length pushable
		# rigid body the player bumps + shoves — instead of falling back to the node's short base collider.
		# The visible tree keeps copying the proxy (see _tick_rest); the node is moved to the damageable
		# layer ONLY so attacks still chop it (the proxy owns the world/player collision).
		if _node is CollisionObject3D:
			(_node as CollisionObject3D).collision_layer = 0
			(_node as CollisionObject3D).set_collision_layer_value(WorldHarvest.DAMAGEABLE_LAYER, true)
		# Rest as a gently-damped, pushable dynamic body; stop chopping neighbours now the fall is over.
		collision_mask = 1 << 0
		angular_damp = 2.0
		linear_damp = 0.8
		add_to_group(WorldHarvest.PUSHABLE_LOG_GROUP)
		_phase = Phase.RESTING


## One float step: drift along the fall direction, ride the live (bobbing) water surface, roll gently, and
## drive the node onto the result. Settles on the ground + retires if it drifts back onto dry land.
func _tick_float(delta: float) -> void:
	_float_time += delta
	var pos: Vector3 = global_position + _dir * DRIFT_SPEED * delta
	var lvl: float = WaterSurface.level_at(pos.x, pos.z)
	if not WaterSurface.has_water(lvl):
		global_position = pos
		_apply_pose_to_node()
		WorldHarvest.seat_fallen_trunk(_node, _dir, _trunk_len)
		if _node is CollisionObject3D:
			(_node as CollisionObject3D).collision_layer = _node_layer
		_phase = Phase.DONE
		queue_free()
		return
	pos.y = lvl - FLOAT_SUBMERGE
	global_transform = Transform3D(Basis(Quaternion(_dir, sin(_float_time * ROLL_FREQ) * ROLL_AMP) * _rest_q), pos)
	_apply_pose_to_node()


## Resting (grounded non-palm): drive the visible tree onto the pushable proxy each frame, so shoving the
## log moves the tree with it. Retires automatically once the node is chopped away (the node-validity guard
## at the top of _physics_process frees this proxy when its tree is gone).
func _tick_rest() -> void:
	_apply_pose_to_node()
