## JobSystem — the game's single lane-based background worker pool: the one place
## off-main-thread CPU work runs. It generalises the pattern ChunkManager used to own
## privately (Thread + Mutex + Semaphore) into reusable lanes so the 4-core target is
## spent deliberately:
##
##   Main thread  — overworld scene tree, physics, current-chunk finalization (never here).
##   STREAMING    — chunk generation / prefetch during exploration (≈2 workers on a quad-core).
##   MINIGAME     — the active minigame's heavy CPU (Icons TCG AI scoring), 1 reserved worker.
##
## Godot's main thread can't be split across cores, and only one minigame runs at a time WITH
## the overworld paused (GameLayerMgr disables the parent's process), so the two lanes are
## naturally time-exclusive with the main thread's two modes (exploring vs. in a minigame).
## "Reserve a core" therefore means a dedicated worker lane for pure-CPU work, not CPU affinity.
##
## Contract: a submitted `compute` Callable MUST be pure — it runs on a worker thread and may
## NOT touch the scene tree, add/free nodes, or emit signals. Its return value is handed back to
## the main thread, where `on_done(result)` is invoked (within a per-frame budget) by pump().
## Dead callbacks (target freed since submit) are skipped, so a map swap mid-flight is safe.
extends Node

enum Lane { STREAMING, MINIGAME }

## Per-frame wall-clock budget for invoking completed jobs' on_done callbacks (per lane), so a
## backlog (e.g. fast travel queuing many chunks) is worked off over a few frames without a hitch.
const FINALIZE_BUDGET_MS: float = 4.0

# Job dict:    {compute: Callable, on_done: Callable, sort_key: float}
# Result dict: {on_done: Callable, result: Variant, sort_key: float}

var _mutex: Mutex = Mutex.new()
var _sem_stream: Semaphore = Semaphore.new()
var _sem_mini: Semaphore = Semaphore.new()
var _workers: Array[Thread] = []
var _exit: bool = false

var _stream_pending: Array[Dictionary] = []   # ascending by sort_key so workers pop nearest-first
var _mini_pending: Array[Dictionary] = []
var _stream_results: Array[Dictionary] = []
var _mini_results: Array[Dictionary] = []

## Streaming jobs currently executing on a worker (guarded by _mutex). cancel_streaming() waits on
## this so no worker is mid-call on a map node that is being freed.
var _stream_active: int = 0
## True while a minigame layer is open (set by GameLayerMgr). The match engine only submits AI
## jobs while this is true; otherwise the minigame worker simply idles.
var _minigame_active: bool = false

## Worker counts, derived from the CPU at startup (exposed for diagnostics / the Performance panel).
var streaming_workers: int = 0
var minigame_workers: int = 0


func _ready() -> void:
	# Pump even when the whole tree is paused (a minigame open pauses the overworld, but the
	# minigame lane's results still need delivering).
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cores: int = OS.get_processor_count()
	var available: int = maxi(cores - 1, 1)        # leave the main thread a core
	minigame_workers = 1
	streaming_workers = maxi(available - 1, 1)
	if cores < 4:
		push_warning("JobSystem: %d CPU core(s) detected; FestQuest 2027 targets a 4-core minimum. Running a degraded layout (streaming=%d, minigame=%d, oversubscribed)." % [cores, streaming_workers, minigame_workers])
	for _i in range(streaming_workers):
		var t: Thread = Thread.new()
		t.start(_worker_loop.bind(int(Lane.STREAMING)))
		_workers.append(t)
	for _i in range(minigame_workers):
		var t: Thread = Thread.new()
		t.start(_worker_loop.bind(int(Lane.MINIGAME)))
		_workers.append(t)


## Stops every worker cleanly on shutdown. Posts each lane's semaphore enough times to wake all
## of its workers out of their wait, then joins them.
func _exit_tree() -> void:
	_exit = true
	for _i in range(streaming_workers + 1):
		_sem_stream.post()
	for _i in range(minigame_workers + 1):
		_sem_mini.post()
	for t: Thread in _workers:
		if t.is_started():
			t.wait_to_finish()
	_workers.clear()


# ── Submission (main thread) ───────────────────────────────────────────────────────

## Queues a pure compute job on the STREAMING lane. `sort_key` (e.g. squared distance to the
## player) orders both the worker queue and the finalize order — smallest first.
func submit_streaming(compute: Callable, on_done: Callable, sort_key: float = 0.0) -> void:
	var job: Dictionary = {"compute": compute, "on_done": on_done, "sort_key": sort_key}
	_mutex.lock()
	var inserted: bool = false
	for i in range(_stream_pending.size()):
		if sort_key < float(_stream_pending[i]["sort_key"]):
			_stream_pending.insert(i, job)
			inserted = true
			break
	if not inserted:
		_stream_pending.append(job)
	_mutex.unlock()
	_sem_stream.post()


## Queues a pure compute job on the reserved MINIGAME lane (e.g. an Icons TCG AI decision).
func submit_minigame(compute: Callable, on_done: Callable) -> void:
	_mutex.lock()
	_mini_pending.append({"compute": compute, "on_done": on_done, "sort_key": 0.0})
	_mutex.unlock()
	_sem_mini.post()


## Marked active by GameLayerMgr whenever a minigame layer is on the stack. Turning it off also
## drops any queued (not-yet-started) minigame jobs so a stale decision can't fire into a closed match.
func set_minigame_active(active: bool) -> void:
	_minigame_active = active
	if not active:
		cancel_minigame()


func is_minigame_active() -> bool:
	return _minigame_active


## Drops queued streaming jobs and blocks until any in-flight streaming compute finishes, so the
## owning map node (whose methods the compute Callables are bound to) can be freed safely. Mirrors
## the old ChunkManager._exit_tree wait_to_finish() — only ever a few ms (one chunk's compute).
func cancel_streaming() -> void:
	_mutex.lock()
	_stream_pending.clear()
	_mutex.unlock()
	while true:
		_mutex.lock()
		var busy: int = _stream_active
		_mutex.unlock()
		if busy == 0:
			break
		OS.delay_msec(1)
	_mutex.lock()
	_stream_results.clear()
	_mutex.unlock()


## Drops queued minigame jobs (in-flight ones finish; their on_done is skipped if its target is gone).
func cancel_minigame() -> void:
	_mutex.lock()
	_mini_pending.clear()
	_mutex.unlock()


# ── Workers (background threads) ───────────────────────────────────────────────────

## A worker serves exactly one lane: it waits on that lane's semaphore, pops the next job, runs
## the (pure) compute, and stashes the result for the main thread to deliver in pump().
func _worker_loop(lane: int) -> void:
	var sem: Semaphore = _sem_stream if lane == int(Lane.STREAMING) else _sem_mini
	while true:
		sem.wait()
		if _exit:
			return
		_mutex.lock()
		var pending: Array[Dictionary] = _stream_pending if lane == int(Lane.STREAMING) else _mini_pending
		var has: bool = not pending.is_empty()
		var job: Dictionary = pending.pop_front() if has else {}
		if has and lane == int(Lane.STREAMING):
			_stream_active += 1
		_mutex.unlock()
		if not has:
			continue
		var compute: Callable = job["compute"]
		var result: Variant = compute.call() if compute.is_valid() else null
		_mutex.lock()
		if lane == int(Lane.STREAMING):
			_stream_active -= 1
			_stream_results.append({"on_done": job["on_done"], "result": result, "sort_key": job["sort_key"]})
		else:
			_mini_results.append({"on_done": job["on_done"], "result": result, "sort_key": job["sort_key"]})
		_mutex.unlock()


# ── Delivery (main thread) ─────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	pump()


## Delivers completed jobs to their on_done callbacks, nearest-first, within FINALIZE_BUDGET_MS
## per lane. Leftovers stay queued for the next frame. Called every frame from _process.
func pump(budget_ms: float = FINALIZE_BUDGET_MS) -> void:
	_drain(int(Lane.STREAMING), budget_ms)
	_drain(int(Lane.MINIGAME), budget_ms)


func _drain(lane: int, budget_ms: float) -> void:
	_mutex.lock()
	var pending: Array[Dictionary]
	if lane == int(Lane.STREAMING):
		pending = _stream_results
		_stream_results = []
	else:
		pending = _mini_results
		_mini_results = []
	_mutex.unlock()
	if pending.is_empty():
		return
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["sort_key"]) < float(b["sort_key"]))
	var start: int = Time.get_ticks_usec()
	var i: int = 0
	while i < pending.size():
		var r: Dictionary = pending[i]
		i += 1
		var cb: Callable = r["on_done"]
		if cb.is_valid():
			cb.call(r["result"])
		if float(Time.get_ticks_usec() - start) / 1000.0 >= budget_ms:
			break
	if i < pending.size():
		var leftover: Array[Dictionary] = pending.slice(i)
		_mutex.lock()
		if lane == int(Lane.STREAMING):
			_stream_results.append_array(leftover)
		else:
			_mini_results.append_array(leftover)
		_mutex.unlock()
