class_name ScoreHistoryChart
extends Control
## Selectable score/rating history chart. Accepts normalized `{open, high, low, close, count}` samples
## and the legacy Elements `{score_before, score_low, score_high, score_after, match_count}` aliases.

signal point_selected(index: int)
signal sample_selected(sample_id: String)

const GOLD := Color("e8c77c")
const GRID := Color(0.55, 0.60, 0.70, 0.22)
const WIN := Color("67d47a")
const LOSS := Color("e5484d")
const LINE := &"line"
const CANDLE := &"candle"
const POINTS := &"points"

var entries: Array = []
var selected_index := -1
var chart_type: StringName = LINE
var empty_text := "No score history recorded yet."
var gain_color := WIN
var loss_color := LOSS
var neutral_color := GOLD
var _points := PackedVector2Array()
var _x_ranges: Array[Vector2] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	resized.connect(queue_redraw)


func set_entries(value: Array) -> void:
	entries = value.duplicate(true)
	selected_index = entries.size() - 1
	queue_redraw()


func set_chart_type(value: StringName) -> void:
	if value not in [LINE, CANDLE, POINTS]:
		return
	chart_type = value
	queue_redraw()


func select_point(index: int) -> void:
	if index < 0 or index >= entries.size():
		return
	selected_index = index
	queue_redraw()
	point_selected.emit(index)
	sample_selected.emit(str((entries[index] as Dictionary).get("id", index)))


func _before(entry: Dictionary) -> float:
	return float(entry.get("open", entry.get("score_before", 0)))


func _after(entry: Dictionary) -> float:
	return float(entry.get("close", entry.get("score_after", _before(entry))))


func _low(entry: Dictionary) -> float:
	return float(entry.get("low", entry.get("score_low", minf(_before(entry), _after(entry)))))


func _high(entry: Dictionary) -> float:
	return float(entry.get("high", entry.get("score_high", maxf(_before(entry), _after(entry)))))


func _count(entry: Dictionary) -> int:
	return maxi(1, int(entry.get("count", entry.get("match_count", 1))))


func _plot_rect() -> Rect2:
	return Rect2(Vector2(76, 28), Vector2(maxf(1.0, size.x - 104.0), maxf(1.0, size.y - 92.0)))


func _score_bounds() -> Vector2:
	if entries.is_empty():
		return Vector2(0, 10)
	var low := _low(entries[0])
	var high := _high(entries[0])
	for entry: Dictionary in entries:
		low = minf(low, _low(entry))
		high = maxf(high, _high(entry))
	if is_equal_approx(low, high):
		low -= 5
		high += 5
	var padding := maxf(2.0, ceilf((high - low) * 0.1))
	return Vector2(low - padding, high + padding)


func _score_y(score: float, plot: Rect2, bounds: Vector2) -> float:
	return plot.end.y - plot.size.y * ((score - bounds.x) / maxf(1.0, bounds.y - bounds.x))


func _rebuild_points(plot: Rect2, bounds: Vector2) -> void:
	_points = PackedVector2Array()
	_x_ranges.clear()
	var total := 0
	for entry: Dictionary in entries:
		total += _count(entry)
	var cursor := 0
	for entry: Dictionary in entries:
		var count := _count(entry)
		var x_start := float(entry.get("x_start", cursor + 1))
		var x_end := float(entry.get("x_end", cursor + count))
		# Use the represented interval midpoint so rollups occupy their honest place on the match axis.
		var midpoint := (x_start + x_end) * 0.5
		var ratio_x := midpoint / maxf(1.0, float(total))
		var px := plot.position.x + plot.size.x * ratio_x
		_points.append(Vector2(px, _score_y(_after(entry), plot, bounds)))
		var left := plot.position.x + plot.size.x * ((x_start - 1.0) / maxf(1.0, float(total)))
		var right := plot.position.x + plot.size.x * (x_end / maxf(1.0, float(total)))
		_x_ranges.append(Vector2(left, right))
		cursor += count


func _entry_color(entry: Dictionary) -> Color:
	var before := _before(entry)
	var after := _after(entry)
	return gain_color if after > before else loss_color if after < before else neutral_color


func _draw() -> void:
	var plot := _plot_rect()
	var bounds := _score_bounds()
	var font := get_theme_default_font()
	var font_size := 17
	for step: int in 5:
		var ratio := float(step) / 4.0
		var y := plot.end.y - plot.size.y * ratio
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), GRID, 1.0)
		var score := lerpf(bounds.x, bounds.y, ratio)
		draw_string(font, Vector2(8, y + 6), str(roundi(score)), HORIZONTAL_ALIGNMENT_RIGHT, 56, font_size, UITextStandard.COLOR_MUTED)
	draw_line(plot.position, Vector2(plot.position.x, plot.end.y), GOLD, 2.0)
	draw_line(Vector2(plot.position.x, plot.end.y), plot.end, GOLD, 2.0)
	_rebuild_points(plot, bounds)
	if _points.is_empty():
		draw_string(font, Vector2(plot.position.x, plot.get_center().y), empty_text,
			HORIZONTAL_ALIGNMENT_CENTER, plot.size.x, 22, UITextStandard.COLOR_MUTED)
		return
	if chart_type == CANDLE:
		_draw_candles(plot, bounds)
	elif chart_type == LINE:
		var previous := Vector2(plot.position.x, _score_y(_before(entries[0]), plot, bounds))
		for index: int in _points.size():
			draw_line(previous, _points[index], _entry_color(entries[index]), 3.0, true)
			previous = _points[index]
	for index: int in _points.size():
		var radius := 9.0 if index == selected_index else 6.0
		if index == selected_index:
			draw_circle(_points[index], radius + 4.0, Color.WHITE)
		draw_circle(_points[index], radius, _entry_color(entries[index]))
	var total_matches := 0
	for entry: Dictionary in entries:
		total_matches += _count(entry)
	draw_string(font, Vector2(plot.position.x, plot.end.y + 30), "MATCH 1", HORIZONTAL_ALIGNMENT_LEFT, 120, font_size, UITextStandard.COLOR_MUTED)
	draw_string(font, Vector2(plot.end.x - 160, plot.end.y + 30), "MATCH %d" % total_matches, HORIZONTAL_ALIGNMENT_RIGHT, 160, font_size, UITextStandard.COLOR_MUTED)


func _draw_candles(_plot: Rect2, bounds: Vector2) -> void:
	for index: int in entries.size():
		var entry: Dictionary = entries[index]
		var color := _entry_color(entry)
		var x := _points[index].x
		var width := clampf((_x_ranges[index].y - _x_ranges[index].x) * 0.58, 4.0, 28.0)
		var open_y := _score_y(_before(entry), _plot, bounds)
		var close_y := _points[index].y
		var low_y := _score_y(_low(entry), _plot, bounds)
		var high_y := _score_y(_high(entry), _plot, bounds)
		draw_line(Vector2(x, high_y), Vector2(x, low_y), color, 2.0)
		var top := minf(open_y, close_y)
		var height := maxf(2.0, absf(close_y - open_y))
		draw_rect(Rect2(Vector2(x - width * 0.5, top), Vector2(width, height)), color, true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _nearest_point(event.position, 18.0) >= 0 else Control.CURSOR_ARROW
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_select_at(event.position)
	elif event is InputEventScreenTouch and event.pressed:
		_select_at(event.position)
	elif event.is_action_pressed(&"ui_left"):
		select_point(maxi(0, selected_index - 1)); accept_event()
	elif event.is_action_pressed(&"ui_right"):
		select_point(mini(entries.size() - 1, selected_index + 1)); accept_event()
	elif event.is_action_pressed(&"ui_home") and not entries.is_empty():
		select_point(0); accept_event()
	elif event.is_action_pressed(&"ui_end") and not entries.is_empty():
		select_point(entries.size() - 1); accept_event()


func _select_at(position: Vector2) -> void:
	var index := _nearest_point(position, 24.0)
	if index >= 0:
		grab_focus()
		select_point(index)
		accept_event()


func _nearest_point(position: Vector2, radius: float) -> int:
	var nearest := -1
	var distance := radius
	for index: int in _points.size():
		var candidate := position.distance_to(_points[index])
		if candidate <= distance:
			distance = candidate
			nearest = index
	return nearest

