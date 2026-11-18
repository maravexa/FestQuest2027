extends RefCounted
## A paired grab owned by the authority. The resolver reads both sampled inputs
## after movement so the defender's last escape press can beat a simultaneous throw.

const MAX_HOLD := 1.20
const PUMMEL_GAP := 0.22
const PUMMEL_LIMIT := 3
const ESCAPE_GAP := 0.085
const ESCAPE_EDGES := 4
const RELEASE_GRACE := 0.40

var holder: IBFighter
var victim: IBFighter
var age := 0.0
var _offset: Vector3
var _pummels := 0
var _pummel_gap := 0.0
var _escape_gap := 0.0
var _escape_edges := 0


func _init(grabber: IBFighter, target: IBFighter) -> void:
	holder = grabber
	victim = target
	_offset = victim.global_position - holder.global_position
	holder.add_collision_exception_with(victim)
	victim.add_collision_exception_with(holder)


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
	_pummel_gap = maxf(0.0, _pummel_gap - delta)
	_escape_gap = maxf(0.0, _escape_gap - delta)
	var escape: IBPlayerInput = victim.input
	if _escape_gap <= 0.0 and _escape_pressed(escape):
		_escape_gap = ESCAPE_GAP
		_escape_edges += 1
	if _escape_edges >= ESCAPE_EDGES or age >= MAX_HOLD:
		holder.release_grab()
		return

	var intent: IBPlayerInput = holder.input
	if holder.is_human_controlled():
		if intent.grab_pressed:
			holder.throw_held(holder.grab_direction())
		elif intent.weak_pressed:
			_pummel()
	elif age >= 0.68 or (_pummels > 0 and age >= 0.46):
		holder.throw_held(holder._grab_throw_dir)
	elif age >= 0.20 and _pummels == 0:
		_pummel()


func detach() -> void:
	if not is_instance_valid(victim):
		return
	holder.remove_collision_exception_with(victim)
	victim.remove_collision_exception_with(holder)
	victim._held_by = null
	victim._regrab_grace = RELEASE_GRACE
	victim.clear_buffered_input()


func _pummel() -> void:
	if _pummels >= PUMMEL_LIMIT or _pummel_gap > 0.0:
		return
	_pummels += 1
	_pummel_gap = PUMMEL_GAP
	victim.damage_model.add_damage(holder._attack_strength * 0.36)
	holder._request_pose(holder.Motion.attack(&"jab", true), PUMMEL_GAP)
	if holder.match_ctrl != null and holder.match_ctrl.has_method("on_grab"):
		holder.match_ctrl.on_grab(victim.hurt_center())


static func _escape_pressed(input: IBPlayerInput) -> bool:
	return input != null and (input.jump_pressed or input.weak_pressed or input.strong_pressed or input.special_pressed \
		or input.grab_pressed or input.dodge_pressed or input.shield_pressed or input.down_pressed or input.horizontal_pressed != 0)
