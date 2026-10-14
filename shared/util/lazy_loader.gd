class_name LazyLoader
extends Node
## Bounded generation-owned streaming. Produce receives detached data; apply runs on main.
const DEFAULT_PER_FRAME := 6
const FRAME_BUDGET_MS := 4.0
const MAX_QUEUED := 128
const MAX_INFLIGHT := 4
var use_threads := true
var per_frame := DEFAULT_PER_FRAME
var _queue: Array[Dictionary] = []
var _generation := 0
var _next_id := 0
var _inflight: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func reset() -> void:
	_generation += 1
	_queue.clear()
	# Started work remains accounted until drained; stale deliveries cannot apply.

func enqueue(produce: Callable, apply: Callable, valid: Callable = Callable()) -> bool:
	_prune()
	if _queue.size() >= MAX_QUEUED:
		return false
	_queue.append({"produce": produce, "apply": apply, "valid": valid, "generation": _generation})
	return true

func _prune() -> void:
	for index: int in range(_queue.size() - 1, -1, -1):
		var valid: Callable = _queue[index].valid
		if valid.is_valid() and not valid.call():
			_queue.remove_at(index)

func pending() -> int:
	return _queue.size()

func outstanding() -> int:
	return _queue.size() + _inflight.size()

func _job_system() -> Node:
	return get_node_or_null("/root/JobSystem")

func _process(_delta: float) -> void:
	_prune()
	var js: Node = _job_system() if use_threads else null
	if js != null and js.has_method("try_submit_streaming"):
		var n := 0
		while not _queue.is_empty() and n < per_frame and _inflight.size() < MAX_INFLIGHT:
			var job: Dictionary = _queue[0]
			_next_id += 1
			var id := _next_id
			var owner_ref: WeakRef = weakref(self)
			var deliver := func(result: Variant) -> void:
				var owner_node: Node = owner_ref.get_ref() as Node
				if owner_node != null:
					owner_node._complete(id, job, result)
			if not js.try_submit_streaming(job.produce, deliver, 0.0):
				break
			_inflight[id] = true
			_queue.pop_front()
			n += 1
		return
	var done := 0
	while not _queue.is_empty() and done < per_frame and FrameWorkBudget.remaining_us() > 0:
		var start := Time.get_ticks_usec()
		var job: Dictionary = _queue.pop_front()
		var produce: Callable = job.produce
		var result: Variant = produce.call() if produce.is_valid() else null
		_complete(-1, job, result)
		FrameWorkBudget.charge(start)
		done += 1

func _complete(id: int, job: Dictionary, result: Variant) -> void:
	_inflight.erase(id)
	if int(job.generation) != _generation:
		return
	var valid: Callable = job.valid
	var apply: Callable = job.apply
	if apply.is_valid() and (not valid.is_valid() or valid.call()):
		apply.call(result)
