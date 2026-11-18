extends RefCounted
## A paired grab owned by the authority. The resolver reads both sampled inputs
## after movement so the defender's last escape press can beat a simultaneous throw.

const MAX_HOLD := 1.20
const PUMMEL_GAP := 0.22
const PUMMEL_LIMIT := 3
const ESCAPE_GAP := 0.085
const ESCAPE_EDGES := 4
const RELEASE_GRACE := 0.40
const GRIP_SPACING := 0.92

var holder: IBFighter
var victim: IBFighter
var age := 0.0
var _offset: Vector3
var _pummels := 0
var _pummel_gap := 0.0
var _escape_gap := 0.0
var _escape_edges := 0
var _throw_armed := false


func _init(grabber: IBFighter, target: IBFighter) -> void:
	holder = grabber
	victim = target
	holder.add_collision_exception_with(victim)
	victim.add_collision_exception_with(holder)
	var front := holder.global_position + Vector3(holder._facing * GRIP_SPACING, 0.0, 0.0)
	if absf(front.y - victim.global_position.y) <= 0.40:
		_place_victim(front)
	_offset = victim.global_position - holder.global_position
	_throw_armed = _neutral(holder.input)


func place_behind() -> void:
	# Keep stage collision active while moving the victim through the thrower.
	var back := holder.global_position + Vector3(-holder._facing * GRIP_SPACING, 0.0, 0.0)
	_place_victim(back)


func _place_victim(destination: Vector3) -> void:
	var travel := destination - victim.global_position
	if travel.is_zero_approx() or not PhysicsServer3D.body_get_space(victim.get_rid()).is_valid():
		return
	if not victim.test_move(victim.global_transform, travel):
		victim.global_position = destination


func follow() -> void:
	if not is_instance_valid(victim):
		holder._end_grab()
		return
	var move := holder.global_position + _offset - victim.global_position
	if move.length_squared() > 0.00001:
		if victim.test_move(victim.global_transform, move):
			holder._end_grab()
			return
		victim.global_position += move
	victim.velocity = Vector3.ZERO


func tick(delta: float) -> void:
	if not is_instance_valid(victim) or victim._ko_pending or holder._ko_pending:
		holder._end_grab()
		return
	if holder.is_frozen() or victim.is_frozen():
		return
	age += delta
	var was_pummeling := _pummel_gap > 0.0
	_pummel_gap = maxf(0.0, _pummel_gap - delta)
	_escape_gap = maxf(0.0, _escape_gap - delta)
	var escape: IBPlayerInput = victim.input
	if _escape_gap <= 0.0 and _escape_pressed(escape):
		_escape_gap = ESCAPE_GAP
		_escape_edges += 1
	if _escape_edges >= ESCAPE_EDGES or age >= MAX_HOLD:
		holder.release_grab()
		return

	if was_pummeling and _pummel_gap <= 0.0:
		holder.show_grip_pose(MAX_HOLD - age)
	var intent: IBPlayerInput = holder.input
	if holder.is_human_controlled():
		if holder.local_input_suspended or (holder.remote_controlled and intent.inactive):
			_throw_armed = false
			return
		if intent.weak_pressed:
			_pummel()
			_throw_armed = _neutral(intent)
			return
		if not _throw_armed:
			_throw_armed = _neutral(intent)
			return
		if intent.up_pressed:
			holder.throw_held(IBFighter.AttackDir.UP)
		elif intent.down_pressed:
			holder.throw_held(IBFighter.AttackDir.DOWN)
		elif intent.horizontal_pressed != 0:
			holder.throw_held(IBFighter.AttackDir.SIDE if intent.horizontal_pressed == holder._facing else IBFighter.AttackDir.AIR_BACK)
	elif age >= 0.68 or (_pummels > 0 and age >= 0.46):
		holder.throw_held(holder._grab_throw_dir)
	elif age >= 0.20 and _pummels == 0:
		_pummel()


func detach(keep_collision_exception: bool) -> void:
	if not is_instance_valid(victim):
		return
	if not keep_collision_exception:
		holder.remove_collision_exception_with(victim)
		victim.remove_collision_exception_with(holder)
	victim._held_by = null
	victim._regrab_grace = RELEASE_GRACE
	victim.clear_buffered_input()
	victim._request_pose(HumanoidClipMap.IDLE, 0.02)


func _pummel() -> void:
	if _pummels >= PUMMEL_LIMIT or _pummel_gap > 0.0:
		return
	_pummels += 1
	_pummel_gap = PUMMEL_GAP
	var absorbed: Dictionary = victim.special.absorb(holder._attack_strength * 0.36, false)
	victim.damage_model.add_damage(absorbed.damage)
	holder._request_pose(holder.Motion.attack(&"jab", true), PUMMEL_GAP)
	if holder.match_ctrl != null and holder.match_ctrl.has_method("on_grab"):
		holder.match_ctrl.on_grab(victim.hurt_center())


static func _neutral(intent: IBPlayerInput) -> bool:
	return intent == null or (not intent.up_held and not intent.down_held and absf(intent.move_x) < IBPlayerInput.GESTURE_RELEASE)


static func _escape_pressed(input: IBPlayerInput) -> bool:
	return input != null and (input.jump_pressed or input.weak_pressed or input.strong_pressed or input.special_pressed \
		or input.grab_pressed or input.dodge_pressed or input.shield_pressed or input.up_pressed or input.down_pressed or input.horizontal_pressed != 0)
