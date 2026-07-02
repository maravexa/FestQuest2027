## LazyLoader — a reusable "do this batch of work without freezing the main thread" helper.
##
## Generalises the progressive, frame-budgeted reveal that CardBrowserController uses for its card grid
## (instantiate a little per frame so the UI stays responsive) into a small component every editor /
## shop asset grid can share. Queue a list of jobs; each job is a `produce` Callable (the heavy part —
## decode an image) and an `apply` Callable (cheap, runs on the MAIN thread with the produced result).
## LazyLoader spreads the work over multiple frames so a grid of hundreds of pictures never stalls the game.
##
## When JobSystem (the lane-based worker pool) is available AND `use_threads` is on, each `produce` runs
## on a background STREAMING worker and its result is delivered to `apply` on the main thread (within
## JobSystem's per-frame finalize budget) — so even the decode cost leaves the main thread entirely. The
## JobSystem contract still holds: a `produce` run on a worker MUST be pure (no scene tree, no signals,
## no node creation) — return plain data (e.g. an Image) and turn it into scene objects in `apply`.
## Without JobSystem (or with `use_threads = false`) it falls back to running a few `produce`+`apply`
## pairs per frame on the main thread, still within a wall-clock budget.
##
## Lifetime: an `apply` Callable MUST be safe to invoke after its target node was freed (guard with
## is_instance_valid, or use a method Callable on the target — those report is_valid() == false once the
## node is gone). That is what makes a reset() / grid rebuild safe while threaded jobs are still in
## flight: their results land on `apply`, which no-ops on the now-freed cell.
class_name LazyLoader
extends Node

## Main-thread fallback: how many jobs to run per frame (also bounded by FRAME_BUDGET_MS).
const DEFAULT_PER_FRAME: int = 6
## Wall-clock ceiling per frame for the main-thread fallback path (keeps a big batch from hitching).
const FRAME_BUDGET_MS: float = 4.0

## Offload `produce` to JobSystem's background lane when the autoload is present. Off → main-thread batch.
var use_threads: bool = true
var per_frame: int = DEFAULT_PER_FRAME

var _queue: Array[Dictionary] = []  # {produce: Callable, apply: Callable}


func _ready() -> void:
	# Run while paused: editors / shops open over a paused game (a minigame disables the parent tree).
	process_mode = Node.PROCESS_MODE_ALWAYS


## Drop everything still queued. Threaded jobs already in flight still deliver, but their `apply`
## no-ops on the (now freed/rebuilt) target — call this when the consumer rebuilds its grid.
func reset() -> void:
	_queue.clear()


## Queue one unit of work. `produce` returns a Variant (run maybe-off-thread; MUST be pure if threaded);
## `apply` receives that result on the MAIN thread and must tolerate a freed target (see class note).
func enqueue(produce: Callable, apply: Callable) -> void:
	_queue.append({"produce": produce, "apply": apply})


## Number of jobs not yet dispatched (threaded jobs leave the queue the frame they're submitted).
func pending() -> int:
	return _queue.size()


func _job_system() -> Node:
	return get_node_or_null("/root/JobSystem")


func _process(_delta: float) -> void:
	if _queue.is_empty():
		return
	var js: Node = _job_system() if use_threads else null
	if js != null and js.has_method("submit_streaming"):
		# Feed the background lane a BOUNDED number of jobs per frame (not the whole queue at once):
		# each in-flight job holds a decoded result (e.g. a ~1.5 MB card Image) until JobSystem's pump
		# delivers it, so dumping hundreds at once would spike memory on the 4 GB target. JobSystem
		# delivers each result to its on_done on the main thread within its own finalize budget; `apply`
		# is passed straight through (JobSystem skips it when it has gone invalid — target freed).
		# The dispatch cap follows the live worker count (read per frame — the Worker Threads
		# setting can resize the pool at runtime) so a 16-thread rig keeps 16 decodes in
		# flight instead of drip-feeding the default 6.
		var cap: int = per_frame
		if "streaming_workers" in js:
			cap = maxi(per_frame, int(js.get("streaming_workers")))
		var n: int = 0
		while not _queue.is_empty() and n < cap:
			var job: Dictionary = _queue.pop_front()
			js.call("submit_streaming", job["produce"], job["apply"], 0.0)
			n += 1
		return
	# Main-thread fallback: run a few jobs this frame within the wall-clock budget; the rest wait.
	var start: int = Time.get_ticks_usec()
	var done: int = 0
	while not _queue.is_empty() and done < per_frame:
		var job: Dictionary = _queue.pop_front()
		var produce: Callable = job["produce"]
		var apply: Callable = job["apply"]
		var result: Variant = produce.call() if produce.is_valid() else null
		if apply.is_valid():
			apply.call(result)
		done += 1
		if float(Time.get_ticks_usec() - start) / 1000.0 >= FRAME_BUDGET_MS:
			break
