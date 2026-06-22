## LineChart — a lightweight multi-series line chart drawn directly on a Control, part of the shared
## chart family (matching DonutChart / BarChart / WindroseChart's parameter conventions). Each series
## is a polyline of evenly-spaced y-values (optionally with vertex dots); overlaying two series reads
## as a comparison. The card-summary panel uses it for a "damage ramp" — cumulative damage across a
## creature's successive speed-driven attacks. No theme / scene dependency.
##
## Standard params:
##   set_series(series, options)
##       series: Array of { "label", "color", "points": Array[float] (y per x-step) }
##   options keys (shared family vocabulary):
##     "x_labels" (Array[String]) — one label per x-step (drawn along the bottom)
##     "max_value" / "min_value" (float) — y range; auto-computed from the data when absent
##     "show_points" (bool, default true)
##     "show_labels" (bool, default true)
##     "label_color" (Color)
##     "value_suffix" (String)
class_name LineChart
extends Control

var _series: Array = []
var _x_labels: Array = []
var _max_value: float = 1.0
var _min_value: float = 0.0
var _show_points: bool = true
var _show_labels: bool = true
var _label_color: Color = Color(0.82, 0.82, 0.9)
var _value_suffix: String = ""

const TOP_PAD: float = 14.0
const LABEL_BAND: float = 20.0
const LEFT_PAD: float = 6.0
const RIGHT_PAD: float = 8.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func set_series(series: Array, options: Dictionary = {}) -> void:
	_series = series
	_x_labels = options.get("x_labels", [])
	_show_points = bool(options.get("show_points", true))
	_show_labels = bool(options.get("show_labels", true))
	_label_color = options.get("label_color", _label_color)
	_value_suffix = String(options.get("value_suffix", ""))

	var data_max: float = -INF
	var data_min: float = INF
	for s: Dictionary in _series:
		for v: Variant in s.get("points", []):
			data_max = maxf(data_max, float(v))
			data_min = minf(data_min, float(v))
	if data_max == -INF:
		data_max = 1.0
		data_min = 0.0
	_max_value = float(options.get("max_value", data_max))
	_min_value = float(options.get("min_value", minf(0.0, data_min)))
	if _max_value <= _min_value:
		_max_value = _min_value + 1.0
	queue_redraw()

func _draw() -> void:
	if _series.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	var label_h: float = LABEL_BAND if (_show_labels and not _x_labels.is_empty()) else 4.0
	var plot_h: float = size.y - TOP_PAD - label_h
	var plot_w: float = size.x - LEFT_PAD - RIGHT_PAD
	if plot_h <= 0.0 or plot_w <= 0.0:
		return
	var baseline_y: float = TOP_PAD + plot_h

	# Horizontal grid lines (quarters) for a sense of scale.
	for q: int in range(0, 5):
		var gy: float = TOP_PAD + plot_h * float(q) / 4.0
		draw_line(Vector2(LEFT_PAD, gy), Vector2(LEFT_PAD + plot_w, gy), Color(1, 1, 1, 0.10), 1.0)

	var steps: int = 0
	for s: Dictionary in _series:
		steps = maxi(steps, (s.get("points", []) as Array).size())
	if steps <= 0:
		return
	var dx: float = plot_w / float(maxi(1, steps - 1))

	for s: Dictionary in _series:
		var pts_in: Array = s.get("points", [])
		var col: Color = s.get("color", Color.WHITE)
		var poly: PackedVector2Array = PackedVector2Array()
		for i: int in range(pts_in.size()):
			var frac: float = (float(pts_in[i]) - _min_value) / (_max_value - _min_value)
			var x: float = LEFT_PAD + dx * float(i)
			var y: float = baseline_y - clampf(frac, 0.0, 1.0) * plot_h
			poly.append(Vector2(x, y))
		if poly.size() >= 2:
			draw_polyline(poly, col, 2.0)
		if _show_points:
			for p: Vector2 in poly:
				draw_circle(p, 3.0, col)

	if _show_labels and not _x_labels.is_empty():
		var label_fs: int = clampi(int(dx * 0.5), 9, 14)
		for i: int in range(_x_labels.size()):
			var x: float = LEFT_PAD + dx * float(i)
			var ltext: String = String(_x_labels[i])
			var lw: float = font.get_string_size(ltext, HORIZONTAL_ALIGNMENT_CENTER, -1, label_fs).x
			draw_string(font, Vector2(x - lw * 0.5, baseline_y + label_fs + 2.0),
				ltext, HORIZONTAL_ALIGNMENT_LEFT, -1, label_fs, _label_color)
