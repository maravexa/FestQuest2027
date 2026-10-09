extends Node
## Orders native presentation groups and owns their completion boundary.
## Rendering callbacks start effects synchronously; effects_active includes their tails.
signal beat_started(events: Array[Dictionary])
signal finished
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
var pending: Array[Dictionary] = []
var running := false
var effects_active: Callable
var _generation := 0

func start() -> void:
	if running or not is_inside_tree():
		return
	running = true
	var generation := _generation
	while is_inside_tree() and generation == _generation:
		if pending.is_empty():
			if not effects_active.is_valid() or not effects_active.call():
				break
			await get_tree().process_frame
			continue
		var beat := _take_next_beat()
		beat_started.emit(beat)
		var delay := Timing.step_delay()
		# Instant is genuinely synchronous. A zero-second SceneTreeTimer still costs a
		# frame per native observation group, which made large effects feel sluggish.
		if delay > 0.0:
			await get_tree().create_timer(delay).timeout
	if not is_inside_tree() or generation != _generation:
		return
	running = false
	finished.emit()


func _take_next_beat() -> Array[Dictionary]:
	var first: Dictionary = pending[0]
	var group_id := str(first.get("presentation_id", ""))
	var action_id := group_id.get_slice(":", 0)
	var action_count := 0
	var aoe_targets: Dictionary = {}
	var aoe_source := ""
	if not action_id.is_empty():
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
		return aoe_beat
	var beat: Array[Dictionary] = [pending.pop_front()]
	while not group_id.is_empty() and not pending.is_empty() \
			and str(pending[0].get("presentation_id", "")) == group_id:
		beat.append(pending.pop_front())
	return beat

func _exit_tree() -> void:
	_generation += 1
	running = false
	pending.clear()
