## HBarChart — a horizontal bar chart drawn directly on a Control, part of the shared chart family
## (matching BarChart / DonutChart / WindroseChart / LineChart / SegmentBar's parameter conventions).
## Bars grow left→right from a common baseline, one row per entry, with the row label in a left
## gutter and the value printed at the bar's tip.
##
## Horizontal is the right form when the comparison is between a FEW named things on one measure
## (two decks' median hit size) rather than across a sequence: the rows stack instead of crowding,
## and long names stay readable without rotating them. For several categories × several series, use
## the vertical grouped BarChart instead.
##
## Standard params:
##   set_data(entries, options)  — entries: Array of { "label", "value", "color" }
##   options keys (shared family vocabulary):
##     "max_value" (float)     — fixed axis ceiling; auto-computed from the data when absent/0.
##                               Pass a reference ceiling so a single bar still reads as a fraction
##                               of something instead of always filling the row.
##     "value_suffix" (String) — appended to printed values (e.g. "%")
##     "show_values" (bool, default true)
##     "show_labels" (bool, default true)
##     "label_width" (float)   — left gutter in px for the row labels (default 84)
##     "label_color" (Color)
##     "bar_thickness" (float) — max bar height in px (default 18); rows are never thicker than this
class_name HBarChart
extends Control

const DEFAULT_LABEL_WIDTH: float = 84.0
const MAX_BAR_THICKNESS: float = 18.0
const ROW_GAP: float = 6.0
const VALUE_GUTTER: float = 46.0   # room kept at the right for the value printed at a bar's tip

var _entries: Array = []
var _max_value: float = 0.0
var _value_suffix: String = ""
var _show_values: bool = true
var _show_labels: bool = true
var _label_width: float = DEFAULT_LABEL_WIDTH
var _label_color: Color = Color(0.82, 0.82, 0.9)
var _bar_thickness: float = MAX_BAR_THICKNESS

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func set_data(entries: Array, options: Dictionary = {}) -> void:
	_entries = entries
	_value_suffix = String(options.get("value_suffix", ""))
	_show_values = bool(options.get("show_values", true))
	_show_labels = bool(options.get("show_labels", true))
	_label_width = float(options.get("label_width", DEFAULT_LABEL_WIDTH))
	_label_color = options.get("label_color", _label_color)
	_bar_thickness = float(options.get("bar_thickness", MAX_BAR_THICKNESS))
	var ceiling: float = float(options.get("max_value", 0.0))
	if ceiling <= 0.0:
		for e: Dictionary in _entries:
			ceiling = maxf(ceiling, float(e.get("value", 0.0)))
	_max_value = maxf(ceiling, 0.0001)  # avoid divide-by-zero on an all-zero chart
	queue_redraw()

func _draw() -> void:
	if _entries.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	var gutter: float = _label_width if _show_labels else 0.0
	var track_w: float = size.x - gutter - (VALUE_GUTTER if _show_values else 0.0)
	if track_w <= 1.0:
		return
	var row_h: float = size.y / float(_entries.size())
	var bar_h: float = minf(_bar_thickness, maxf(row_h - ROW_GAP, 4.0))
	var font_size: int = clampi(int(bar_h * 0.75), 9, 14)

	for i: int in range(_entries.size()):
		var entry: Dictionary = _entries[i]
		var value: float = maxf(0.0, float(entry.get("value", 0.0)))
		var center_y: float = row_h * (float(i) + 0.5)
		var bar_y: float = center_y - bar_h * 0.5
		var text_y: float = center_y + font_size * 0.38   # optical centring of the cap-height

		if _show_labels:
			var label: String = String(entry.get("label", ""))
			draw_string(font, Vector2(0.0, text_y), label, HORIZONTAL_ALIGNMENT_LEFT,
				gutter - 6.0, font_size, _label_color)

		# The full-scale track, in a faint step of the bar's own colour, so the row reads as a
		# proportion even where the bar itself is short.
		var col: Color = entry.get("color", Color.WHITE)
		var track: Color = col
		track.a = 0.16
		draw_rect(Rect2(gutter, bar_y, track_w, bar_h), track, true)

		var w: float = (value / _max_value) * track_w
		if w > 0.0:
			draw_rect(Rect2(gutter, bar_y, w, bar_h), col, true)

		if _show_values:
			var vtext: String = _fmt(value) + _value_suffix
			draw_string(font, Vector2(gutter + track_w + 6.0, text_y), vtext,
				HORIZONTAL_ALIGNMENT_LEFT, VALUE_GUTTER - 6.0, font_size, Color.WHITE)

## Whole numbers print without a trailing ".0"; fractional values keep one decimal.
func _fmt(v: float) -> String:
	return str(int(round(v))) if is_equal_approx(v, round(v)) else "%.1f" % v
