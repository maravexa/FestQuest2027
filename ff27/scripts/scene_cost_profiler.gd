## SceneCostProfiler — A/B GPU-cost attribution for the pause menu's Performance panel.
## Godot exposes no per-object GPU breakdown at runtime, but it does measure a viewport's
## real GPU frame time (RenderingServer.viewport_get_measured_render_time_gpu). So this
## node attributes cost by experiment: while the game is paused but still rendering, it
## hides one content category at a time (the ProfilerGroups node groups, plus fog / glow /
## sky toggled on the Environment), samples the average GPU time over a window of frames,
## restores the category, and reports each category's GPU-ms delta against the baseline.
##
## Everything is paced by `await RenderingServer.frame_post_draw`, which fires once per
## rendered frame regardless of the paused scene tree — never _process or tree timers.
## Pausing is what makes the experiment clean: DayNightCycle (which rewrites Environment
## properties every physics frame) and all gameplay/physics are frozen, so nothing fights
## the toggles mid-measurement, and hiding interactable scenery can't fire Area3D signals.
##
## On some GL drivers the GPU timer query is unsupported and the measured GPU time reads
## 0; the run then falls back to wall-clock frame time (unit "frame ms"). With vsync on,
## frame time saturates at the refresh interval, so the fallback is only meaningful when
## the game is GPU-bound — which is exactly the situation worth profiling.
class_name SceneCostProfiler
extends Node

## Step-by-step run feedback for the panel's progress label (1-based step over step_count).
signal progress(step_label: String, step_index: int, step_count: int)
## Final ranked breakdown. `baseline_ms` is the untouched scene's average cost, `unit` is
## "GPU ms" or "frame ms" (the fallback), and `results` rows are
## { "label": String, "ms": float, "percent": float } sorted by descending ms — including
## a trailing "Unattributed" row for the remainder no category accounts for.
signal completed(baseline_ms: float, unit: String, results: Array[Dictionary])

## Frames skipped after each toggle so the renderer settles (culling, buffered frames)
## before sampling starts, and the frames averaged per sample window.
const WARMUP_FRAMES: int = 8
const SAMPLE_FRAMES: int = 24

## True from measure() entry until completion or cancel(). The panel disables its Back
## and Measure buttons off this so a run can't be re-entered or abandoned half-hidden.
var is_running: bool = false

var _viewport_rid: RID = RID()
## The category currently hidden: [{ "node": Node3D, "was_visible": bool }], so restore
## puts back the exact prior state (a harvested bush legitimately hides sub-nodes; we only
## touch spawned roots, but snapshotting is the defensive contract).
var _hidden: Array[Dictionary] = []
## The Environment under experiment and the property snapshot to restore it from.
var _env: Environment = null
var _env_snapshot: Dictionary = {}


func _init() -> void:
	# Lives under the pause CanvasLayer; must keep running while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS


## Runs the full attribution pass against `viewport`'s scene. Async — connect to
## `progress` / `completed` rather than awaiting the call. No-op if already running.
func measure(viewport: Viewport) -> void:
	if is_running or viewport == null:
		return
	is_running = true
	_viewport_rid = viewport.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_viewport_rid, true)
	_env = _resolve_environment(viewport)

	var node_categories: Array[Dictionary] = ProfilerGroups.categories()
	var env_categories: Array[StringName] = _env_category_ids()
	var step_count: int = 1 + node_categories.size() + env_categories.size()
	var step: int = 1

	progress.emit("Baseline", step, step_count)
	var baseline: Dictionary = await _sample_window()
	if not is_running:
		return
	# GPU timer queries are unsupported on some GL drivers (the measured time reads ~0);
	# fall back to wall-clock frame time so the run still ranks categories.
	var use_gpu: bool = float(baseline["gpu_ms"]) > 0.001
	var unit: String = "GPU ms" if use_gpu else "frame ms"
	var baseline_ms: float = float(baseline["gpu_ms"] if use_gpu else baseline["frame_ms"])

	var results: Array[Dictionary] = []
	var attributed_ms: float = 0.0

	for category: Dictionary in node_categories:
		step += 1
		progress.emit(String(category["label"]), step, step_count)
		_hide_group(StringName(category["group"]))
		var sample: Dictionary = await _sample_window()
		_restore_hidden()
		if not is_running:
			return
		var sample_ms: float = float(sample["gpu_ms"] if use_gpu else sample["frame_ms"])
		# Clamp noise: a hidden category can't legitimately cost negative time.
		var delta: float = maxf(0.0, baseline_ms - sample_ms)
		attributed_ms += delta
		results.append({"label": String(category["label"]), "ms": delta})

	for env_id: StringName in env_categories:
		step += 1
		progress.emit(_env_category_label(env_id), step, step_count)
		_apply_env_category(env_id)
		var sample: Dictionary = await _sample_window()
		_restore_env()
		if not is_running:
			return
		var sample_ms: float = float(sample["gpu_ms"] if use_gpu else sample["frame_ms"])
		var delta: float = maxf(0.0, baseline_ms - sample_ms)
		attributed_ms += delta
		results.append({"label": _env_category_label(env_id), "ms": delta})

	results.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return float(a["ms"]) > float(b["ms"]))
	results.append({"label": "Unattributed", "ms": maxf(0.0, baseline_ms - attributed_ms)})
	for row: Dictionary in results:
		row["percent"] = (float(row["ms"]) / baseline_ms * 100.0) if baseline_ms > 0.001 else 0.0

	is_running = false
	completed.emit(baseline_ms, unit, results)


## Aborts a run and restores everything it had hidden or toggled. Safe to call when idle.
## The pending awaits inside measure() notice `is_running == false` and bail without
## touching the scene again (their restore calls are idempotent no-ops by then).
func cancel() -> void:
	is_running = false
	_restore_all()


func _exit_tree() -> void:
	# Never leave the world half-hidden, whatever tears the panel down mid-run.
	cancel()


# ---------------------------------------------------------------------------
# Sampling
# ---------------------------------------------------------------------------

## Averages the viewport's measured GPU time — and the wall-clock frame time, for the
## driver-fallback — over SAMPLE_FRAMES frames after WARMUP_FRAMES settle frames.
## Returns { "gpu_ms": float, "frame_ms": float }; zeros when the run was cancelled.
func _sample_window() -> Dictionary:
	for _i: int in range(WARMUP_FRAMES):
		await RenderingServer.frame_post_draw
		if not is_running:
			return {"gpu_ms": 0.0, "frame_ms": 0.0}
	var gpu_total_ms: float = 0.0
	var start_usec: int = Time.get_ticks_usec()
	for _i: int in range(SAMPLE_FRAMES):
		await RenderingServer.frame_post_draw
		if not is_running:
			return {"gpu_ms": 0.0, "frame_ms": 0.0}
		gpu_total_ms += RenderingServer.viewport_get_measured_render_time_gpu(_viewport_rid)
	var elapsed_ms: float = float(Time.get_ticks_usec() - start_usec) / 1000.0
	return {
		"gpu_ms": gpu_total_ms / float(SAMPLE_FRAMES),
		"frame_ms": elapsed_ms / float(SAMPLE_FRAMES),
	}


# ---------------------------------------------------------------------------
# Node-group categories
# ---------------------------------------------------------------------------

## Hides every Node3D in `group`, snapshotting each node's prior visibility into _hidden.
func _hide_group(group: StringName) -> void:
	_restore_hidden()
	for node: Node in get_tree().get_nodes_in_group(group):
		if node is Node3D:
			var node_3d: Node3D = node
			_hidden.append({"node": node_3d, "was_visible": node_3d.visible})
			node_3d.visible = false


## Restores the currently hidden category from its snapshot. Idempotent: restoring
## clears the snapshot, so a second call (cancel racing the measure loop) does nothing.
func _restore_hidden() -> void:
	for entry: Dictionary in _hidden:
		var node: Node3D = entry["node"]
		if is_instance_valid(node):
			node.visible = bool(entry["was_visible"])
	_hidden.clear()


# ---------------------------------------------------------------------------
# Environment pseudo-categories (not node groups — toggled on the Environment)
# ---------------------------------------------------------------------------

const _ENV_FOG: StringName = &"fog"
const _ENV_GLOW: StringName = &"glow"
const _ENV_SKY: StringName = &"sky"


## The Environment toggles measured after the node groups. Empty when the viewport has
## no Environment to experiment on.
func _env_category_ids() -> Array[StringName]:
	if _env == null:
		return []
	return [_ENV_FOG, _ENV_GLOW, _ENV_SKY]


func _env_category_label(env_id: StringName) -> String:
	match env_id:
		_ENV_FOG:
			return "Fog"
		_ENV_GLOW:
			return "Glow / Bloom"
		_ENV_SKY:
			return "Sky"
	return String(env_id)


## Snapshots the Environment properties a category touches, then applies the toggle.
func _apply_env_category(env_id: StringName) -> void:
	_restore_env()
	match env_id:
		_ENV_FOG:
			_env_snapshot = {"fog_enabled": _env.fog_enabled}
			_env.fog_enabled = false
		_ENV_GLOW:
			_env_snapshot = {"glow_enabled": _env.glow_enabled}
			_env.glow_enabled = false
		_ENV_SKY:
			_env_snapshot = {
				"background_mode": _env.background_mode,
				"background_color": _env.background_color,
			}
			# A flat fog-colored backdrop stands in for the procedural sky, so the delta
			# is the sky shader's cost rather than a lighting change artifact.
			_env.background_mode = Environment.BG_COLOR
			_env.background_color = _env.fog_light_color


## Restores the Environment from the last snapshot. Idempotent like _restore_hidden.
## (DayNightCycle also rewrites the time-varying properties on the next unpaused frame,
## but exact-snapshot restore keeps its KEY_G fog debug toggle's intent intact.)
func _restore_env() -> void:
	if _env != null:
		for key: String in _env_snapshot:
			_env.set(key, _env_snapshot[key])
	_env_snapshot.clear()


func _restore_all() -> void:
	_restore_hidden()
	_restore_env()


## The Environment the viewport is actually rendering with — whichever WorldEnvironment
## registered it on the 3D world (per-map override or the overworld shell's).
func _resolve_environment(viewport: Viewport) -> Environment:
	var world: World3D = viewport.find_world_3d()
	return world.environment if world else null
