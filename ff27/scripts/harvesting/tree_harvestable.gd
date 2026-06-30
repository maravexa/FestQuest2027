## TreeHarvestable — a tree that must be FELLED before it can be harvested, then trimmed of its
## branches, then chopped into logs, layered on top of the generic HarvestableStructure loop:
##
##   STANDING ──[E] fell_tree()──▶ FELLED ──harvest branches──▶ harvest logs ──▶ DEPLETED (stump)
##
## Felling is a pure Tween of the whole node's rotation (no rigidbody, per the design). On impact
## a deterministic 40–60% of the branches on the falling side snap off and drop immediately. The
## rest are trimmed by hand; once gone, the trunk segments become loggable; when all are removed a
## stump is left behind.
##
## Determinism: the fall direction and break set are seeded from the structure seed, so a felled
## tree reloads into the exact same pose and the exact same broken branches — `set` via
## `_apply_loaded_tree_state` snaps the pose WITHOUT replaying the tween.
class_name TreeHarvestable
extends HarvestableStructure

enum TreeState { STANDING, FELLED, DEPLETED }

## Longer, harder-eased fall than the old 0.8 s QUAD snap — a slow lean accelerating into the ground
## (Valheim feel), matching WorldHarvest's scattered-tree topple.
const FALL_TIME: float = 2.2
const FALL_ANGLE_DEG: float = 84.0
## Seed salts keep the fall direction and break-set independent of (and reproducible from) the
## structure seed.
const FALL_SALT: int = 0x00FE11
const BREAK_SALT: int = 0x00B43A
## A branch counts as "facing the impact" when its outward side aligns with the fall direction.
const IMPACT_DOT: float = 0.3

## Upright rotation captured at spawn, so STANDING/DEPLETED restore the authored pose (not bare
## identity) and the fall is applied relative to it.
var _upright_quat: Quaternion = Quaternion.IDENTITY
## Set when combat damage fells a STANDING tree: once the fall tween lands (_on_felled), strip all
## pieces at once so an attack-fell yields the whole tree's wood (vs the per-[E] piece harvest).
var _strip_after_fell: bool = false


func _ready() -> void:
	profiler_group = ProfilerGroups.VEGETATION
	_upright_quat = quaternion
	super._ready()


# ── Generation ─────────────────────────────────────────────────────────────────

func _generate_pieces(rng: RandomNumberGenerator, stage: int) -> Array[HarvestPieceData]:
	var pieces: Array[HarvestPieceData] = []
	var seg_height: float = 0.8
	# Trunk first so the LOD silhouette (pieces[0]) reads as a trunk.
	var log_count: int = clampi(2 + int(stage / 2.0), 2, 5)
	for i: int in log_count:
		var seg: HarvestPieceData = HarvestPieceData.new()
		seg.kind = HarvestPieceData.Kind.TRUNK_SEGMENT
		seg.local_position = Vector3(0.0, 0.4 + float(i) * seg_height, 0.0)
		seg.local_scale = Vector3.ONE * rng.randf_range(0.95, 1.08)
		seg.resource_type = ResourceType.Type.LOG
		seg.amount = 1
		seg.order = i  # lower segments first among logs (top-down handled in _pick_next_piece)
		pieces.append(seg)
	# Branches ring the upper trunk, each pointing outward (its `side`) for the impact test.
	var branch_count: int = clampi(2 + stage, 2, 8)
	var canopy_base: float = 0.4 + float(log_count) * seg_height * 0.5
	for j: int in branch_count:
		var b: HarvestPieceData = HarvestPieceData.new()
		b.kind = HarvestPieceData.Kind.BRANCH
		var ang: float = TAU * float(j) / float(branch_count) + rng.randf_range(-0.3, 0.3)
		var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		var height: float = canopy_base + rng.randf_range(0.0, float(log_count) * seg_height * 0.5)
		b.local_position = dir * 0.25 + Vector3(0.0, height, 0.0)
		# Yaw to face outward, then tilt the cylinder up-and-out.
		b.local_rotation = Vector3(0.0, -ang, deg_to_rad(rng.randf_range(55.0, 75.0)))
		b.local_scale = Vector3.ONE * rng.randf_range(0.85, 1.2)
		b.side = dir
		b.resource_type = ResourceType.Type.STICK
		b.amount = 1
		b.order = 100 + j  # any branch outranks any log
		pieces.append(b)
	return pieces


# ── Interaction / phases ────────────────────────────────────────────────────

func _on_interact() -> void:
	if data.tree_state == TreeState.STANDING:
		fell_tree()
	else:
		harvest()


## Trees can only be trimmed/chopped once felled.
func _can_harvest_now() -> bool:
	return data.tree_state != TreeState.STANDING


## Branches before logs; among logs, take the top segment first so the trunk shortens from the tip.
func _pick_next_piece() -> int:
	var best: int = -1
	var best_order: int = -2147483648
	for i: int in data.pieces.size():
		var p: HarvestPieceData = data.pieces[i]
		if p.harvested or p.kind != HarvestPieceData.Kind.BRANCH:
			continue
		if p.order > best_order:
			best_order = p.order
			best = i
	if best != -1:
		return best
	# No branches left → take the highest (top) trunk segment.
	var best_y: float = -1.0e20
	for i: int in data.pieces.size():
		var p: HarvestPieceData = data.pieces[i]
		if p.harvested or p.kind != HarvestPieceData.Kind.TRUNK_SEGMENT:
			continue
		if p.local_position.y > best_y:
			best_y = p.local_position.y
			best = i
	return best


func is_depleted() -> bool:
	return get_remaining_pieces() == 0 and data.tree_state != TreeState.STANDING


func _on_depleted() -> void:
	# Leave an upright stump instead of removing the node, so the spot reads as harvested-out.
	data.tree_state = TreeState.DEPLETED
	quaternion = _upright_quat
	interaction_enabled = false
	if prompt_label:
		prompt_label.visible = false
	_spawn_stump()


func _build_prompt() -> String:
	match data.tree_state:
		TreeState.STANDING:
			return "[E] Fell Tree"
		TreeState.FELLED:
			if _branches_left() > 0:
				return "[E] Trim Branch (%d left)" % _branches_left()
			return "[E] Chop Log (%d left)" % _logs_left()
		_:
			return ""


# ── Felling ─────────────────────────────────────────────────────────────────

## Tips the whole tree over toward a seeded direction using a Tween (no physics), then resolves
## the impact (state → FELLED + branch break) on completion.
func fell_tree() -> void:
	if data.tree_state != TreeState.STANDING:
		return
	interaction_enabled = false
	if prompt_label:
		prompt_label.visible = false
	var start_q: Quaternion = quaternion
	var target_q: Quaternion = _fallen_quat()
	var tween: Tween = create_tween()
	tween.tween_method(_apply_fall_rotation.bind(start_q, target_q), 0.0, 1.0, FALL_TIME) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tween.tween_callback(_on_felled)


func _apply_fall_rotation(t: float, start_q: Quaternion, target_q: Quaternion) -> void:
	quaternion = start_q.slerp(target_q, t)


func _on_felled() -> void:
	data.tree_state = TreeState.FELLED
	interaction_enabled = true
	_break_impact_branches()
	_refresh_lod()
	_refresh_prompt()
	_request_auto_save()
	# Combat fell: the tree was chopped down by an attack — strip all its wood now that it has landed.
	if _strip_after_fell:
		_strip_after_fell = false
		_harvest_all()


# ── Combat harvest (attack to chop) ──────────────────────────────────────────

## Trees are tougher than bushes and their pieces only harvest once felled, so a combat kill FELLS
## first (the tween) and strips the wood on landing (see _on_felled). An already-felled tree just
## strips immediately.
func _combat_destroy() -> void:
	if data.tree_state == TreeState.STANDING:
		_strip_after_fell = true
		fell_tree()
	else:
		_harvest_all()


func _combat_base_hp() -> int:
	return 8


func _combat_bar_height() -> float:
	return 4.5


## Snaps off a deterministic 40–60% of the branches on the falling side, dropping them at once.
func _break_impact_branches() -> void:
	var fall_dir: Vector3 = _fall_direction()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = structure_seed ^ BREAK_SALT
	var impact: Array[int] = []
	for i: int in data.pieces.size():
		var p: HarvestPieceData = data.pieces[i]
		if p.harvested or p.kind != HarvestPieceData.Kind.BRANCH:
			continue
		if p.side.dot(fall_dir) > IMPACT_DOT:
			impact.append(i)
	_shuffle(impact, rng)
	var remove_n: int = int(round(float(impact.size()) * rng.randf_range(0.4, 0.6)))
	for k: int in remove_n:
		var idx: int = impact[k]
		data.pieces[idx].harvested = true
		_hide_piece(idx)
		_drop_piece(data.pieces[idx])


# ── Loaded-state restore ─────────────────────────────────────────────────────

## Snap the pose to match a loaded state WITHOUT animating (a load must never replay the fall).
func _apply_loaded_tree_state(state: int) -> void:
	match state:
		TreeState.FELLED:
			quaternion = _fallen_quat()
		_:  # STANDING or DEPLETED → upright (DEPLETED's stump stands up)
			quaternion = _upright_quat


# ── Helpers ──────────────────────────────────────────────────────────────────

func _fallen_quat() -> Quaternion:
	return Quaternion(_fall_axis(), deg_to_rad(FALL_ANGLE_DEG)) * _upright_quat


## Deterministic fall direction, reproducible on load.
func _fall_direction() -> Vector3:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = structure_seed ^ FALL_SALT
	var a: float = r.randf() * TAU
	return Vector3(cos(a), 0.0, sin(a))


## Horizontal axis to rotate about so the trunk tips toward the fall direction.
func _fall_axis() -> Vector3:
	var axis: Vector3 = Vector3.UP.cross(_fall_direction())
	if axis.length() < 0.01:
		return Vector3.RIGHT
	return axis.normalized()


func _branches_left() -> int:
	return _count_kind(HarvestPieceData.Kind.BRANCH)


func _logs_left() -> int:
	return _count_kind(HarvestPieceData.Kind.TRUNK_SEGMENT)


func _count_kind(kind: HarvestPieceData.Kind) -> int:
	var n: int = 0
	for p: HarvestPieceData in data.pieces:
		if not p.harvested and p.kind == kind:
			n += 1
	return n


func _shuffle(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _spawn_stump() -> void:
	if has_node("Stump"):
		return
	var stump: MeshInstance3D = MeshInstance3D.new()
	stump.name = "Stump"
	var m: CylinderMesh = CylinderMesh.new()
	m.radial_segments = 10
	m.rings = 0
	m.top_radius = 0.30
	m.bottom_radius = 0.34
	m.height = 0.4
	stump.mesh = m
	var key: HarvestPieceData = HarvestPieceData.new()
	key.resource_type = ResourceType.Type.LOG
	stump.material_override = HarvestMeshLibrary.material_for(key)
	stump.position = Vector3(0.0, 0.2, 0.0)
	add_child(stump)
