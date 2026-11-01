extends Node
## Shared score-history schema, retention, chart input and responsive overlay contracts.

const Model = preload("res://shared/util/score_history.gd")
const Retention = preload("res://shared/util/score_history_retention.gd")
const Chart = preload("res://shared/ui/charts/score_history_chart.gd")
const Overlay = preload("res://shared/ui/score_history_overlay.gd")

var failures := 0


func check(label: String, condition: bool) -> void:
	print(("  ok   " if condition else "  FAIL ") + label)
	if not condition:
		failures += 1


func _ready() -> void:
	var legacy := [
		{"kind": "rollup", "match_count": 4, "wins": 3, "losses": 1,
			"score_before": 0, "score_after": 6, "score_low": -2, "score_high": 8},
		{"kind": "detail", "match_id": "m5", "match_count": 1, "won": false,
			"score_before": 6, "score_delta": -3, "score_after": 3, "settled_at": 1},
	]
	var series: Dictionary = Model.from_legacy(legacy, 3, "Rating")
	check("legacy history normalizes to a valid versioned series", Model.validate(series).is_empty())
	check("represented ranges preserve unequal rollup spans",
		series.represented_count == 5 and series.samples[0].x_start == 1
		and series.samples[0].x_end == 4 and series.samples[1].x_start == 5)
	var broken := series.duplicate(true)
	broken.samples[1].open = 999
	check("continuity validation rejects disconnected samples", not Model.validate(broken).is_empty())

	var detailed: Array = []
	for index: int in 8:
		detailed.append({"kind": "detail", "match_count": 1, "won": index % 2 == 0,
			"score_before": index, "score_delta": 1, "score_after": index + 1})
	var compacted: Dictionary = Retention.compact(detailed, [], 2, 3, 2)
	check("retention keeps configured detail and point windows",
		compacted.history.size() == 5
		and str(compacted.history[2].kind) == "point"
		and str(compacted.history[3].kind) == "detail")
	check("retention preserves represented match totals",
		compacted.represented_count == 8 and compacted.archive.size() <= 2)

	var chart: Control = Chart.new()
	chart.size = Vector2(900, 360)
	add_child(chart)
	chart.set_entries(series.samples)
	chart._rebuild_points(chart._plot_rect(), chart._score_bounds())
	check("chart positions rollups on the represented-match axis",
		chart._points.size() == 2 and chart._points[0].x < chart._points[1].x
		and chart._x_ranges[0].y - chart._x_ranges[0].x > chart._x_ranges[1].y - chart._x_ranges[1].x)
	var selected: Array[int] = []
	chart.point_selected.connect(func(index: int) -> void: selected.append(index))
	chart.selected_index = 0
	var right := InputEventAction.new()
	right.action = &"ui_right"
	right.pressed = true
	chart._gui_input(right)
	check("chart supports keyboard/controller point selection", selected == [1])
	var many: Array = []
	for index in 5000:
		many.append({"id": str(index), "count": 1, "x_start": index + 1, "x_end": index + 1,
			"open": index % 17, "close": (index + 1) % 17})
	var started := Time.get_ticks_usec()
	chart.set_entries(many)
	chart._rebuild_points(chart._plot_rect(), chart._score_bounds())
	print("CHART 5000 samples setup/rebuild ms: ", (Time.get_ticks_usec() - started) / 1000.0)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = chart.size / 2
	chart._gui_input(wheel)
	check("wheel zoom narrows match domain", chart.view_end - chart.view_start < 5000)
	var old_start: float = chart.view_start
	chart.pan_pixels(-50)
	check("pan moves domain while retaining bounds", chart.view_start > old_start and chart.view_end <= 5000)
	var first := InputEventScreenTouch.new()
	first.index = 0; first.position = Vector2(300, 150); first.pressed = true
	chart._gui_input(first)
	var second := InputEventScreenTouch.new()
	second.index = 1; second.position = Vector2(500, 150); second.pressed = true
	chart._gui_input(second)
	var span: float = chart.view_end - chart.view_start
	var drag := InputEventScreenDrag.new()
	drag.index = 1; drag.position = Vector2(600, 150); drag.relative = Vector2(100, 0)
	chart._gui_input(drag)
	check("two-finger pinch narrows domain", chart.view_end - chart.view_start < span)
	var selected_before := selected.size()
	first.pressed = false; second.pressed = false
	chart._gui_input(first); chart._gui_input(second)
	check("pinch release does not select a point", selected.size() == selected_before)
	chart.reset_view()
	check("fit clears gesture state and restores full domain", chart.view_start == 0 and chart.view_end == 5000 and chart._touches.is_empty())
	chart.set_entries([many[4999]])
	check("filtered late sample fits its real match ordinal", chart.view_start == 4999 and chart.view_end == 5000)
	chart.zoom_at(10, Vector2.ZERO)
	check("single sample zoom remains finite", is_finite(chart.view_start) and chart.view_end > chart.view_start)
	chart.set_entries([])
	chart.zoom_at(10, Vector2.ZERO)
	check("empty history zoom remains finite", is_finite(chart.view_end) and chart.view_end > chart.view_start)
	started = Time.get_ticks_usec()
	chart.set_entries(many.slice(0, 1100))
	chart._rebuild_points(chart._plot_rect(), chart._score_bounds())
	print("CHART 1100 samples setup/rebuild ms: ", (Time.get_ticks_usec() - started) / 1000.0)
	var tap := InputEventScreenTouch.new()
	tap.index = 0; tap.position = chart._points[500]; tap.pressed = true
	chart._gui_input(tap)
	tap.pressed = false; chart._gui_input(tap)
	check("native touch tap selects actual sample", chart.selected_index == 500)
	var magnify := InputEventMagnifyGesture.new()
	magnify.position = chart.size * 0.5; magnify.factor = 2.0
	chart._gui_input(magnify)
	check("trackpad magnification zooms", is_equal_approx(chart.view_end - chart.view_start, 550.0))
	var pressed := InputEventMouseButton.new()
	pressed.button_index = MOUSE_BUTTON_LEFT; pressed.pressed = true; pressed.position = Vector2(300, 100)
	chart._gui_input(pressed)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(380, 100); motion.relative = Vector2(80, 0)
	chart._gui_input(motion)
	pressed.pressed = false; pressed.position = motion.position
	chart._gui_input(pressed)
	check("mouse drag does not select", chart.selected_index == 500)
	if DisplayServer.get_name() != "headless":
		var intervals: Array[float] = []
		for frame in 60:
			started = Time.get_ticks_usec()
			chart.pan_pixels(2.0 if frame < 30 else -2.0)
			await RenderingServer.frame_post_draw
			intervals.append((Time.get_ticks_usec() - started) / 1000.0)
		intervals.sort()
		print("CHART 1100 rendered pan frame interval median/p95/max ms: ", intervals[30], "/", intervals[56], "/", intervals[59])
	chart.queue_free()
	await get_tree().process_frame

	var host := Control.new()
	host.size = Vector2(1024, 600)
	add_child(host)
	var overlay: Control = Overlay.new()
	overlay.set_series(series, {"title": "RATING HISTORY", "value_label": "Rating"})
	host.add_child(overlay)
	await get_tree().process_frame
	await get_tree().process_frame
	check("short landscape retains readable side-by-side details", not overlay._content.vertical)
	check("score overlay renders configured vocabulary and current value",
		overlay._title.text == "RATING HISTORY" and overlay._value_readout.text == "RATING: 3")
	host.size = Vector2(1280, 720)
	overlay.size = host.size
	overlay._layout_responsive()
	check("score overlay uses side-by-side detail layout when space permits", not overlay._content.vertical)
	var dated := series.duplicate(true)
	dated.samples[1].timestamp = 1000000
	overlay.set_series(dated)
	overlay._period_days = 1
	overlay._apply_period(1000001)
	check("date filter excludes undated rollup without inventing dates", overlay._chart.entries.size() == 1 and overlay._chart.entries[0].timestamp == 1000000 and overlay._filter_note.text.contains("excluded"))
	check("filtered details preserve original match identity", overlay._result_heading.text == "MATCH 5")
	overlay._apply_period(2000000)
	check("empty period clears details", overlay._chart.entries.is_empty() and overlay._result_body.text.contains("No dated"))
	overlay._period_days = 0
	overlay._apply_period(2000000)
	check("All restores undated legacy history", overlay._chart.entries.size() == 2 and overlay.series.samples[0].timestamp == 0)
	if DisplayServer.get_name() != "headless":
		var visual: Array = []
		for index in 100:
			visual.append({"kind": "detail", "match_count": 1, "score_before": index * 2,
				"score_after": index * 2 + 2, "score_delta": 2, "won": true,
				"settled_at": int(Time.get_unix_time_from_system()) - (100 - index) * 3600})
		overlay.set_series(Model.from_legacy(visual, 200, "Rating"))
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		get_window().content_scale_size = Vector2i.ZERO
		for dimensions in [Vector2i(1280, 720), Vector2i(960, 540), Vector2i(600, 900)]:
			get_window().size = dimensions
			host.size = Vector2(dimensions)
			overlay.size = host.size
			overlay._layout_responsive()
			for frame in 5: await get_tree().process_frame
			check("chart controls/details fit viewport %s" % dimensions,
				overlay._details.get_global_rect().end.y <= dimensions.y and overlay._chart.get_global_rect().end.x <= dimensions.x)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir() + "/chart-%dx%d.png" % [dimensions.x, dimensions.y])
	var closed_count := [0]
	overlay.closed.connect(func() -> void: closed_count[0] += 1)
	overlay._close(); overlay._close()
	check("repeated close emits once", closed_count[0] == 1)
	host.queue_free()
	await get_tree().process_frame

	print("SCORE HISTORY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

