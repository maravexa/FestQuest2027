extends Node

const Lifecycle = preload("res://shared/util/presentation_lifecycle.gd")
const Timeline = preload("res://mods/iconic_elements/scripts/action_timeline.gd")
const Overlay = preload("res://shared/ui/attack_arrows_overlay.gd")
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")

var failures := 0
var _delay := 0.0


func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _ready() -> void:
	await _verify_queue_completion_and_live_instant()
	await _verify_cancel_and_teardown()
	_verify_elements_grouping()
	await _verify_overlay_contract()
	if failures == 0:
		print("PRESENTATION LIFECYCLE CHECKS PASSED")
	get_tree().quit(1 if failures else 0)


func _verify_queue_completion_and_live_instant() -> void:
	var lifecycle := Lifecycle.new()
	add_child(lifecycle)
	var beats: Array[int] = []
	lifecycle.step_delay = func() -> float: return _delay
	lifecycle.beat_started.connect(func(beat: Array[Dictionary]) -> void:
		beats.append(int(beat[0].value)))
	_delay = 0.0
	lifecycle.enqueue({"value": 1})
	lifecycle.enqueue({"value": 2})
	lifecycle.start()
	check(lifecycle.is_idle() and beats == [1, 2],
		"zero-delay queue completes synchronously in event order")
	var completion_order: Array[String] = []
	lifecycle.settled.connect(func(_generation: int, completed: bool) -> void:
		if completed:
			completion_order.append("settled"), CONNECT_ONE_SHOT)
	lifecycle.finished.connect(func() -> void:
		completion_order.append("finished")
		lifecycle.enqueue({"value": 7})
		lifecycle.start(), CONNECT_ONE_SHOT)
	lifecycle.enqueue({"value": 8})
	lifecycle.start()
	check(completion_order == ["settled", "finished"] and beats.slice(beats.size() - 2) == [8, 7],
		"settlement precedes a finished listener's replacement generation")

	# Production signal handlers enqueue/start once per synchronous observation. Keep the
	# lifecycle running through that admission burst rather than settling each one separately.
	var admission_open := {"value": true}
	lifecycle.effects_active = func() -> bool: return admission_open.value
	_delay = 10.0
	lifecycle.pace_final_beat = false
	lifecycle.pace_before_followups = true
	lifecycle.enqueue({"value": 5})
	lifecycle.start()
	lifecycle.enqueue({"value": 6})
	lifecycle.start()
	check(beats.back() == 5 and not lifecycle.is_idle(),
		"same-frame enqueue/start calls keep the second beat paced")
	admission_open.value = false
	_delay = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	check(beats.slice(beats.size() - 2) == [5, 6],
		"same-frame admission preserves first-immediate ordered completion")
	lifecycle.effects_active = Callable()
	lifecycle.pace_final_beat = true
	lifecycle.pace_before_followups = false

	_delay = 10.0
	lifecycle.enqueue({"value": 3})
	lifecycle.enqueue({"value": 4})
	lifecycle.start()
	await get_tree().process_frame
	check(not lifecycle.is_idle() and beats.back() == 3,
		"paced queue holds the following beat")
	_delay = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	check(lifecycle.is_idle() and beats.slice(beats.size() - 2) == [3, 4],
		"live Instant setting releases the current pacing wait")
	var advance := {"ready": false}
	lifecycle.can_advance = func() -> bool: return advance.ready
	_delay = 0.0
	lifecycle.enqueue({"value": 9})
	lifecycle.enqueue({"value": 10})
	lifecycle.start()
	await get_tree().process_frame
	check(beats.back() == 9 and not lifecycle.is_idle(),
		"an asynchronous causal boundary holds the following beat")
	advance.ready = true
	await get_tree().process_frame
	await get_tree().process_frame
	check(lifecycle.is_idle() and beats.slice(beats.size() - 2) == [9, 10],
		"releasing the causal boundary advances the ordered queue")
	lifecycle.queue_free()
	await get_tree().process_frame


func _verify_cancel_and_teardown() -> void:
	var lifecycle := Lifecycle.new()
	add_child(lifecycle)
	_delay = 10.0
	lifecycle.step_delay = func() -> float: return _delay
	var cancellation := {"count": 0}
	lifecycle.cancelled.connect(func() -> void: cancellation.count += 1)
	lifecycle.enqueue({"value": 1})
	lifecycle.enqueue({"value": 2})
	lifecycle.start()
	var outcome: Array[bool] = []
	_record_idle_outcome(lifecycle, outcome)
	lifecycle.cancel()
	await get_tree().process_frame
	check(outcome == [false] and lifecycle.is_idle() and cancellation.count == 1,
		"cancellation releases waiters with a cancelled outcome")

	lifecycle.enqueue({"value": 3})
	lifecycle.start()
	var teardown_outcome: Array[bool] = []
	_record_idle_outcome(lifecycle, teardown_outcome)
	lifecycle.queue_free()
	await get_tree().process_frame
	check(cancellation.count == 2 and teardown_outcome == [false],
		"tree teardown cancels once and resumes its waiter")


func _record_idle_outcome(lifecycle: Node, outcome: Array[bool]) -> void:
	outcome.append(await lifecycle.await_idle())


func _verify_elements_grouping() -> void:
	var timeline := Timeline.new()
	add_child(timeline)
	timeline.pending.append_array([
		{"presentation_id": "a:1", "type": "health_change", "cause": "ability",
			"amount": -2, "source_side": 0, "source_uid": 7, "target_uid": 11},
		{"presentation_id": "a:2", "type": "health_change", "cause": "ability",
			"amount": -2, "source_side": 0, "source_uid": 7, "target_uid": 12},
	])
	check(timeline._take_next_beat().size() == 1 and timeline.pending.size() == 1,
		"Elements preserves distinct causal IDs even when they share an action prefix")
	check(timeline._take_next_beat().size() == 1 and timeline.pending.is_empty(),
		"the next causal target remains a separate arrival boundary")
	timeline.pending.append_array([
		{"presentation_id": "same", "type": "health_change", "amount": -2},
		{"presentation_id": "same", "type": "death"},
	])
	check(timeline._take_next_beat().size() == 2 and timeline.pending.is_empty(),
		"events with the exact same causal ID remain grouped")
	timeline.pending.append({"presentation_id": "manual", "type": "ability_target",
		"blocks_input": false})
	timeline._take_next_beat()
	check(is_zero_approx(float(timeline.step_delay.call())),
		"manual Elements beats do not inherit end-turn theatrical spacing")
	timeline.pending.append({"presentation_id": "automatic", "type": "attack_target",
		"blocks_input": true})
	timeline._take_next_beat()
	check(is_equal_approx(float(timeline.step_delay.call()), Timing.step_delay()),
		"automatic Elements beats retain the selected pacing delay")
	timeline.queue_free()


func _verify_overlay_contract() -> void:
	var overlay := Overlay.new()
	add_child(overlay)
	var relayed: Array = []
	overlay.flash_arrow_added.connect(func(from: Vector2, to: Vector2, damage: int,
			element: Constants.ElementType, attack_type: int, tracer: StringName,
			impact: StringName, sound: StringName) -> void:
		relayed.append_array([from, to, damage, element, attack_type, tracer, impact, sound]))
	var relayed_offsets: Array[Vector2] = []
	overlay.flash_arrow_added_with_offset.connect(func(_from: Vector2, _to: Vector2, _damage: int,
			_element: Constants.ElementType, _attack_type: int, _tracer: StringName,
			_impact: StringName, _sound: StringName, offset: Vector2) -> void:
		relayed_offsets.append(offset))
	var request := Overlay.FlashRequest.new(Vector2(2, 3), Vector2(8, 9), 5,
		Constants.ElementType.FIRE)
	request.attack_type = int(Constants.AttackType.RANGED)
	request.tracer_particle_id = &"__none__"
	request.impact_particle_id = &"__none__"
	request.sound_effect_id = &"hit"
	request.offset = Vector2(0, 26)
	var arrivals := {"count": 0}
	request.arrived.connect(func() -> void: arrivals.count += 1)
	overlay.add_flash_request(request)
	check(not overlay.is_idle() and relayed == [Vector2(2, 3), Vector2(8, 9), 5,
		Constants.ElementType.FIRE, int(Constants.AttackType.RANGED), &"__none__", &"__none__", &"hit"]
		and relayed_offsets == [Vector2(0, 26)],
		"request API preserves committed tracer relay fields")
	overlay._process(Overlay.TRAVEL_TIME + 0.001)
	overlay._process(Overlay.TRAVEL_TIME + 0.001)
	check(arrivals.count == 1, "committed tracer exposes one exact arrival boundary")
	var instant := Overlay.FlashRequest.new(Vector2.ZERO, Vector2.ONE, 0,
		Constants.ElementType.HEAL)
	instant.tracer_particle_id = &"__none__"
	instant.impact_particle_id = &"__none__"
	instant.instant_impact = true
	var instant_arrivals := {"count": 0}
	instant.arrived.connect(func() -> void: instant_arrivals.count += 1)
	overlay.add_flash_request(instant)
	check(instant_arrivals.count == 1 and is_zero_approx(float(overlay._arrows.back().travel_time)),
		"suppressed self-tracers expose their impact boundary immediately")
	var overlay_outcome: Array[bool] = []
	_record_idle_outcome(overlay, overlay_outcome)
	overlay.clear_all()
	var replacement := Overlay.FlashRequest.new(Vector2.ZERO, Vector2.ONE, 1,
		Constants.ElementType.PHYSICAL)
	overlay.add_flash_request(replacement)
	await get_tree().process_frame
	check(overlay_outcome == [false] and not overlay.is_idle(),
		"cancelled overlay waiter does not join immediate replacement work")
	overlay.clear_all()
	check(overlay.is_idle(), "overlay cancellation retires committed arrows")
	var quality_before := MiniGameSettings.video_index(&"tcg", &"particle_quality")
	MiniGameSettings.set_video(&"tcg", &"particle_quality", 3)
	var particle_request := Overlay.FlashRequest.new(Vector2.ZERO, Vector2(40, 0), 2,
		Constants.ElementType.PHYSICAL)
	particle_request.duration_scale = 0.05
	particle_request.tracer_particle_id = &"core_element_physical_impact"
	particle_request.impact_particle_id = &"__none__"
	overlay.add_flash_request(particle_request)
	overlay._process(1.0)
	check(overlay._arrows.is_empty() and not overlay._particle_effects.is_empty()
		and not overlay.is_idle(), "particle-only effect tail remains part of overlay activity")
	var off_outcome: Array[bool] = []
	_record_idle_outcome(overlay, off_outcome)
	MiniGameSettings.set_video(&"tcg", &"particle_quality", 0)
	await get_tree().process_frame
	check(off_outcome == [true] and overlay.is_idle(),
		"switching particle quality Off completes an effect-only waiter")
	MiniGameSettings.set_video(&"tcg", &"particle_quality", quality_before)
	overlay.set_preview_arrows([{"from_global": Vector2.ZERO, "to_global": Vector2.ONE,
		"damage": 1, "element": Constants.ElementType.PHYSICAL}])
	check(overlay.is_idle(), "preview and persistent planning arrows do not block action completion")
	overlay.add_flash_request(replacement)
	var teardown_outcome: Array[bool] = []
	_record_idle_outcome(overlay, teardown_outcome)
	overlay.queue_free()
	await get_tree().process_frame
	check(teardown_outcome == [false], "overlay teardown resumes its waiter as cancelled")
