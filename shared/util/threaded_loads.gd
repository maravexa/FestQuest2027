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


## Kicks off a background load of `path`. Returns false (with a warning) when the request
## could not be queued. Pair with await_result() — every successful request must be
## collected exactly once, or the loader keeps the task alive.
static func request(path: String, type_hint: String = "") -> bool:
	if path.is_empty():
		return false
	var err: Error = ResourceLoader.load_threaded_request(path, type_hint, false)
	if err != OK:
		push_warning("ThreadedLoads: threaded request for '%s' failed (%s)" % [path, error_string(err)])
		return false
	return true


## Waits (yielding a frame between polls) for a previously request()ed path and returns the
## loaded Resource, or null on failure. Coroutine — callers must await, and after the await
## must re-validate their own state (is_instance_valid / is_inside_tree / a generation
## counter) before using the result: the caller's world may have changed during the load.
static func await_result(tree: SceneTree, path: String) -> Resource:
	while true:
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			# Only safe after LOADED — called mid-load, load_threaded_get would block.
			return ResourceLoader.load_threaded_get(path)
		if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			push_warning("ThreadedLoads: threaded load of '%s' failed" % path)
			return null
		await tree.process_frame
	return null


## request() + await_result() in one call, for callers with no work to overlap with the load.
static func load_async(tree: SceneTree, path: String, type_hint: String = "") -> Resource:
	if not request(path, type_hint):
		return null
	return await await_result(tree, path)
