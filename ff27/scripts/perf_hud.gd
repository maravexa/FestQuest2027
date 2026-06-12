## PerfHud — a compact, always-on performance readout pinned to the top-right corner,
## toggled from the Dev Menu's Performance tab. Unlike OverworldPerformancePanel (the
## full profiler behind Pause → Performance) this overlay stays up during normal play,
## so frame costs can be watched while moving through the world.
##
## Shows the headline numbers at 4 Hz: FPS (colour-coded), frame time, measured GPU/CPU
## render time, draw calls, primitives, objects drawn, video memory and node count — the
## same Performance.* / RenderingServer reads the pause panel makes, duplicated here so
## neither owner depends on the other being open.
##
## Owned lazily by BuildModeController (which lives in the persistent shell), so the HUD
## survives map swaps and stays visible after leaving dev mode. Toggle state is
## session-only — it is never persisted.
class_name PerfHud
extends CanvasLayer

## Refresh period, seconds. 4 Hz is readable; per-frame would just flicker.
const REFRESH_INTERVAL: float = 0.25

## The rows shown, in display order: id + row label. Values land in _value_labels.
const _ROWS: Array[Dictionary] = [
	{"id": &"fps", "label": "FPS"},
	{"id": &"frame_ms", "label": "Frame"},
	{"id": &"gpu_ms", "label": "GPU"},
	{"id": &"cpu_render_ms", "label": "CPU render"},
	{"id": &"draw_calls", "label": "Draw calls"},
	{"id": &"primitives", "label": "Primitives"},
	{"id": &"objects", "label": "Objects"},
	{"id": &"video_mem", "label": "Video mem"},
	{"id": &"nodes", "label": "Nodes"},
]

## stat id (StringName) → its value Label, refreshed in place each tick.
var _value_labels: Dictionary = {}
var _fps_label: Label = null
var _refresh_accum: float = 0.0
## The viewport whose render-time measurement this HUD enabled, so hiding it can switch
## the measurement back off (it has a small constant cost when left running).
var _measured_viewport_rid: RID = RID()


func _ready() -> void:
	# Keep ticking (and rendering real numbers) even while the game tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 90
	_build_ui()
	visible = false


func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -250.0
	panel.offset_right = -12.0
	panel.offset_top = 12.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.09, 0.8)
	style.border_color = Color(0.3, 0.7, 0.85, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 1)
	panel.add_child(grid)

	for row: Dictionary in _ROWS:
		var name_label := Label.new()
		name_label.text = String(row["label"])
		name_label.add_theme_font_size_override("font_size", 13)
		name_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.72))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_label)
		var value_label := Label.new()
		value_label.text = "—"
		value_label.add_theme_font_size_override("font_size", 13)
		value_label.add_theme_color_override("font_color", Color.WHITE)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(value_label)
		_value_labels[StringName(row["id"])] = value_label
	_fps_label = _value_labels[&"fps"] as Label


## Shows or hides the HUD, switching the viewport's render-time measurement with it so
## the GPU/CPU numbers are real while shown and cost nothing while hidden.
func set_hud_visible(value: bool) -> void:
	if value == visible:
		return
	visible = value
	if value:
		var vp: Viewport = get_viewport()
		if vp:
			_measured_viewport_rid = vp.get_viewport_rid()
			RenderingServer.viewport_set_measure_render_time(_measured_viewport_rid, true)
		_refresh_accum = REFRESH_INTERVAL
	elif _measured_viewport_rid.is_valid():
		RenderingServer.viewport_set_measure_render_time(_measured_viewport_rid, false)
		_measured_viewport_rid = RID()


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
	# Colour the headline number: red when unplayable, yellow when below target, white when fine.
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
		_set_stat(&"gpu_ms", ("%.2f ms" % gpu_ms) if gpu_ms > 0.001 else "n/a")
		_set_stat(&"cpu_render_ms", "%.2f ms" % cpu_ms)
	_set_stat(&"draw_calls", "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	_set_stat(&"primitives", "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	_set_stat(&"objects", "%d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
	_set_stat(&"video_mem", "%.1f MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0)))
	_set_stat(&"nodes", "%d" % int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))


func _set_stat(id: StringName, text: String) -> void:
	(_value_labels[id] as Label).text = text
