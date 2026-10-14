class_name FrameWorkBudget
extends RefCounted
## One cooperative main-thread catalogue/finalize budget across loaders and worker lanes.
## Atomic callbacks cannot be preempted; overshoot is charged against the rest of this frame.
const LIMIT_US := 4000
static var _frame := -1
static var _used := 0

static func remaining_us() -> int:
	var frame := Engine.get_process_frames()
	if _frame != frame:
		_frame = frame
		_used = 0
	return maxi(0, LIMIT_US - _used)

static func charge(start_us: int) -> void:
	remaining_us()
	_used += maxi(0, Time.get_ticks_usec() - start_us)
