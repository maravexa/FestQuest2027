extends "res://shared/util/presentation_lifecycle.gd"
## Orders native presentation groups and owns their completion boundary.
## Rendering callbacks start effects synchronously; effects_active includes their tails.
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
var _last_beat_blocks_input := true

func _init() -> void:
	# Only automatic turn-resolution beats use theatrical spacing. Manual casts
	# can follow one another as soon as their causal impact boundary is reached.
	step_delay = func() -> float:
		return Timing.step_delay() if _last_beat_blocks_input else 0.0


func _take_next_beat() -> Array[Dictionary]:
	var first: Dictionary = pending[0]
	var group_id := str(first.get("presentation_id", ""))
	var action_id := group_id.get_slice(":", 0)
	var action_count := 0
	var aoe_targets: Dictionary = {}
	var aoe_source := ""
	# Resource payment is its own presented boundary even when the following AOE
	# shares the same native revision.
	if str(first.get("type", "")) != "quanta" and not action_id.is_empty():
		for event: Dictionary in pending:
			var event_id := str(event.get("presentation_id", ""))
			if event_id.get_slice(":", 0) != action_id:
				break
			action_count += 1
			if str(event.get("type", "")) == "health_change" \
					and str(event.get("cause", "")) == "ability" and int(event.get("amount", 0)) < 0:
				var source_key := "%d:%d" % [int(event.get("source_side", -1)), int(event.get("source_uid", -1))]
				if aoe_source.is_empty():
					aoe_source = source_key
				if source_key == aoe_source:
					aoe_targets[int(event.get("target_uid", -1))] = true
	# Native nested effect groups can assign one suffix per victim. A genuine
	# multi-target ability is still one visual impact: include its damage/death
	# observations in one beat so all rays launch before reconciliation.
	if aoe_targets.size() > 1:
		var aoe_beat: Array[Dictionary] = []
		for index in action_count:
			aoe_beat.append(pending.pop_front())
		_last_beat_blocks_input = _beat_blocks_input(aoe_beat)
		return aoe_beat
	var beat: Array[Dictionary] = [pending.pop_front()]
	while not group_id.is_empty() and not pending.is_empty() \
			and str(pending[0].get("presentation_id", "")) == group_id:
		beat.append(pending.pop_front())
	_last_beat_blocks_input = _beat_blocks_input(beat)
	return beat


func _beat_blocks_input(beat: Array[Dictionary]) -> bool:
	for event: Dictionary in beat:
		# Missing metadata is the compatibility-safe, serialized behavior.
		if bool(event.get("blocks_input", true)):
			return true
	return false
