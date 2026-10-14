## JobSystem — the game's single lane-based background worker pool: the one place
## off-main-thread CPU work runs. It generalises the pattern ChunkManager used to own
## privately (Thread + Mutex + Semaphore) into reusable lanes so the 4-core target is
## spent deliberately:
##
##   Main thread  — overworld scene tree, physics, current-chunk finalization (never here).
##   STREAMING    — chunk generation / prefetch, terrain cooks, bakes, thumbnail/art decodes.
##   MINIGAME     — the active minigame's heavy CPU (Icons TCG AI scoring), 1 reserved worker.
##
## Godot's main thread can't be split across cores, and only one minigame runs at a time WITH
## the overworld paused (GameLayerMgr disables the parent's process), so the two lanes are
## naturally time-exclusive with the main thread's two modes (exploring vs. in a minigame).
## "Reserve a core" therefore means a dedicated worker lane for pure-CPU work, not CPU affinity.
##
## Sizing: the STREAMING pool follows the Worker Threads video setting (Auto / 4 / 8 / 16 / 32;
## see VideoSettings.worker_threads) and resizes LIVE via set_streaming_workers(). Honest note
## on diminishing returns: streaming jobs are chunk/tile-granular, so extra workers beyond the
## pending-job count idle. 16–32 genuinely helps the initial preload ring (dozens of chunk
## computes in flight), fast-travel re-rings, and bulk thumbnail/art decode floods — it cannot
## speed up the single terrain cook, and past ~8–16 workers the main-thread finalize (node
## creation from results, budgeted in pump) becomes the bottleneck during steady streaming,
## which is why the Auto tier caps at 16 and 32 stays an explicit opt-in. MINIGAME stays at 1
## worker: match AI is a serial decision pipeline — one plan at a time, more workers is waste.
##
## Contract: a submitted `compute` Callable MUST be pure — it runs on a worker thread and may
## NOT touch the scene tree, add/free nodes, or emit signals. Its return value is handed back to
## the main thread, where `on_done(result)` is invoked (within a per-frame budget) by pump().
## Dead callbacks (target freed since submit) are skipped, so a map swap mid-flight is safe.
extends Node

enum Lane { STREAMING, MINIGAME }

## Per-frame wall-clock budget for invoking completed jobs' on_done callbacks (per lane), so a
## backlog (e.g. fast travel queuing many chunks) is worked off over a few frames without a hitch.
## This is the 4-worker base; pump() widens it gently with the streaming worker count (more
## workers finish results faster, so the drain window grows to keep the backlog from piling up)
## up to FINALIZE_BUDGET_CAP_MS — capped hard, because this is main-thread time.
const FINALIZE_BUDGET_MS: float = 4.0
const FINALIZE_BUDGET_CAP_MS: float = 8.0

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

## Worker counts, derived from the Worker Threads setting (exposed for diagnostics / the
## Performance panel). streaming_workers is the TARGET live count; during a shrink a retiring
## worker may briefly still be running (see set_streaming_workers).
var streaming_workers: int = 0
var minigame_workers: int = 0

## Streaming workers asked to retire (cooperative shrink): each woken worker consumes one
## token — instead of a job — and exits its loop. Guarded by _mutex.
var _retire_streaming: int = 0


func _ready() -> void:
	# Pump even when the whole tree is paused (a minigame open pauses the overworld, but the
	# minigame lane's results still need delivering).
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cores: int = OS.get_processor_count()
	# JobSystem registers FIRST, so VideoSettings doesn't exist yet — start from the CPU
	# heuristic, then adopt (and follow) the Worker Threads setting one frame later.
	minigame_workers = 1
	streaming_workers = clampi(cores - 2, 1, 16)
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
	_adopt_worker_setting.call_deferred()


## Adopts the Worker Threads video setting once VideoSettings (registered after this autoload)
## exists, and follows every later change live. Loosely coupled via /root lookup so this shared
## bootstrap autoload keeps working in harnesses without the settings autoload.
func _adopt_worker_setting() -> void:
	var vs: Node = get_node_or_null("/root/VideoSettings")
	if vs == null or not vs.has_method("worker_threads"):
		return
	vs.connect("changed", _on_video_setting_changed)
	set_streaming_workers(int(vs.call("worker_threads")))


func _on_video_setting_changed(key: StringName) -> void:
	if key != &"worker_threads" and key != &"":
		return
	var vs: Node = get_node_or_null("/root/VideoSettings")
	if vs != null and vs.has_method("worker_threads"):
		set_streaming_workers(int(vs.call("worker_threads")))


## Live-resizes the STREAMING pool to `target` workers (the Worker Threads setting). Growth
## spawns threads immediately. Shrinking is cooperative: retire tokens are queued and the
## semaphore posted once per token; each woken worker consumes a token INSTEAD of a job and
## exits its loop — in-flight computes always finish, and a wake meant for a queued job is
## never lost (semaphore counts are per-post, so the job's own post still wakes another
## worker). Retired Thread objects stay parked in _workers until reaped here or joined at
## shutdown — joining a finished thread returns immediately.
func set_streaming_workers(target: int) -> void:
	target = clampi(target, 1, 64)
	if target == streaming_workers:
		return
	_reap_finished_workers()
	var delta: int = target - streaming_workers
	if delta > 0:
		# Reclaim un-consumed retire tokens from a recent shrink first: each token is a live
		# worker already subtracted from the bookkeeping, so cancelling one equals spawning a
		# worker — without the thread churn, and without a fresh worker racing to consume a
		# stale token and exiting immediately. (The shrink's semaphore posts remain counted;
		# a worker woken by one finds no token and no job and just waits again — harmless.)
		_mutex.lock()
		var reclaimed: int = mini(_retire_streaming, delta)
		_retire_streaming -= reclaimed
		_mutex.unlock()
		delta -= reclaimed
		for _i in range(delta):
			var t: Thread = Thread.new()
			t.start(_worker_loop.bind(int(Lane.STREAMING)))
			_workers.append(t)
	else:
		_mutex.lock()
		_retire_streaming += -delta
		_mutex.unlock()
		for _i in range(-delta):
			_sem_stream.post()
	streaming_workers = target


## Joins worker threads whose loop has already exited (retired by a shrink) and drops them
## from the roster. wait_to_finish on a finished thread returns immediately.
func _reap_finished_workers() -> void:
	var live: Array[Thread] = []
	for t: Thread in _workers:
		if t.is_started() and not t.is_alive():
			t.wait_to_finish()
		else:
			live.append(t)
	_workers = live


## Stops every worker cleanly on shutdown. Posts each lane's semaphore enough times to wake
## every thread ever started (live or retiring — extra posts are harmless), then joins them.
func _exit_tree() -> void:
	_exit = true
	for _i in range(_workers.size() + 1):
		_sem_stream.post()
		_sem_mini.post()
	for t: Thread in _workers:
		if t.is_started():
			t.wait_to_finish()
	_workers.clear()


# ── Submission (main thread) ───────────────────────────────────────────────────────

## Optional bounded submission for expendable catalogue work. Legacy world jobs retain
## their guaranteed submission API. Capacity includes decoded results awaiting delivery.
const STREAMING_OUTSTANDING_LIMIT := 128

func try_submit_streaming(compute: Callable, on_done: Callable, sort_key: float = 0.0) -> bool:
	_mutex.lock()
	var count := _stream_pending.size() + _stream_active + _stream_results.size()
	_mutex.unlock()
	if count >= STREAMING_OUTSTANDING_LIMIT:
		return false
	submit_streaming(compute, on_done, sort_key, true)
	return true

func streaming_outstanding() -> int:
	_mutex.lock()
	var count := _stream_pending.size() + _stream_active + _stream_results.size()
	_mutex.unlock()
	return count

## Queues a pure compute job on the STREAMING lane. `sort_key` (e.g. squared distance to the
## player) orders both the worker queue and the finalize order — smallest first.
func submit_streaming(compute: Callable, on_done: Callable, sort_key: float = 0.0, cancel_notify: bool = false) -> void:
	var job: Dictionary = {"compute": compute, "on_done": on_done, "sort_key": sort_key, "cancel_notify": cancel_notify}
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
	var cancelled: Array[Dictionary] = _stream_pending.duplicate()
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
	cancelled.append_array(_stream_results)
	_stream_results.clear()
	_mutex.unlock()
	for job: Dictionary in cancelled:
		var callback: Callable = job.on_done
		if bool(job.get("cancel_notify", false)) and callback.is_valid():
			callback.call(null)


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
		# A shrink queued retire tokens: consume one instead of a job and exit this loop.
		# The thread object is reaped by set_streaming_workers / joined at shutdown.
		if lane == int(Lane.STREAMING) and _retire_streaming > 0:
			_retire_streaming -= 1
			_mutex.unlock()
			return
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
			_stream_results.append({"on_done": job["on_done"], "result": result, "sort_key": job["sort_key"], "cancel_notify": job.get("cancel_notify", false)})
		else:
			_mini_results.append({"on_done": job["on_done"], "result": result, "sort_key": job["sort_key"], "cancel_notify": job.get("cancel_notify", false)})
		_mutex.unlock()


# ── Delivery (main thread) ─────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	pump()


## Delivers completed jobs to their on_done callbacks, nearest-first, within a per-lane
## wall-clock budget. Leftovers stay queued for the next frame. Called every frame from
## _process. The default budget widens with the streaming worker count (4 ms at ≤4 workers
## → 8 ms at 32) so a bigger pool's results don't back up behind a fixed drain window; pass
## an explicit budget_ms to override.
func pump(budget_ms: float = -1.0) -> void:
	if budget_ms <= 0.0:
		budget_ms = minf(FINALIZE_BUDGET_MS + maxf(float(streaming_workers - 4), 0.0) / 7.0, FINALIZE_BUDGET_CAP_MS)
	budget_ms = minf(budget_ms, float(FrameWorkBudget.remaining_us()) / 1000.0)
	if budget_ms <= 0.0:
		return
	var start := Time.get_ticks_usec()
	# Reserved minigame decisions deliver first; both lanes share one frame budget.
	_drain(int(Lane.MINIGAME), budget_ms)
	var remaining := budget_ms - float(Time.get_ticks_usec() - start) / 1000.0
	if remaining > 0.0:
		_drain(int(Lane.STREAMING), remaining)
	FrameWorkBudget.charge(start)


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
