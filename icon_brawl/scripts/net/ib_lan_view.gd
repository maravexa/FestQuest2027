extends RefCounted
## Host snapshots carry scene presentation only. The guest never steps fighter
## physics, projectiles, combat, stock adjudication or the round timer.

const GROUNDED := 1
const CROUCHED := 2
const SHIELD := 4
const FROZEN := 8
const GRABBED := 16
const HOLDING := 32
const STATE_SIZE := 11
const SpellVisual = preload("res://icon_brawl/scripts/render/ib_spell_visual.gd")
const FIELD_LIMIT := 12
const PROJECTILE_LIMIT := 16

var _targets: Array = []
var _shot_nodes: Dictionary = {}
var _field_nodes: Dictionary = {}
var _caught_up := false


func capture(match_view: Control) -> Array:
	var states: Array = []
	for fighter: IBFighter in match_view._fighters:
		var flags := 0
		if fighter.is_on_floor(): flags |= GROUNDED
		if fighter._crouching: flags |= CROUCHED
		if fighter._shield_active: flags |= SHIELD
		if fighter.is_frozen(): flags |= FROZEN
		match fighter.grab_status():
			1: flags |= GRABBED
			2: flags |= HOLDING
		var charge := -1.0 if fighter._charge_visual == null else fighter.charge_ratio()
		var taunt := fighter._taunt_label.text if fighter._taunt_time > 0.0 else ""
		states.append([fighter.global_position, fighter.velocity, fighter._facing, flags,
			fighter.damage_model.damage_percent, fighter._meter, fighter._shield.current_shield,
			fighter._combo_count, [fighter.net_pose_sequence, fighter.net_pose, fighter.net_pose_duration, charge,
				fighter._charge_dir, taunt, fighter._model.rotation.y if fighter._model != null else fighter._target_yaw],
			match_view._stocks[states.size()], fighter.special.visual_state()])
	var shots: Array = []
	for reference: WeakRef in match_view._projectiles:
		var shot: Node = reference.get_ref()
		if is_instance_valid(shot) and not shot.is_queued_for_deletion():
			shots.append([shot.network_id, shot.global_position, shot.hitbox.element, shot.hitbox.radius])
	var fields: Array = []
	for field in match_view.spell_fields:
		if is_instance_valid(field) and not field.is_queued_for_deletion():
			fields.append([field.network_id, field.shape, field.global_position, field.radius, field.combat.element])
	return [match_view._seconds_left, states, shots, fields]


func apply(match_view: Control, snapshot: Array, final: bool) -> void:
	if not _valid_snapshot(snapshot, match_view._fighters.size()):
		return
	match_view._seconds_left = clampf(snapshot[0], 0.0, 180.0)
	_targets = snapshot[1]
	for i: int in _targets.size():
		var fighter: IBFighter = match_view._fighters[i]
		var sample: Array = _targets[i]
		var pose: Array = sample[8]
		var flags: int = sample[3]
		if final or not _caught_up or match_view._stocks[i] != sample[9]:
			fighter.global_position = sample[0]
		match_view._stocks[i] = sample[9]
		fighter.visible = sample[9] > 0
		fighter.net_grab_status = 1 if (flags & GRABBED) else (2 if (flags & HOLDING) else 0)
		fighter.velocity = sample[1]
		fighter._set_facing(sample[2])
		fighter._set_crouch(bool(flags & CROUCHED))
		fighter._shield_active = bool(flags & SHIELD)
		fighter._shield.set_raised(fighter._shield_active)
		fighter.damage_model.damage_percent = sample[4]
		fighter._meter = sample[5]
		fighter._shield.current_shield = sample[6]
		fighter._shield.tick(0.0)
		fighter._combo_count = sample[7]
		if fighter.net_pose_sequence != pose[0]:
			fighter.net_pose_sequence = pose[0]
			fighter.present_pose(pose[1], clampf(pose[2], 0.02, 10.0))
		fighter._set_model_frozen(bool(flags & FROZEN))
		fighter.special.sync_auras(fighter, sample[10])
		if pose[3] >= 0.0:
			fighter._charge_dir = pose[4]
			fighter._swing_grounded = bool(flags & GROUNDED)
			fighter._set_charge_visual(pose[3])
		else:
			fighter._clear_charge_visual()
		if pose[5] in IBFighter.TAUNT_NAMES and not str(pose[5]).is_empty():
			fighter._show_taunt(IBFighter.TAUNT_NAMES.find(pose[5]), false)
		elif fighter._taunt_label != null:
			fighter._taunt_label.hide()
	_apply_shots(match_view, snapshot[2])
	_apply_fields(match_view, snapshot[3])
	_caught_up = true


func animate(match_view: Control, delta: float) -> void:
	if _targets.is_empty():
		return
	var blend := 1.0 - exp(-32.0 * delta)
	for i: int in _targets.size():
		var fighter: IBFighter = match_view._fighters[i]
		var sample: Array = _targets[i]
		fighter.global_position = fighter.global_position.lerp(sample[0], blend)
		if fighter._model != null:
			fighter._model.rotation.y = lerp_angle(fighter._model.rotation.y, sample[8][6], blend)
		if fighter._animator != null and not (sample[3] & FROZEN):
			fighter.drive_pose(bool(sample[3] & GROUNDED), delta)
		fighter.special.animate_auras(delta)
	for node: MeshInstance3D in _shot_nodes.values():
		node.global_position = node.global_position.lerp(node.get_meta("target"), blend)


func _apply_shots(match_view: Control, shots: Array) -> void:
	var remaining: Dictionary = {}
	for shot: Array in shots:
		var id: int = shot[0]
		var node: MeshInstance3D = _shot_nodes.get(id)
		if node == null:
			node = ProjectileFx3D.build_core_mesh(shot[2], ProjectileShape.Kind.BALL, IBFighter._shot_diameter(shot[3]))
			match_view._vp.add_child(node)
			node.global_position = shot[1]
		node.set_meta("target", shot[1])
		remaining[id] = node
	for id: int in _shot_nodes:
		if not remaining.has(id):
			_shot_nodes[id].queue_free()
	_shot_nodes = remaining


func _apply_fields(match_view: Control, fields: Array) -> void:
	var present: Dictionary = {}
	for field: Array in fields:
		var id: int = field[0]
		var node: Node3D = _field_nodes.get(id)
		if node == null:
			node = SpellVisual.build(field[1], field[4])
			match_view._vp.add_child(node)
			node.scale = Vector3.ONE * float(field[3])
		node.global_position = field[2]
		present[id] = node
	for id: int in _field_nodes.keys():
		if not present.has(id):
			_field_nodes[id].queue_free()
	_field_nodes = present


func _valid_snapshot(snapshot: Array, count: int) -> bool:
	if snapshot.size() != 4 or not snapshot[0] is float or not is_finite(snapshot[0]):
		return false
	if not snapshot[1] is Array or snapshot[1].size() != count or not snapshot[2] is Array or snapshot[2].size() > PROJECTILE_LIMIT:
		return false
	if not snapshot[3] is Array or snapshot[3].size() > FIELD_LIMIT:
		return false
	for sample: Variant in snapshot[1]:
		if not sample is Array or sample.size() != STATE_SIZE:
			return false
		if not sample[0] is Vector3 or not sample[0].is_finite() or not sample[1] is Vector3 or not sample[1].is_finite():
			return false
		if sample[2] not in [-1, 1] or not sample[3] is int or sample[3] < 0 or sample[3] > 63:
			return false
		if not _finite_range(sample[4], 0.0, 1.0e8) or not _finite_range(sample[5], 0.0, 100.0) or not _finite_range(sample[6], 0.0, 1000.0):
			return false
		if not sample[7] is int or not sample[9] is int or sample[9] < 0 or sample[9] > 5:
			return false
		var pose: Variant = sample[8]
		if not pose is Array or pose.size() != 7 or not pose[0] is int or not pose[1] is StringName or not _finite_range(pose[2], -1.0, 30.0):
			return false
		if not _finite_range(pose[3], -1.0, 1.0) or not pose[4] is int or pose[4] < 0 or pose[4] > IBFighter.AttackDir.NEUTRAL or not pose[5] is String:
			return false
		if not _finite_range(pose[6], -TAU * 4.0, TAU * 4.0):
			return false
		var state: Variant = sample[10]
		if not state is Array or state.size() != 3 or not state[0] is int or state[0] < 0 or state[0] > 3:
			return false
		if not _finite_range(state[1], 0.0, 1.0) or not state[2] is int or state[2] < 0 or state[2] > 15:
			return false
	for shot: Variant in snapshot[2]:
		if not shot is Array or shot.size() != 4 or not shot[0] is int or not shot[1] is Vector3 or not shot[1].is_finite():
			return false
		if not shot[2] is int or shot[2] < 0 or shot[2] > 10 or not _finite_range(shot[3], 0.01, 2.0):
			return false
	for field: Variant in snapshot[3]:
		if not field is Array or field.size() != 5 or not field[0] is int or field[0] <= 0 or not field[1] is int:
			return false
		if field[1] < 0 or field[1] > SpellVisual.DIVE or not field[2] is Vector3 or not field[2].is_finite():
			return false
		if not _finite_range(field[3], 0.01, 5.0) or not field[4] is int or field[4] < 0 or field[4] > 10:
			return false
	return true


static func _finite_range(value: Variant, low: float, high: float) -> bool:
	return value is float and is_finite(value) and value >= low and value <= high
