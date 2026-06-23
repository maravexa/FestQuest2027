## DonutChart — a lightweight ring (donut) chart drawn directly on a Control. Each segment is a
## thick coloured arc proportional to its value, laid out clockwise from the top; the total is
## printed in the hole. Used by the Player Profile Stats screen to chart Campaign wins/losses
## broken down by rarity tier. No theme or scene dependency — just set_segments() and it redraws.
##
## Hovering a coloured segment highlights that arc and prints its value in the hole, so players
## can read the exact number behind each slice without a separate legend.
class_name DonutChart
extends Control

## Fraction of the radius left empty in the centre (the "hole"). 0.55 leaves a generous middle
## for the total label while keeping a substantial ring.
const HOLE_RATIO: float = 0.55

## Segment values + colours: an Array of { "value": float, "color": Color }. Zero/negative
## values are skipped. When every value is zero the chart draws a single flat empty ring.
var _segments: Array = []

## Big number printed in the hole (e.g. the total) and its colour.
var _center_text: String = ""
var _center_color: Color = Color.WHITE

## Ring colour used when there is no data at all, so the chart still reads as a donut.
var _empty_color: Color = Color(0.20, 0.20, 0.24)

## Index into _segments of the segment currently under the cursor, or -1. Drives the hover
## readout: the hovered arc is brightened/thickened and its value is printed in the hole.
var _hover_index: int = -1

## A custom-drawn Control is not redrawn automatically when its size changes, so redraw on
## every resize — the chart is sized by its container after it is built. STOP mouse filter so
## segment hovering reports motion through _gui_input.
func _ready() -> void:
	resized.connect(queue_redraw)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_update_hover((event as InputEventMouseMotion).position)

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover_index != -1:
		_hover_index = -1
		queue_redraw()

## Recomputes which segment the cursor is over and redraws only when it changes.
func _update_hover(pos: Vector2) -> void:
	var new_index: int = _segment_at(pos)
	if new_index != _hover_index:
		_hover_index = new_index
		queue_redraw()

## Index in _segments of the segment under local point p, or -1 if p is outside the ring band
## or there is no data. Mirrors the geometry and clockwise-from-top layout used in _draw().
func _segment_at(p: Vector2) -> int:
	var radius: float = minf(size.x, size.y) * 0.5 - 2.0
	if radius <= 0.0:
		return -1
	var ring_width: float = radius * (1.0 - HOLE_RATIO)
	var offset: Vector2 = p - size * 0.5
	var dist: float = offset.length()
	if dist < radius - ring_width or dist > radius:
		return -1
	var total: float = 0.0
	for seg: Dictionary in _segments:
		total += maxf(0.0, float(seg.get("value", 0.0)))
	if total <= 0.0:
		return -1
	# Cursor angle in the same convention as draw_arc (0 = +x, clockwise on screen), made
	# relative to the -90° start and wrapped into [0, TAU) so it can be bucketed by sweep.
	var rel: float = fposmod(atan2(offset.y, offset.x) - (-PI / 2.0), TAU)
	var acc: float = 0.0
	for i: int in range(_segments.size()):
		var value: float = maxf(0.0, float(_segments[i].get("value", 0.0)))
		if value <= 0.0:
			continue
		var sweep: float = (value / total) * TAU
		if rel >= acc and rel < acc + sweep:
			return i
		acc += sweep
	return -1

## Sets the chart data and triggers a redraw.
func set_segments(segments: Array, center_text: String, center_color: Color) -> void:
	_segments = segments
	_center_text = center_text
	_center_color = center_color
	_hover_index = -1  # Old index may not map onto the new segment list.
	queue_redraw()

## Standard chart-family entry point (mirrors BarChart / WindroseChart / LineChart). `entries` is an
## Array of { "label": String, "value": float, "color": Color } — the donut reads value + color (the
## label feeds an external ChartLegend). `options` keys: "center_text" (String, the big hole number)
## and "center_color" (Color). This is the parameterized API the card-summary panel uses; the older
## set_segments() stays for the Player Profile stats screen.
func set_data(entries: Array, options: Dictionary = {}) -> void:
	set_segments(entries, String(options.get("center_text", "")), options.get("center_color", Color.WHITE))

func _draw() -> void:
	var radius: float = minf(size.x, size.y) * 0.5 - 2.0
	if radius <= 0.0:
		return
	var center: Vector2 = size * 0.5
	var ring_width: float = radius * (1.0 - HOLE_RATIO)
	var mid_radius: float = radius - ring_width * 0.5

	var total: float = 0.0
	for seg: Dictionary in _segments:
		total += maxf(0.0, float(seg.get("value", 0.0)))

	if total <= 0.0:
		# No data: a single flat ring so the widget still reads as a donut.
		draw_arc(center, mid_radius, 0.0, TAU, 96, _empty_color, ring_width, true)
		_draw_center(center, radius, _center_text, _center_color)
		return

	# Segments laid out clockwise from the top (-90°); the hovered one is brightened + thickened.
	var angle: float = -PI / 2.0
	for i: int in range(_segments.size()):
		var value: float = maxf(0.0, float(_segments[i].get("value", 0.0)))
		if value <= 0.0:
			continue
		var sweep: float = (value / total) * TAU
		var seg_color: Color = _segments[i].get("color", Color.WHITE)
		var width: float = ring_width
		if i == _hover_index:
			seg_color = seg_color.lerp(Color.WHITE, 0.35)
			width = ring_width * 1.12
		var points: int = maxi(8, int(sweep / TAU * 96.0))
		draw_arc(center, mid_radius, angle, angle + sweep, points, seg_color, width, true)
		angle += sweep

	# Hovering a segment prints that segment's value in the hole; otherwise the configured total.
	if _hover_index >= 0 and _hover_index < _segments.size():
		var hv: int = int(maxf(0.0, float(_segments[_hover_index].get("value", 0.0))))
		var hc: Color = _segments[_hover_index].get("color", Color.WHITE)
		_draw_center(center, radius, str(hv), hc.lerp(Color.WHITE, 0.25))
	else:
		_draw_center(center, radius, _center_text, _center_color)

## Draws a big number centred in the donut hole, scaled to the hole size. No-op for empty text.
func _draw_center(center: Vector2, radius: float, text: String, color: Color) -> void:
	if text == "":
		return
	var font: Font = ThemeDB.fallback_font
	var font_size: int = maxi(12, int(radius * HOLE_RATIO * 0.9))
	var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	# draw_string anchors at the text baseline, so offset down by the ascent for centring.
	var pos: Vector2 = center - Vector2(text_size.x * 0.5, 0.0) \
		+ Vector2(0.0, font.get_ascent(font_size) - text_size.y * 0.5)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, color)
