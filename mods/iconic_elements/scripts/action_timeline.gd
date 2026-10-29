extends "res://shared/util/presentation_lifecycle.gd"
## Orders native presentation groups and owns their completion boundary.
## Rendering callbacks start effects synchronously; only causal waits gate progress.
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
var _last_beat_blocks_input := true
var _last_beat_has_health := false

func _init() -> void:
	# Only automatic turn-resolution beats use theatrical spacing. Manual casts
	# can follow one another as soon as their causal impact boundary is reached.
	step_delay = func() -> float:
		return Timing.step_delay() if _last_beat_blocks_input else 0.0


func _take_next_beat() -> Array[Dictionary]:
	var first: Dictionary = pending[0]
	var group_id := str(first.get("presentation_id", ""))
	var beat: Array[Dictionary] = [pending.pop_front()]
	while not group_id.is_empty() and not pending.is_empty() \
			and str(pending[0].get("presentation_id", "")) == group_id:
		beat.append(pending.pop_front())
	_last_beat_blocks_input = _beat_blocks_input(beat)
	_last_beat_has_health = beat.any(func(event: Dictionary) -> bool: return str(event.get("type", "")) == "health_change") and (pending.is_empty() or not beat.any(func(event: Dictionary) -> bool: return str(event.get("type", "")) in ["attack_target", "ability_target"]))
	for event: Dictionary in beat:
		if _is_turn_phase(event) and (str(event.get("type", "")) == "attack_target" \
				or int(event.get("source_uid", -1)) != int(_last_attack.get("source_uid", -2))):
			_last_attack = event.duplicate()
			_last_attack_usec = Time.get_ticks_usec()
	return beat


func _beat_blocks_input(beat: Array[Dictionary]) -> bool:
	for event: Dictionary in beat:
		if str(event.get("type", "")) == "contributor" or str(event.get("semantic", "")) == "derived_stat_changed":
			continue # Explanation fan-out shares the calculation boundary, without per-edge pacing.
		# Missing metadata is the compatibility-safe, serialized behavior.
		if bool(event.get("blocks_input", true)):
			return true
	return false

var pre_weapon_permanent_count: Callable
var _last_attack: Dictionary = {}
var _last_attack_usec := 0

func _wait_for_step(generation: int) -> void:
	# Resource/status/death consequences share their attack's causal boundary.
	# They must not each add another theatrical turn delay.
	# Distinct causal health groups must be observable, even without travel.
	# This frame is included in the next phase deadline, not added to its cadence.
	if _last_beat_has_health and is_inside_tree():
		await get_tree().process_frame
	if generation != _generation:
		return
	if not _last_beat_blocks_input or pending.is_empty():
		return
	var next: Dictionary = pending[0]
	if not _is_turn_phase(next) or _last_attack.is_empty():
		return
	if str(next.get("presentation_id", "")).get_slice(":", 0) != str(_last_attack.get("presentation_id", "")).get_slice(":", 0):
		return
	if str(next.get("type", "")) != "attack_target" and int(next.get("source_uid", -1)) == int(_last_attack.get("source_uid", -2)):
		return
	var frames := 3
	if str(next.get("source_kind", "")) == "weapon" and str(_last_attack.get("source_kind", "")) == "creature":
		# Original dloop's empty-tail scan is skipped when slot 23 was occupied.
		# The permanent phase includes the two fixed player controllers.
		frames = 11 if int(_last_attack.get("source_slot", -1)) == 22 else 14
		if pre_weapon_permanent_count.is_valid():
			frames += 3 * int(pre_weapon_permanent_count.call(int(next.get("source_side", -1))))
	elif int(next.get("source_uid", -1)) == int(_last_attack.get("source_uid", -2)):
		frames = 2 # Adrenaline returns through the shorter original loop.
	while is_inside_tree() and generation == _generation:
		var deadline := _last_attack_usec + int(round(Timing.duration(float(frames) / 21.0) * 1000000.0))
		if Time.get_ticks_usec() >= deadline:
			return
		await get_tree().process_frame

func _is_turn_phase(event: Dictionary) -> bool:
	return bool(event.get("blocks_input", false)) and str(event.get("source_kind", "")) in ["creature", "weapon"] and (
		str(event.get("type", "")) in ["attack_target", "quanta"] or str(event.get("semantic", "")) == "status_changed")
