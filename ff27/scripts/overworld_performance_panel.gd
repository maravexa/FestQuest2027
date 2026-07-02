## OverworldPerformancePanel — the in-game GPU/CPU profiler reached from the Overworld
## pause menu's "Performance" button. Three sections:
##
##   1. Live render stats (FPS, measured GPU/CPU render time, draw calls, primitives,
##      memory…), refreshed while the panel is open — the game keeps rendering behind the
##      paused tree, so these are real numbers for the scene the player is looking at.
##   2. "Measure scene costs" — runs SceneCostProfiler's A/B attribution pass and lists
##      each content category's share of the frame, ranked, with percent bars. The ranking
##      is the contract (iGPU clocks wander between sample windows); absolute ms are
##      indicative. Results are also dumped via DebugLog ([PERF]) for pasting into PRs.
##   3. Debug draw toggles (Normal / Overdraw / Wireframe). These viewport modes are only
##      partially supported on the Compatibility renderer — if the view doesn't change,
##      the mode is unsupported on this driver; the toggle is then a harmless no-op.
##
## Pure view: built entirely in code on the shared MenuStyle chrome, hosted on the pause
## CanvasLayer (PROCESS_MODE_ALWAYS) so it runs while the game tree is paused. While a
## measure run is active, Back and Esc are locked so the run can't be abandoned with
## half the scene hidden (SceneCostProfiler restores everything itself on close()).
class_name OverworldPerformancePanel
extends Control

## Emitted when the player backs out (Back button or Esc while not measuring).
signal back_requested

## Live-stats refresh period, seconds. 4 Hz is readable; per-frame would just flicker.
const REFRESH_INTERVAL: float = 0.25
## Width of a full (100%) result bar, pixels.
const BAR_WIDTH: float = 220.0
const BAR_HEIGHT: float = 14.0

var _profiler: SceneCostProfiler = null
## stat id (StringName) → its value Label, refreshed in place each tick.
var _stat_values: Dictionary = {}
var _fps_label: Label = null
var _measure_button: Button = null
var _back_button: Button = null
var _progress_label: Label = null
var _results_box: VBoxContainer = null
var _refresh_accum: float = 0.0
## The viewport whose render time measurement this panel enabled, so close() can switch
## the measurement off again (it has a small constant cost when left running).
var _measured_viewport_rid: RID = RID()

## The live stats, in display order: id, row label, and how to format the value.
const _STAT_ROWS: Array[Dictionary] = [
	{"id": &"fps", "label": "FPS"},
	{"id": &"frame_ms", "label": "Frame time"},
	{"id": &"gpu_ms", "label": "GPU render"},
	{"id": &"cpu_render_ms", "label": "CPU render"},
	{"id": &"process_ms", "label": "Process"},
	{"id": &"physics_ms", "label": "Physics"},
	{"id": &"draw_calls", "label": "Draw calls"},
	{"id": &"primitives", "label": "Primitives (tris/lines)"},
	{"id": &"objects", "label": "Objects drawn"},
	{"id": &"video_mem", "label": "Video memory"},
	{"id": &"texture_mem", "label": "Texture memory"},
	{"id": &"buffer_mem", "label": "Buffer memory"},
	{"id": &"nodes", "label": "Scene tree nodes"},
	{"id": &"workers", "label": "Worker threads"},
]


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_profiler = SceneCostProfiler.new()
	_profiler.progress.connect(_on_profiler_progress)
	_profiler.completed.connect(_on_profiler_completed)
	add_child(_profiler)
	_build_ui()
	visible = false


func _build_ui() -> void:
	# Dimmed full-screen backdrop that swallows clicks so the menu behind stays inert (modal).
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(640, 0)
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Performance"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	vbox.add_child(title)

	# --- Live stats grid ---
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 2)
	vbox.add_child(grid)
	for row: Dictionary in _STAT_ROWS:
		var name_label := Label.new()
		name_label.text = String(row["label"])
		name_label.add_theme_font_size_override("font_size", 14)
		name_label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_label)
		var value_label := Label.new()
		value_label.text = "—"
		value_label.add_theme_font_size_override("font_size", 14)
		value_label.add_theme_color_override("font_color", Color.WHITE)
		grid.add_child(value_label)
		_stat_values[StringName(row["id"])] = value_label
	_fps_label = _stat_values[&"fps"] as Label

	var gpu_note := Label.new()
	gpu_note.text = "GPU render time reads 0 on drivers without GPU timer queries;\nmeasurements then fall back to whole-frame time (best read GPU-bound)."
	gpu_note.add_theme_font_size_override("font_size", 12)
	gpu_note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	vbox.add_child(gpu_note)

	vbox.add_child(HSeparator.new())

	# --- Scene-cost measurement ---
	_measure_button = Button.new()
	_measure_button.text = "Measure Scene Costs"
	MenuStyle.style_menu_button(_measure_button, 16, 280, 42)
	_measure_button.pressed.connect(_on_measure_pressed)
	var measure_row := HBoxContainer.new()
	measure_row.alignment = BoxContainer.ALIGNMENT_CENTER
	measure_row.add_child(_measure_button)
	vbox.add_child(measure_row)

	_progress_label = Label.new()
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress_label.add_theme_font_size_override("font_size", 13)
	_progress_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_progress_label.custom_minimum_size = Vector2(0, 18)
	vbox.add_child(_progress_label)

	_results_box = VBoxContainer.new()
	_results_box.add_theme_constant_override("separation", 4)
	vbox.add_child(_results_box)

	vbox.add_child(HSeparator.new())

	# --- Debug draw toggles ---
	var dd_row := HBoxContainer.new()
	dd_row.alignment = BoxContainer.ALIGNMENT_CENTER
	dd_row.add_theme_constant_override("separation", 12)
	vbox.add_child(dd_row)
	_add_debug_draw_button(dd_row, "Normal", Viewport.DEBUG_DRAW_DISABLED)
	_add_debug_draw_button(dd_row, "Overdraw", Viewport.DEBUG_DRAW_OVERDRAW)
	_add_debug_draw_button(dd_row, "Wireframe", Viewport.DEBUG_DRAW_WIREFRAME)

	var dd_note := Label.new()
	dd_note.text = "Debug draw modes are limited on the Compatibility renderer — if the view\ndoesn't change, the mode is unsupported here. Wireframe may need a scene reload."
	dd_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dd_note.add_theme_font_size_override("font_size", 12)
	dd_note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	vbox.add_child(dd_note)

	# --- Footer ---
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(footer)
	_back_button = Button.new()
	_back_button.text = "Back"
	MenuStyle.style_menu_button(_back_button, 16, 160, 42)
	MenuStyle.style_back_button(_back_button)
	_back_button.pressed.connect(_emit_back)
	footer.add_child(_back_button)


func _add_debug_draw_button(row: HBoxContainer, text: String, mode: Viewport.DebugDraw) -> void:
	var btn := Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 14, 130, 36)
	btn.pressed.connect(func() -> void: _set_debug_draw(mode))
	row.add_child(btn)


# ---------------------------------------------------------------------------
# Show / hide
# ---------------------------------------------------------------------------

## Opens the panel and switches on the viewport's render-time measurement (it stays on
## while the panel is open so the live GPU/CPU numbers and measure runs are real).
func open() -> void:
	var vp: Viewport = get_viewport()
	if vp:
		_measured_viewport_rid = vp.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(_measured_viewport_rid, true)
	# Wireframe debug draw only generates wireframes for meshes created after this flag is
	# set, so set it on open — already-loaded meshes may not show until a scene reload.
	RenderingServer.set_debug_generate_wireframes(true)
	_refresh_accum = REFRESH_INTERVAL
	visible = true


## Closes the panel: aborts any running measurement (restoring everything it hid),
## resets the debug draw mode, and switches the render-time measurement back off.
func close() -> void:
	_profiler.cancel()
	_measure_button.disabled = false
	_back_button.disabled = false
	_set_debug_draw(Viewport.DEBUG_DRAW_DISABLED)
	if _measured_viewport_rid.is_valid():
		RenderingServer.viewport_set_measure_render_time(_measured_viewport_rid, false)
		_measured_viewport_rid = RID()
	visible = false


# ---------------------------------------------------------------------------
# Live stats
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_accum += delta
	if _refresh_accum < REFRESH_INTERVAL:
		return
	_refresh_accum = 0.0
	_refresh_stats()


func _refresh_stats() -> void:
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	_set_stat(&"fps", "%.0f" % fps)
	# Color the headline number: red when unplayable, yellow when below target, white when fine.
	var fps_color: Color = Color.WHITE
	if fps < 30.0:
		fps_color = Color(0.9, 0.3, 0.25)
	elif fps < 60.0:
		fps_color = Color(0.95, 0.85, 0.4)
	_fps_label.add_theme_color_override("font_color", fps_color)
	_set_stat(&"frame_ms", "%.2f ms" % (1000.0 / maxf(1.0, fps)))

	if _measured_viewport_rid.is_valid():
		var gpu_ms: float = RenderingServer.viewport_get_measured_render_time_gpu(_measured_viewport_rid)
		var cpu_ms: float = RenderingServer.viewport_get_measured_render_time_cpu(_measured_viewport_rid)
		_set_stat(&"gpu_ms", ("%.2f ms" % gpu_ms) if gpu_ms > 0.001 else "n/a (no GPU timer)")
		_set_stat(&"cpu_render_ms", "%.2f ms" % cpu_ms)
	_set_stat(&"process_ms", "%.2f ms" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0))
	_set_stat(&"physics_ms", "%.2f ms" % (Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0))
	_set_stat(&"draw_calls", "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_set_stat(&"primitives", "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	_set_stat(&"objects", "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
	_set_stat(&"video_mem", _format_mb(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)))
	_set_stat(&"texture_mem", _format_mb(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)))
	_set_stat(&"buffer_mem", _format_mb(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)))
	_set_stat(&"nodes", "%d" % int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	# The live JobSystem pool sizes (streaming follows the Worker Threads video setting).
	_set_stat(&"workers", "%d streaming + %d minigame" % [JobSystem.streaming_workers, JobSystem.minigame_workers])


func _set_stat(id: StringName, text: String) -> void:
	(_stat_values[id] as Label).text = text


func _format_mb(bytes: float) -> String:
	return "%.1f MB" % (bytes / (1024.0 * 1024.0))


# ---------------------------------------------------------------------------
# Scene-cost measurement
# ---------------------------------------------------------------------------

func _on_measure_pressed() -> void:
	if _profiler.is_running:
		return
	_clear_results()
	# Locked until completion: abandoning a run mid-flight would leave the pause menu's
	# resume path racing the profiler's restore (close() handles the forced-teardown case).
	_measure_button.disabled = true
	_back_button.disabled = true
	_profiler.measure(get_viewport())


func _on_profiler_progress(step_label: String, step_index: int, step_count: int) -> void:
	_progress_label.text = "Measuring: %s (%d/%d)…" % [step_label, step_index, step_count]


func _on_profiler_completed(baseline_ms: float, unit: String, results: Array[Dictionary]) -> void:
	_measure_button.disabled = false
	_back_button.disabled = false
	_progress_label.text = "Scene baseline: %.2f %s" % [baseline_ms, unit]
	DebugLog.perf("[PERF] Scene cost baseline: %.2f %s" % [baseline_ms, unit])
	for row: Dictionary in results:
		_add_result_row(String(row["label"]), float(row["ms"]), float(row["percent"]), unit)
		DebugLog.perf("[PERF]   %-24s %6.2f %s  (%.0f%%)" % [
			String(row["label"]), float(row["ms"]), unit, float(row["percent"])])


func _add_result_row(label_text: String, ms: float, percent: float, unit: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = label_text
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.custom_minimum_size = Vector2(180, 0)
	row.add_child(name_label)

	# Percent bar: a fixed-width track with a gold fill sized to the category's share.
	var track := Control.new()
	track.custom_minimum_size = Vector2(BAR_WIDTH, BAR_HEIGHT)
	var track_bg := ColorRect.new()
	track_bg.color = Color(0.15, 0.15, 0.2, 0.9)
	track_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	track.add_child(track_bg)
	var fill := ColorRect.new()
	fill.color = MenuStyle.POPUP_BORDER_GOLD
	fill.position = Vector2.ZERO
	fill.size = Vector2(BAR_WIDTH * clampf(percent / 100.0, 0.0, 1.0), BAR_HEIGHT)
	track.add_child(fill)
	row.add_child(track)

	var value_label := Label.new()
	value_label.text = "%.2f %s (%.0f%%)" % [ms, unit, percent]
	value_label.add_theme_font_size_override("font_size", 14)
	value_label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	row.add_child(value_label)

	_results_box.add_child(row)


func _clear_results() -> void:
	for child: Node in _results_box.get_children():
		child.queue_free()


# ---------------------------------------------------------------------------
# Debug draw
# ---------------------------------------------------------------------------

func _set_debug_draw(mode: Viewport.DebugDraw) -> void:
	var vp: Viewport = get_viewport()
	if vp:
		vp.debug_draw = mode


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _emit_back() -> void:
	back_requested.emit()


## Esc backs out — except mid-measurement, where the run owns the panel (see
## _on_measure_pressed); the Esc is still swallowed so it can't resume the game beneath.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		if _profiler.is_running:
			return
		_emit_back()
