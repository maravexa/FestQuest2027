## BarChart — a lightweight vertical bar chart drawn directly on a Control, part of the shared chart
## family (matching DonutChart / WindroseChart / LineChart's parameter conventions). Each bar is a
## coloured rectangle proportional to its value, with the category label beneath and (optionally) the
## value printed above. Supports a single series (one bar per category) OR grouped series (several
## coloured bars per category) so it doubles as the card-comparison plot. No theme/scene dependency.
##
## Standard params:
##   set_data(entries, options)         — entries: Array of { "label", "value", "color" }
##   set_grouped(categories, series, options)
##       categories: Array[String]
##       series:     Array of { "label", "color", "values": Array[float] (one per category) }
##   options keys (shared family vocabulary):
##     "max_value" (float)     — fixed axis ceiling; auto-computed from the data when absent/0
##     "value_suffix" (String) — appended to printed values (e.g. "%")
##     "show_values" (bool, default true)
##     "show_labels" (bool, default true)
##     "label_color" (Color)
class_name BarChart
extends Control

## Each group is { "label": String, "bars": Array of { "value": float, "color": Color } }.
var _groups: Array = []
var _max_value: float = 0.0
var _value_suffix: String = ""
var _show_values: bool = true
var _show_labels: bool = true
var _label_color: Color = Color(0.82, 0.82, 0.9)

const TOP_PAD: float = 16.0          # headroom for value text above the tallest bar
const LABEL_BAND: float = 22.0       # reserved height for the category labels
const GROUP_GAP_RATIO: float = 0.28  # fraction of a slot left as gap between category groups
const BAR_GAP: float = 3.0           # px gap between bars within a group

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

## Single-series convenience: one bar per entry.
func set_data(entries: Array, options: Dictionary = {}) -> void:
	var groups: Array = []
	for e: Dictionary in entries:
		groups.append({
			"label": String(e.get("label", "")),
			"bars": [{"value": float(e.get("value", 0.0)), "color": e.get("color", Color.WHITE)}],
		})
	_apply(groups, options)

## Grouped series: several bars per category (e.g. two cards being compared).
func set_grouped(categories: Array, series: Array, options: Dictionary = {}) -> void:
	var groups: Array = []
	for ci: int in range(categories.size()):
		var bars: Array = []
		for s: Dictionary in series:
			var vals: Array = s.get("values", [])
			var v: float = float(vals[ci]) if ci < vals.size() else 0.0
			bars.append({"value": v, "color": s.get("color", Color.WHITE)})
		groups.append({"label": String(categories[ci]), "bars": bars})
	_apply(groups, options)

func _apply(groups: Array, options: Dictionary) -> void:
	_groups = groups
	_value_suffix = String(options.get("value_suffix", ""))
	_show_values = bool(options.get("show_values", true))
	_show_labels = bool(options.get("show_labels", true))
	_label_color = options.get("label_color", _label_color)
	var ceiling: float = float(options.get("max_value", 0.0))
	if ceiling <= 0.0:
		for g: Dictionary in _groups:
			for b: Dictionary in g["bars"]:
				ceiling = maxf(ceiling, float(b["value"]))
	_max_value = maxf(ceiling, 0.0001)  # avoid divide-by-zero on an all-zero chart
	queue_redraw()

func _draw() -> void:
	if _groups.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	var label_h: float = LABEL_BAND if _show_labels else 4.0
	var plot_h: float = size.y - TOP_PAD - label_h
	if plot_h <= 0.0:
		return
	var baseline_y: float = TOP_PAD + plot_h
	var slot_w: float = size.x / float(_groups.size())
	var value_fs: int = clampi(int(slot_w * 0.18), 9, 16)
	var label_fs: int = clampi(int(slot_w * 0.16), 9, 15)

	# A faint baseline so empty/short bars still read against the bottom of the plot.
	draw_line(Vector2(0.0, baseline_y), Vector2(size.x, baseline_y), Color(1, 1, 1, 0.18), 1.0)

	for gi: int in range(_groups.size()):
		var group: Dictionary = _groups[gi]
		var bars: Array = group["bars"]
		var slot_x: float = float(gi) * slot_w
		var gap: float = slot_w * GROUP_GAP_RATIO
		var inner_w: float = slot_w - gap
		var n: int = maxi(1, bars.size())
		var bar_w: float = maxf((inner_w - BAR_GAP * float(n - 1)) / float(n), 1.0)
		for bi: int in range(bars.size()):
			var bar: Dictionary = bars[bi]
			var value: float = maxf(0.0, float(bar["value"]))
			var h: float = (value / _max_value) * plot_h
			var x: float = slot_x + gap * 0.5 + float(bi) * (bar_w + BAR_GAP)
			var rect := Rect2(x, baseline_y - h, bar_w, h)
			draw_rect(rect, bar["color"], true)
			draw_rect(rect, Color(1, 1, 1, 0.22), false, 1.0)
			if _show_values:
				var vtext: String = _fmt(value) + _value_suffix
				var tw: float = font.get_string_size(vtext, HORIZONTAL_ALIGNMENT_CENTER, -1, value_fs).x
				draw_string(font, Vector2(x + (bar_w - tw) * 0.5, baseline_y - h - 4.0),
					vtext, HORIZONTAL_ALIGNMENT_LEFT, -1, value_fs, Color.WHITE)
		if _show_labels:
			var ltext: String = String(group["label"])
			var lw: float = font.get_string_size(ltext, HORIZONTAL_ALIGNMENT_CENTER, -1, label_fs).x
			var lx: float = slot_x + (slot_w - minf(lw, slot_w)) * 0.5
			draw_string(font, Vector2(lx, baseline_y + label_fs + 2.0),
				ltext, HORIZONTAL_ALIGNMENT_LEFT, slot_w, label_fs, _label_color)

## Whole numbers print without a trailing ".0"; fractional values keep one decimal.
func _fmt(v: float) -> String:
	return str(int(round(v))) if is_equal_approx(v, round(v)) else "%.1f" % v
