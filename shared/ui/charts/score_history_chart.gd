class_name ScoreHistoryChart
extends Control
## Selectable score/rating history chart. Accepts normalized `{open, high, low, close, count}` samples
## and the legacy Elements `{score_before, score_low, score_high, score_after, match_count}` aliases.

signal point_selected(index: int)
signal sample_selected(sample_id: String)
signal bucket_selected(sample: Dictionary)
signal range_selected(from_time: float, until_time: float)

var continuous_candles := false
var time_axis := false
var _use_time := false
var _time_origin := 0.0
var _selection_end := Vector2.ZERO
var _pan_drag := false
var display_entries: Array = []
var _display_points := PackedVector2Array()
var _display_ranges: Array[Vector2] = []

const GOLD := Color("e8c77c")
const GRID := Color(0.55, 0.60, 0.70, 0.22)
const WIN := Color("67d47a")
const LOSS := Color("e5484d")
var axis_font_size := 17
var _y_tick := 2.0
const LINE := &"line"
const CANDLE := &"candle"
const POINTS := &"points"

var entries: Array = []
var selected_index := -1
var chart_type: StringName = LINE
var axis_label := "MATCH"
var empty_text := "No score history recorded yet."
var gain_color := WIN
var loss_color := LOSS
var neutral_color := GOLD
var view_start := 0.0
var view_end := 1.0
var _dragging := false
var _drag_origin := Vector2.ZERO
var _drag_distance := 0.0
var _touches: Dictionary = {}
var _touch_gesture := false

var _points := PackedVector2Array()
var _x_ranges: Array[Vector2] = []


func _ready() -> void:
	set_meta("owns_touch_gestures", true)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	resized.connect(queue_redraw)
	clip_contents = true


func set_entries(value: Array) -> void:
	entries = value.duplicate(true)
	_use_time = time_axis and not entries.is_empty()
	var previous := 0
	for entry: Dictionary in entries:
		var stamp := int(entry.get("timestamp", 0))
		if stamp <= 0 or stamp < previous: _use_time = false
		previous = stamp
	_time_origin = float(entries[0].get("timestamp", 0)) if _use_time else 0.0
	selected_index = entries.size() - 1
	reset_view()


func extent() -> float:
	if _use_time: return maxf(1.0, float(entries.back().get("timestamp_end", entries.back().timestamp)) - _time_origin + 1.0)
	var total := 0.0
	for entry: Dictionary in entries:
		total = maxf(total + float(_count(entry)) if not entry.has("x_end") else float(entry.x_end), total)
	return maxf(1.0, total)

func domain_start() -> float:
	return 0.0 if _use_time else maxf(0.0, float(entries[0].get("x_start", 1)) - 1.0) if not entries.is_empty() else 0.0

func reset_view() -> void:
	view_start = domain_start()
	view_end = extent()
	_dragging = false
	_touches.clear()
	_touch_gesture = false
	queue_redraw()

func zoom_at(factor: float, position: Vector2) -> void:
	var plot := _plot_rect()
	var ratio := clampf((position.x - plot.position.x) / plot.size.x, 0.0, 1.0)
	var span := view_end - view_start
	var anchor := view_start + ratio * span
	var next_span := clampf(span / maxf(factor, 0.01), minf(2.0, extent() - domain_start()), extent() - domain_start())
	view_start = clampf(anchor - ratio * next_span, domain_start(), extent() - next_span)
	view_end = view_start + next_span
	queue_redraw()

func pan_pixels(distance: float) -> void:
	var span := view_end - view_start
	view_start = clampf(view_start - distance / _plot_rect().size.x * span, domain_start(), extent() - span)
	view_end = view_start + span
	queue_redraw()

func _visible_point(index: int) -> bool:
	return index >= 0 and index < _points.size() and _plot_rect().grow(0.5).has_point(_points[index])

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
	var left := maxf(76.0, axis_font_size * 4.5)
	return Rect2(Vector2(left, 28), Vector2(maxf(1.0, size.x - left - 28.0), maxf(1.0, size.y - 92.0)))


func _interval(entry: Dictionary, cursor: int = 0) -> Array:
	if _use_time:
		var start := float(entry.get("timestamp_start", entry.timestamp)) - _time_origin
		return [start, maxf(start + 1.0, float(entry.get("timestamp_end", entry.timestamp)) - _time_origin)]
	return [float(entry.get("x_start", cursor + 1)) - 1.0, float(entry.get("x_end", cursor + _count(entry)))]


static func nice_step(value: float) -> float:
	var power := pow(10.0, floor(log(maxf(value, 0.000001)) / log(10.0)))
	var fraction := value / power
	for multiple: float in [1.0, 2.0, 5.0, 10.0]:
		if fraction <= multiple: return maxf(1.0, multiple * power)
	return maxf(1.0, power * 10.0)


func _score_bounds() -> Vector2:
	_y_tick = 2.0
	if entries.is_empty(): return Vector2(0, 10)
	var low := INF
	var high := -INF
	var cursor := 0
	var use_buckets := continuous_candles and _use_time
	var samples := _aggregate_visible() if use_buckets else entries
	for entry: Dictionary in samples:
		if not use_buckets:
			var interval := _interval(entry, cursor)
			cursor += _count(entry)
			if interval[1] < view_start or interval[0] > view_end: continue
		low = minf(low, _low(entry)); high = maxf(high, _high(entry))
	if not is_finite(low): return Vector2(0, 10)
	if is_equal_approx(low, high): low -= 2; high += 2
	var step := nice_step((high - low) / 4.0)
	_y_tick = step
	return Vector2(floor(low / step) * step, ceil(high / step) * step)


## Derive bounded display buckets from the selected domain; saved observations stay untouched.
func _aggregate_visible() -> Array:
	var result: Array = []
	var budget := maxi(2, int(_plot_rect().size.x / 24.0))
	var width := (view_end - view_start) / budget
	if _use_time:
		for seconds: int in [1,5,10,30,60,300,900,1800,3600,10800,21600,43200,86400,604800,2592000,31536000]:
			if seconds >= width: width = seconds; break
	else: width = maxf(1.0, ceil(width))
	var last_key := -INF
	var cursor := 0
	for index: int in entries.size():
		var entry: Dictionary = entries[index]
		var interval := _interval(entry, cursor)
		cursor += _count(entry)
		if interval[1] < view_start or interval[0] > view_end: continue
		var midpoint := (float(interval[0]) + float(interval[1])) * 0.5
		var key := floorf((midpoint + _time_origin) / width)
		if result.is_empty() or key != last_key:
			var bucket := entry.duplicate(true)
			bucket["period_key"] = key
			bucket["open"] = _before(entry); bucket["close"] = _after(entry)
			bucket["low"] = _low(entry); bucket["high"] = _high(entry)
			bucket["count"] = _count(entry)
			bucket["source_indices"] = [index]
			bucket["axis_start"] = interval[0]; bucket["axis_end"] = interval[1]
			result.append(bucket)
		else:
			var bucket: Dictionary = result.back()
			bucket.close = _after(entry); bucket.high = maxf(bucket.high, _high(entry)); bucket.low = minf(bucket.low, _low(entry))
			bucket.count += _count(entry); bucket.source_indices.append(index)
			bucket["x_end"] = entry.get("x_end", cursor); bucket.axis_end = interval[1]
			bucket["timestamp_end"] = entry.get("timestamp_end", entry.get("timestamp", 0))
			bucket["display_aggregate"] = true
		last_key = key
	if continuous_candles and _use_time and not entries.is_empty():
		var periods: Dictionary = {}
		for bucket: Dictionary in result:
			periods[int(bucket.period_key)] = bucket
		var carry := _before(entries[0])
		for entry: Dictionary in entries:
			if float(entry.get("timestamp_end",entry.get("timestamp",0))) < view_start + _time_origin: carry = _after(entry)
		result = []
		var first_period := floori((view_start+_time_origin)/width)
		var last_period := ceili((view_end+_time_origin)/width)-1
		for period: int in range(first_period,last_period+1):
			var bucket: Dictionary = periods.get(period, {"open":carry,"high":carry,"low":carry,"close":carry,"count":0,"source_indices":[],"carry_forward":true})
			bucket.axis_start = period*width-_time_origin
			bucket.axis_end = (period+1)*width-_time_origin
			bucket.display_aggregate = true
			carry = float(bucket.close)
			result.append(bucket)
	for bucket: Dictionary in result: bucket["delta"] = float(bucket.close) - float(bucket.open)
	return result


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
		var interval := _interval(entry, cursor)
		var x_start := float(interval[0]) + (0.0 if _use_time else 1.0)
		var x_end := float(interval[1])
		# Use the represented interval midpoint so rollups occupy their honest place on the match axis.
		var midpoint := (x_start + x_end) * 0.5
		var ratio_x := (midpoint - view_start) / maxf(0.001, view_end - view_start)
		var px := plot.position.x + plot.size.x * ratio_x
		_points.append(Vector2(px, _score_y(_after(entry), plot, bounds)))
		var left := plot.position.x + plot.size.x * ((float(interval[0]) - view_start) / maxf(0.001, view_end - view_start))
		var right := plot.position.x + plot.size.x * ((x_end - view_start) / maxf(0.001, view_end - view_start))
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
	var font_size := axis_font_size
	var tick := _y_tick
	for step: int in range(int(round((bounds.y - bounds.x) / tick)) + 1):
		var ratio := float(step) * tick / maxf(1.0, bounds.y - bounds.x)
		var y := plot.end.y - plot.size.y * ratio
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), GRID, 1.0)
		var score := lerpf(bounds.x, bounds.y, ratio)
		draw_string(font, Vector2(8, y + 6), str(roundi(score)), HORIZONTAL_ALIGNMENT_RIGHT, plot.position.x - 20, font_size, UITextStandard.COLOR_MUTED)
	draw_line(plot.position, Vector2(plot.position.x, plot.end.y), GOLD, 2.0)
	draw_line(Vector2(plot.position.x, plot.end.y), plot.end, GOLD, 2.0)
	_rebuild_points(plot, bounds)
	display_entries = _aggregate_visible()
	_display_points = PackedVector2Array()
	_display_ranges.clear()
	for bucket: Dictionary in display_entries:
		var left := plot.position.x + plot.size.x * ((float(bucket.axis_start) - view_start) / maxf(0.001, view_end - view_start))
		var right := plot.position.x + plot.size.x * ((float(bucket.axis_end) - view_start) / maxf(0.001, view_end - view_start))
		if continuous_candles and _use_time:
			left = maxf(left,plot.position.x); right = minf(right,plot.end.x)
		_display_points.append(Vector2((left + right) * 0.5, _score_y(_after(bucket), plot, bounds)))
		_display_ranges.append(Vector2(left, right))
	if _display_points.is_empty():
		draw_string(font, Vector2(plot.position.x, plot.get_center().y), empty_text,
			HORIZONTAL_ALIGNMENT_CENTER, plot.size.x, 22, UITextStandard.COLOR_MUTED)
		return
	if chart_type == CANDLE:
		_draw_candles(plot, bounds)
	elif chart_type == LINE:
		var previous := Vector2(_display_ranges[0].x, _score_y(_before(display_entries[0]), plot, bounds))
		for index: int in _display_points.size():
			_draw_segment(previous, _display_points[index], _entry_color(display_entries[index]), plot)
			previous = _display_points[index]
	for index: int in _display_points.size():
		var point := _display_points[index]
		if not plot.grow(0.5).has_point(point): continue
		var selected: bool = selected_index in display_entries[index].source_indices
		if selected: draw_circle(point, 7.0, Color.WHITE)
		if chart_type != CANDLE: draw_circle(point, 4.0, _entry_color(display_entries[index]))
	var first_label := _axis_text(view_start)
	var last_label := _axis_text(view_end)
	draw_string(font, Vector2(plot.position.x, plot.end.y + 30), first_label, HORIZONTAL_ALIGNMENT_LEFT, plot.size.x * 0.5, font_size, UITextStandard.COLOR_MUTED)
	draw_string(font, Vector2(plot.get_center().x, plot.end.y + 30), last_label, HORIZONTAL_ALIGNMENT_RIGHT, plot.size.x * 0.5, font_size, UITextStandard.COLOR_MUTED)
	if _dragging and not _pan_drag and _drag_distance >= 8.0:
		var left := clampf(minf(_drag_origin.x, _selection_end.x), plot.position.x, plot.end.x)
		var right := clampf(maxf(_drag_origin.x, _selection_end.x), plot.position.x, plot.end.x)
		draw_rect(Rect2(left, plot.position.y, right-left, plot.size.y), Color(0.9, 0.75, 0.4, 0.22))


func _axis_text(value: float) -> String:
	if _use_time:
		var date := Time.get_datetime_dict_from_unix_time(int(_time_origin + value))
		return "%02d-%02d %02d:%02d UTC" % [date.month, date.day, date.hour, date.minute]
	return "%s %d" % ["TXN" if axis_label == "TRANSACTION" else axis_label, maxi(1, ceili(value))]


func select_range(left: Vector2, right: Vector2) -> void:
	var plot := _plot_rect()
	var a := clampf((minf(left.x,right.x)-plot.position.x)/plot.size.x,0,1)
	var b := clampf((maxf(left.x,right.x)-plot.position.x)/plot.size.x,0,1)
	if b-a < 0.001: return
	var span := view_end-view_start
	view_end = view_start + b*span
	view_start += a*span
	range_selected.emit(view_start+_time_origin, view_end+_time_origin)
	queue_redraw()


func _draw_segment(a: Vector2, b: Vector2, color: Color, plot: Rect2) -> void:
	if b.x < plot.position.x or a.x > plot.end.x: return
	var dx := maxf(0.001, b.x - a.x)
	var left := a.lerp(b, clampf((plot.position.x - a.x) / dx, 0.0, 1.0))
	var right := a.lerp(b, clampf((plot.end.x - a.x) / dx, 0.0, 1.0))
	draw_line(left, right, color, 3.0, true)

func _draw_candles(_plot: Rect2, bounds: Vector2) -> void:
	for index: int in display_entries.size():
		if not _plot.grow(0.5).has_point(_display_points[index]): continue
		var entry: Dictionary = display_entries[index]
		var color := _entry_color(entry)
		var x := _display_points[index].x
		var width := clampf((_display_ranges[index].y - _display_ranges[index].x) * 0.58, 4.0, 28.0)
		var open_y := _score_y(_before(entry), _plot, bounds)
		var close_y := _display_points[index].y
		var low_y := _score_y(_low(entry), _plot, bounds)
		var high_y := _score_y(_high(entry), _plot, bounds)
		draw_line(Vector2(x, high_y), Vector2(x, low_y), color, 2.0)
		var top := minf(open_y, close_y)
		var height := maxf(2.0, absf(close_y - open_y))
		draw_rect(Rect2(Vector2(x - width * 0.5, top), Vector2(width, height)), color, true)


func _gui_input(event: InputEvent) -> void:
	# Native touch events own gestures; ignore their synthesized mouse duplicate.
	if event is InputEventMouse and event.device == -1: return
	if event is InputEventMagnifyGesture:
		zoom_at(event.factor, event.position); accept_event()
	elif event is InputEventPanGesture:
		pan_pixels(-event.delta.x * 32.0); accept_event()
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			zoom_at(1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8, event.position); accept_event()
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if event.double_click:
				reset_view()
			elif event.pressed:
				_dragging = true; _drag_origin = event.position; _selection_end = event.position; _drag_distance = 0.0; _pan_drag = event.button_index == MOUSE_BUTTON_MIDDLE
			else:
				if _dragging:
					if _drag_distance < 8.0: _select_at(event.position)
					elif not _pan_drag: select_range(_drag_origin, event.position)
				_dragging = false
			accept_event()
	elif event is InputEventMouseMotion:
		if _dragging:
			_drag_distance += event.relative.length()
			if _pan_drag: pan_pixels(event.relative.x)
			else: _selection_end = event.position; queue_redraw()
			accept_event()
		else:
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _nearest_point(event.position, 18.0) >= 0 else Control.CURSOR_DRAG
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() == 1: _drag_origin = event.position; _selection_end = event.position; _drag_distance = 0.0; _touch_gesture = false; _dragging = true; _pan_drag = false
			else: _touch_gesture = true; _dragging = false
		else:
			if _touches.size() == 1 and not _touch_gesture and not event.canceled:
				if _drag_distance < 8.0: _select_at(event.position)
				else: select_range(_drag_origin, event.position)
			_dragging = false
			_touches.erase(event.index)
		accept_event()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		var before: Array = _touches.values()
		_touches[event.index] = event.position
		var after: Array = _touches.values()
		_drag_distance += event.relative.length()
		if before.size() >= 2:
			var old_distance: float = before[0].distance_to(before[1])
			var new_distance: float = after[0].distance_to(after[1])
			if old_distance > 2.0: zoom_at(new_distance / old_distance, (after[0] + after[1]) * 0.5)
			pan_pixels(((after[0] + after[1]) * 0.5 - (before[0] + before[1]) * 0.5).x)
		else: _selection_end = event.position; queue_redraw()
		accept_event()
	elif event.is_action_pressed(&"ui_left"):
		select_point(maxi(0, selected_index - 1)); accept_event()
	elif event.is_action_pressed(&"ui_right"):
		select_point(mini(entries.size() - 1, selected_index + 1)); accept_event()
	elif event.is_action_pressed(&"ui_home") and not entries.is_empty():
		select_point(0); accept_event()
	elif event.is_action_pressed(&"ui_end") and not entries.is_empty():
		select_point(entries.size() - 1); accept_event()


func _select_at(position: Vector2) -> void:
	if continuous_candles and _use_time and not display_entries.is_empty():
		for index: int in _display_ranges.size():
			if position.x >= _display_ranges[index].x and position.x <= _display_ranges[index].y:
				bucket_selected.emit(display_entries[index]); accept_event(); return
	var index := _nearest_point(position, 24.0)
	if index >= 0:
		grab_focus()
		select_point(index)
		for bucket: Dictionary in display_entries:
			if index in bucket.source_indices and bool(bucket.get("display_aggregate", false)):
				bucket_selected.emit(bucket)
				break
		accept_event()


func _nearest_point(position: Vector2, radius: float) -> int:
	var nearest := -1
	var distance := radius
	for index: int in _points.size():
		if not _visible_point(index): continue
		var candidate := position.distance_to(_points[index])
		if candidate <= distance:
			distance = candidate
			nearest = index
	return nearest


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_dragging = false
		_touches.clear()
