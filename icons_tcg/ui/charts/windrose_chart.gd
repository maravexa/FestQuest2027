## WindroseChart — a radar / windrose plot drawn directly on a Control, part of the shared chart
## family (matching DonutChart / BarChart / LineChart's parameter conventions). N axes radiate from
## the centre (clockwise from the top); each data series is a closed polygon whose vertices sit at the
## series' value along each axis. Two overlaid series read as a profile comparison — exactly what the
## card-summary panel needs to show a creature's ATTACK-stance vs DEFENSE-stance stat shape, or two
## different cards side by side. No theme / scene dependency.
##
## Standard params:
##   set_axes_series(axes, series, options)
##       axes:   Array[String]                                   — one label per spoke
##       series: Array of { "label", "color", "values": Array[float] (one per axis) }
##   options keys (shared family vocabulary):
##     "axis_max" (Array[float]) — per-axis ceiling so differently-scaled stats (HP vs SPD) each fill
##                                 the spoke fairly; falls back to "max_value", then the data max.
##     "max_value" (float)       — single ceiling used for every axis when axis_max is absent
##     "fill_alpha" (float, default 0.22)
##     "show_labels" (bool, default true)
##     "label_color" (Color)
class_name WindroseChart
extends Control

var _axes: Array = []          # Array[String]
var _series: Array = []        # Array of { label, color, values: Array[float] }
var _axis_max: Array = []      # Array[float], one per axis
var _fill_alpha: float = 0.22
var _show_labels: bool = true
var _label_color: Color = Color(0.82, 0.82, 0.9)

const RING_COUNT: int = 4
const GRID_COLOR: Color = Color(1, 1, 1, 0.12)
const VERTEX_DOT: float = 3.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func set_axes_series(axes: Array, series: Array, options: Dictionary = {}) -> void:
	_axes = axes
	_series = series
	_fill_alpha = float(options.get("fill_alpha", 0.22))
	_show_labels = bool(options.get("show_labels", true))
	_label_color = options.get("label_color", _label_color)

	# Resolve a ceiling per axis: explicit axis_max, else the single max_value, else the data max for
	# that axis (so every spoke fills fairly regardless of stat scale).
	_axis_max = []
	var explicit: Array = options.get("axis_max", [])
	var single: float = float(options.get("max_value", 0.0))
	for ai: int in range(_axes.size()):
		var m: float = 0.0
		if ai < explicit.size():
			m = float(explicit[ai])
		elif single > 0.0:
			m = single
		else:
			for s: Dictionary in _series:
				var vals: Array = s.get("values", [])
				if ai < vals.size():
					m = maxf(m, float(vals[ai]))
		_axis_max.append(maxf(m, 0.0001))
	queue_redraw()

func _draw() -> void:
	var n: int = _axes.size()
	if n == 0:
		return
	var font: Font = ThemeDB.fallback_font
	var label_pad: float = 26.0 if _show_labels else 6.0
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.5 - label_pad
	if radius <= 0.0:
		return

	# Concentric grid rings + radial spokes.
	for r: int in range(1, RING_COUNT + 1):
		var rr: float = radius * float(r) / float(RING_COUNT)
		var ring: PackedVector2Array = PackedVector2Array()
		for ai: int in range(n):
			ring.append(center + _axis_dir(ai, n) * rr)
		if n >= 3:
			ring.append(ring[0])
			draw_polyline(ring, GRID_COLOR, 1.0)
	for ai: int in range(n):
		draw_line(center, center + _axis_dir(ai, n) * radius, GRID_COLOR, 1.0)

	# Each series as a closed polygon: translucent fill + solid outline + vertex dots.
	for s: Dictionary in _series:
		var vals: Array = s.get("values", [])
		var col: Color = s.get("color", Color.WHITE)
		var pts: PackedVector2Array = PackedVector2Array()
		for ai: int in range(n):
			var v: float = float(vals[ai]) if ai < vals.size() else 0.0
			var frac: float = clampf(v / float(_axis_max[ai]), 0.0, 1.0)
			pts.append(center + _axis_dir(ai, n) * (radius * frac))
		if pts.size() >= 3:
			var fill: Color = col
			fill.a = _fill_alpha
			draw_colored_polygon(pts, fill)
		var outline: PackedVector2Array = pts.duplicate()
		if outline.size() >= 2:
			outline.append(outline[0])
			draw_polyline(outline, col, 2.0)
		for p: Vector2 in pts:
			draw_circle(p, VERTEX_DOT, col)

	# Axis labels just outside each spoke.
	if _show_labels:
		var label_fs: int = clampi(int(radius * 0.12), 9, 16)
		for ai: int in range(n):
			var label: String = String(_axes[ai])
			var dir: Vector2 = _axis_dir(ai, n)
			var anchor: Vector2 = center + dir * (radius + 4.0)
			var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, label_fs).x
			# Nudge the text so it sits clear of the spoke end (centre it horizontally on the spoke).
			var pos: Vector2 = anchor - Vector2(tw * 0.5, 0.0)
			pos.y += label_fs * 0.5 if dir.y >= 0.0 else 0.0
			draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, label_fs, _label_color)

## Unit direction of axis `i` of `n`, laid out clockwise from straight up (matching the donut).
func _axis_dir(i: int, n: int) -> Vector2:
	var angle: float = -PI / 2.0 + TAU * float(i) / float(n)
	return Vector2(cos(angle), sin(angle))
