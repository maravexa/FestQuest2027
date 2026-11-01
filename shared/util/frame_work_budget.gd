class_name FrameWorkBudget
extends RefCounted
## One cooperative main-thread catalogue/finalize budget across loaders and worker lanes.
## Atomic callbacks cannot be preempted; overshoot is charged against the rest of this frame.
const LIMIT_US := 4000
const MENU_LIMIT_US := 12000
static var _menu_owners: Dictionary = {}
static var _frame := -1
static var _used := 0

static func remaining_us() -> int:
	var frame := Engine.get_process_frames()
	if _frame != frame:
		_frame = frame
		_used = 0
	for id: int in _menu_owners.keys():
		var owner: Node = _menu_owners[id].get_ref()
		if owner == null or owner.is_queued_for_deletion() or bool(owner.get_meta("menu_ready",true)):
			_menu_owners.erase(id)
	return maxi(0, (MENU_LIMIT_US if not _menu_owners.is_empty() else LIMIT_US) - _used)

static func charge(start_us: int) -> void:
	remaining_us()
	_used += maxi(0, Time.get_ticks_usec() - start_us)

## Charge a completed atomic phase, then yield only when the shared budget is exhausted.
static func checkpoint(owner: Node, started_us: int) -> bool:
	charge(started_us)
	if remaining_us() == 0:
		var tree := owner.get_tree()
		await tree.process_frame
	return is_instance_valid(owner) and owner.is_inside_tree() and not owner.is_queued_for_deletion()

static func begin_menu(owner: Node) -> void:
	_menu_owners[owner.get_instance_id()] = weakref(owner)
static func end_menu(owner: Node) -> void:
	if is_instance_valid(owner): _menu_owners.erase(owner.get_instance_id())
