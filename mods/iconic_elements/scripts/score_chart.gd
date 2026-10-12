extends Control
## Draws bounded profile-local score samples as a line, candles, or unconnected points.

signal point_selected(index: int)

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
var _points: PackedVector2Array = PackedVector2Array()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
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

func _plot_rect() -> Rect2:
	return Rect2(Vector2(76, 28), Vector2(maxf(1.0, size.x - 104.0), maxf(1.0, size.y - 92.0)))

func _score_bounds() -> Vector2i:
	if entries.is_empty():
		return Vector2i(0, 10)
	var low := int(entries[0].get("score_low", entries[0].get("score_before", 0)))
	var high := int(entries[0].get("score_high", entries[0].get("score_after", 0)))
	for entry: Dictionary in entries:
		low = mini(low, int(entry.get("score_low", mini(int(entry.get("score_before", 0)), int(entry.get("score_after", 0))))))
		high = maxi(high, int(entry.get("score_high", maxi(int(entry.get("score_before", 0)), int(entry.get("score_after", 0))))))
	if low == high:
		low -= 5
		high += 5
	var padding := maxi(2, ceili(float(high - low) * 0.1))
	return Vector2i(low - padding, high + padding)

func _score_y(score: int, plot: Rect2, bounds: Vector2i) -> float:
	return plot.end.y - plot.size.y * (float(score - bounds.x) / maxf(1.0, float(bounds.y - bounds.x)))

func _rebuild_points(plot: Rect2, bounds: Vector2i) -> void:
	_points = PackedVector2Array()
	for index: int in entries.size():
		var ratio_x := (float(index) + (0.5 if chart_type == CANDLE else 1.0)) / float(entries.size())
		_points.append(Vector2(plot.position.x + plot.size.x * ratio_x,
			_score_y(int(entries[index].get("score_after", 0)), plot, bounds)))

func _entry_color(entry: Dictionary) -> Color:
	var before := int(entry.get("score_before", 0))
	var after := int(entry.get("score_after", before))
	return WIN if after > before else LOSS if after < before else GOLD

func _draw() -> void:
	var plot := _plot_rect()
	var bounds := _score_bounds()
	var font := get_theme_default_font()
	var font_size := 17
	for step: int in 5:
		var ratio := float(step) / 4.0
		var y := plot.end.y - plot.size.y * ratio
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), GRID, 1.0)
		var score := roundi(lerpf(float(bounds.x), float(bounds.y), ratio))
		draw_string(font, Vector2(8, y + 6), str(score), HORIZONTAL_ALIGNMENT_RIGHT, 56, font_size, Color("aeb7c9"))
	draw_line(plot.position, Vector2(plot.position.x, plot.end.y), GOLD, 2.0)
	draw_line(Vector2(plot.position.x, plot.end.y), plot.end, GOLD, 2.0)
	_rebuild_points(plot, bounds)
	if _points.is_empty():
		draw_string(font, Vector2(plot.position.x, plot.get_center().y), "No campaign matches recorded yet.", HORIZONTAL_ALIGNMENT_CENTER, plot.size.x, 22, Color("aeb7c9"))
		return
	if chart_type == CANDLE:
		_draw_candles(plot, bounds)
	elif chart_type == LINE:
		var previous := Vector2(plot.position.x, _score_y(int(entries[0].get("score_before", 0)), plot, bounds))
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
		total_matches += int(entry.get("match_count", 1))
	draw_string(font, Vector2(plot.position.x, plot.end.y + 30), "MATCH 1", HORIZONTAL_ALIGNMENT_LEFT, 120, font_size, Color("aeb7c9"))
	draw_string(font, Vector2(plot.end.x - 160, plot.end.y + 30), "MATCH %d" % total_matches, HORIZONTAL_ALIGNMENT_RIGHT, 160, font_size, Color("aeb7c9"))

func _draw_candles(plot: Rect2, bounds: Vector2i) -> void:
	var candle_width := clampf(plot.size.x / maxf(1.0, float(entries.size())) * 0.58, 4.0, 18.0)
	for index: int in entries.size():
		var entry: Dictionary = entries[index]
		var color := _entry_color(entry)
		var x := _points[index].x
		var open_y := _score_y(int(entry.get("score_before", 0)), plot, bounds)
		var close_y := _points[index].y
		var low_y := _score_y(int(entry.get("score_low", mini(int(entry.get("score_before", 0)), int(entry.get("score_after", 0))))), plot, bounds)
		var high_y := _score_y(int(entry.get("score_high", maxi(int(entry.get("score_before", 0)), int(entry.get("score_after", 0))))), plot, bounds)
		draw_line(Vector2(x, high_y), Vector2(x, low_y), color, 2.0)
		var top := minf(open_y, close_y)
		var height := maxf(2.0, absf(close_y - open_y))
		draw_rect(Rect2(Vector2(x - candle_width * 0.5, top), Vector2(candle_width, height)), color, true)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _nearest_point(event.position, 18.0) >= 0 else Control.CURSOR_ARROW
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var index := _nearest_point(event.position, 22.0)
		if index >= 0:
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
