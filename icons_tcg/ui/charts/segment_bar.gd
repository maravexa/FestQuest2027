## SegmentBar — a horizontal 100%-stacked composition bar drawn directly on a Control, part of the
## shared chart family (matching DonutChart / BarChart / WindroseChart / LineChart's parameter
## conventions). Each segment's width is its share of the total, laid out left→right with a 2px
## surface gap between touching segments (the gap does the separating — no borders). The one
## exception: a very dark segment (e.g. the black POISON element colour) gets a faint 1px outline
## so it never reads as a hole in the bar, mirroring ElementPip's contrast border.
##
## Hovering a segment brightens it and prints "Label · value (share%)" in the readout band above
## the bar; when nothing is hovered the band shows the optional total label. Values that fit are
## printed inline as percentages (measured first — a segment too narrow for its text stays clean
## and its number lives in the hover readout / legend instead).
##
## Standard params:
##   set_data(entries, options)  — entries: Array of { "label", "value", "color" }
##   options keys (shared family vocabulary):
##     "show_inline_pct" (bool, default true) — print the % inside segments wide enough to fit it
##     "total_label" (String)                 — readout-band text when nothing is hovered
##     "value_suffix" (String)                — appended to hover values (e.g. " dmg")
##     "label_color" (Color)
class_name SegmentBar
extends Control

const READOUT_BAND: float = 18.0     # reserved height for the hover / total readout above the bar
const SEGMENT_GAP: float = 2.0       # surface gap between touching segments
const DARK_OUTLINE_LUMA: float = 0.18

var _entries: Array = []             # Array of { label, value, color }, zero values skipped
var _show_inline_pct: bool = true
var _total_label: String = ""
var _value_suffix: String = ""
var _label_color: Color = Color(0.82, 0.82, 0.9)
var _hover_index: int = -1

func _ready() -> void:
	resized.connect(queue_redraw)
	mouse_filter = Control.MOUSE_FILTER_STOP

func set_data(entries: Array, options: Dictionary = {}) -> void:
	_entries = []
	for e: Dictionary in entries:
		if float(e.get("value", 0.0)) > 0.0:
			_entries.append(e)
	_show_inline_pct = bool(options.get("show_inline_pct", true))
	_total_label = String(options.get("total_label", ""))
	_value_suffix = String(options.get("value_suffix", ""))
	_label_color = options.get("label_color", _label_color)
	_hover_index = -1
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var new_index: int = _segment_at((event as InputEventMouseMotion).position)
		if new_index != _hover_index:
			_hover_index = new_index
			queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover_index != -1:
		_hover_index = -1
		queue_redraw()

func _total() -> float:
	var total: float = 0.0
	for e: Dictionary in _entries:
		total += float(e.get("value", 0.0))
	return total

## Index of the segment under local point p, or -1. Mirrors the geometry used in _draw(): each
## segment's hit range extends halfway into its trailing gap so there is no dead strip between
## neighbours, and the whole bar height (plus the readout band) is a valid hover target.
func _segment_at(p: Vector2) -> int:
	var total: float = _total()
	if total <= 0.0 or size.x <= 0.0:
		return -1
	var gaps: float = SEGMENT_GAP * float(maxi(0, _entries.size() - 1))
	var usable: float = size.x - gaps
	if usable <= 0.0:
		return -1
	var x: float = 0.0
	for i: int in range(_entries.size()):
		var w: float = (float(_entries[i].get("value", 0.0)) / total) * usable
		var right: float = x + w + (SEGMENT_GAP if i < _entries.size() - 1 else 0.0)
		if p.x >= x and p.x < right:
			return i
		x = right
	return _entries.size() - 1 if p.x >= x - SEGMENT_GAP else -1

func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var bar_y: float = READOUT_BAND
	var bar_h: float = size.y - READOUT_BAND
	if bar_h <= 2.0:
		return
	var total: float = _total()

	# Readout band: the hovered segment's numbers, else the optional total label.
	var readout: String = _total_label
	if _hover_index >= 0 and _hover_index < _entries.size():
		var he: Dictionary = _entries[_hover_index]
		var hv: float = float(he.get("value", 0.0))
		readout = "%s · %s%s (%d%%)" % [String(he.get("label", "")), _fmt(hv), _value_suffix,
			int(round(100.0 * hv / total))]
	if not readout.is_empty():
		draw_string(font, Vector2(0.0, READOUT_BAND - 5.0), readout,
			HORIZONTAL_ALIGNMENT_LEFT, size.x, 12, _label_color)

	# Empty state: a flat track so the chart still reads as a bar.
	if total <= 0.0 or _entries.is_empty():
		draw_rect(Rect2(0.0, bar_y, size.x, bar_h), Color(0.20, 0.20, 0.24), true)
		return

	var gaps: float = SEGMENT_GAP * float(maxi(0, _entries.size() - 1))
	var usable: float = maxf(size.x - gaps, 1.0)
	var x: float = 0.0
	for i: int in range(_entries.size()):
		var e: Dictionary = _entries[i]
		var value: float = float(e.get("value", 0.0))
		var w: float = (value / total) * usable
		var col: Color = e.get("color", Color.WHITE)
		if i == _hover_index:
			col = col.lerp(Color.WHITE, 0.25)
		var rect := Rect2(x, bar_y, w, bar_h)
		draw_rect(rect, col, true)
		# A near-black fill would read as a gap in the bar — outline it faintly (contrast border).
		if ColorUtil.luminance(col) < DARK_OUTLINE_LUMA:
			draw_rect(rect, Color(0.9, 0.9, 0.9, 0.35), false, 1.0)
		# Inline share label, only when it fits with comfortable padding (never clipped).
		if _show_inline_pct:
			var pct: String = "%d%%" % int(round(100.0 * value / total))
			var fs: int = clampi(int(bar_h * 0.5), 9, 13)
			var tw: float = font.get_string_size(pct, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
			if tw + 10.0 <= w:
				var ink: Color = Color.WHITE if ColorUtil.luminance(col) < 0.5 else Color(0.08, 0.08, 0.1)
				draw_string(font, Vector2(x + (w - tw) * 0.5, bar_y + (bar_h + fs) * 0.5 - 1.0),
					pct, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
		x += w + SEGMENT_GAP

## Whole numbers print without a trailing ".0"; fractional values keep one decimal.
func _fmt(v: float) -> String:
	return str(int(round(v))) if is_equal_approx(v, round(v)) else "%.1f" % v
