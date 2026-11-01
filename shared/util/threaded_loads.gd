## ThreadedLoads — static helpers over Godot's threaded ResourceLoader API.
##
## The project's one seam for loading a resource without blocking the main thread: fire the
## request, then yield a frame between status polls, so callers behind a loading veil keep
## their spinner animating and callers in live UI keep their frame rate. Use it anywhere a
## synchronous load() would stall a visible frame (map scenes, GLB previews, theme previews);
## keep plain load() for startup-time work and already-cached resources.
##
## Deliberately NOT built on JobSystem: the threaded ResourceLoader is the engine's sanctioned
## path for background loads (it dedupes concurrent requests for the same path and handles
## sub-resource import thread-safety), while a load() inside a JobSystem compute would pin a
## STREAMING worker for the whole read. use_sub_threads stays false — one background thread
## already unblocks the main thread, without the multi-threaded loader's script
## cross-reference hazards.
class_name ThreadedLoads
extends RefCounted


## Requests are owned here until exactly one native collection completes. Callers may
## share a path, but each successful request still pairs with one await_result.
static var _jobs: Dictionary = {}
static var _quitting := false

static func is_quitting() -> bool:
	return _quitting

static func begin_shutdown() -> void:
	_quitting = true

static func abort_shutdown() -> void:
	_quitting = false

static func pending_count() -> int:
	var count := 0
	for job: Dictionary in _jobs.values():
		if not job.done: count += 1
	return count

static func request(path: String, type_hint: String = "") -> bool:
	if _quitting or path.is_empty(): return false
	if _jobs.has(path):
		_jobs[path].users += 1
		return true
	var err := ResourceLoader.load_threaded_request(path, type_hint, false)
	if err != OK:
		push_warning("ThreadedLoads: request failed for %s (%s)" % [path, error_string(err)])
		return false
	_jobs[path] = {"done":false, "result":null, "users":1}
	return true

static func _collect_if_ready(path: String, job: Dictionary) -> void:
	if job.done: return
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
	# Failed tasks also need collection. Never get an in-progress task: it blocks.
	if status == ResourceLoader.THREAD_LOAD_LOADED or status == ResourceLoader.THREAD_LOAD_FAILED:
		job.result = ResourceLoader.load_threaded_get(path)
	job.done = true

static func await_result(tree: SceneTree, path: String) -> Resource:
	if not _jobs.has(path): return null
	var job: Dictionary = _jobs[path]
	while not job.done:
		_collect_if_ready(path, job)
		if not job.done: await tree.process_frame
	return _take_result(path, job)

## Nonblocking counterpart for frame-budgeted menu artwork consumers.
static func is_ready(path: String) -> bool:
	if not _jobs.has(path): return true
	_collect_if_ready(path, _jobs[path])
	return _jobs[path].done

static func take_result(path: String) -> Resource:
	if not _jobs.has(path) or not is_ready(path): return null
	return _take_result(path, _jobs[path])

static func _take_result(path: String, job: Dictionary) -> Resource:
	job.users -= 1
	if job.users <= 0 and _jobs.get(path) == job: _jobs.erase(path)
	return null if _quitting else job.result

## On timeout the caller must keep the tree alive; native requests cannot be canceled.
## Successful completion clears abandoned callers' references without opening their UI.
static func drain_pending(tree: SceneTree, timeout_ms: int = 10000) -> bool:
	var deadline := Time.get_ticks_msec() + maxi(0, timeout_ms)
	while true:
		for path: String in _jobs.keys(): _collect_if_ready(path, _jobs[path])
		if pending_count() == 0:
			_jobs.clear()
			return true
		if Time.get_ticks_msec() >= deadline: return false
		await tree.process_frame
	return false

static func load_async(tree: SceneTree, path: String, type_hint: String = "") -> Resource:
	if not request(path, type_hint): return null
	return await await_result(tree, path)
