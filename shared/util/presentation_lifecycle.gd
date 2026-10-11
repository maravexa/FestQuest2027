class_name PresentationLifecycle
extends Node
## Ordered, cancellable lifecycle for turn-based presentation beats.
## Consumers own interpretation/grouping and provide pacing/effect-tail callbacks.

signal beat_started(beat: Array[Dictionary])
signal finished
signal cancelled
signal settled(generation: int, completed: bool)

var pending: Array[Dictionary] = []
var running: bool = false
var effects_active: Callable
var step_delay: Callable
## Optional consumer-owned dependency gate. A beat may launch asynchronous travel;
## the next beat must not start until that travel reaches its causal boundary.
var can_advance: Callable
var pace_final_beat: bool = true
var pace_before_followups: bool = false
var _generation: int = 0


func enqueue(item: Dictionary) -> void:
	pending.append(item)


func start() -> void:
	if running or not is_inside_tree():
		return
	running = true
	var generation := _generation
	var beats_presented := 0
	while is_inside_tree() and generation == _generation:
		if pending.is_empty():
			if not effects_active.is_valid() or not bool(effects_active.call()):
				break
			await get_tree().process_frame
			continue
		if pace_before_followups and beats_presented > 0:
			await _wait_for_step(generation)
			if generation != _generation:
				return
		var beat := _take_next_beat()
		beat_started.emit(beat)
		beats_presented += 1
		while is_inside_tree() and generation == _generation \
				and can_advance.is_valid() and not bool(can_advance.call()):
			await get_tree().process_frame
		if generation != _generation:
			return
		if not pace_before_followups and (pace_final_beat or not pending.is_empty()):
			await _wait_for_step(generation)
	if generation != _generation:
		return
	running = false
	settled.emit(_generation, true)
	finished.emit()


func _wait_for_step(generation: int) -> void:
	var elapsed := 0.0
	while is_inside_tree() and generation == _generation:
		var delay := maxf(float(step_delay.call()), 0.0) if step_delay.is_valid() else 0.0
		if delay <= elapsed:
			return
		var before := Time.get_ticks_usec()
		await get_tree().process_frame
		elapsed += float(Time.get_ticks_usec() - before) / 1000000.0


func is_idle() -> bool:
	return not running and pending.is_empty() \
		and (not effects_active.is_valid() or not bool(effects_active.call()))


func await_idle() -> bool:
	if is_idle():
		return true
	var generation := _generation
	var result: Array = await settled
	return int(result[0]) == generation and bool(result[1])


func cancel() -> void:
	var had_work := running or not pending.is_empty()
	var cancelled_generation := _generation
	_generation += 1
	running = false
	pending.clear()
	if had_work:
		cancelled.emit()
		finished.emit()
	settled.emit(cancelled_generation, false)


func _take_next_beat() -> Array[Dictionary]:
	return [pending.pop_front()]


func _exit_tree() -> void:
	cancel()
