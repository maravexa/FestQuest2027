## DonutChart — a lightweight ring (donut) chart drawn directly on a Control. Each segment is a
## thick coloured arc proportional to its value, laid out clockwise from the top; the total is
## printed in the hole. Used by the Player Profile Stats screen to chart Campaign wins/losses
## broken down by rarity tier. No theme or scene dependency — just set_segments() and it redraws.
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

## A custom-drawn Control is not redrawn automatically when its size changes, so redraw on
## every resize — the chart is sized by its container after it is built.
func _ready() -> void:
	resized.connect(queue_redraw)

## Sets the chart data and triggers a redraw.
func set_segments(segments: Array, center_text: String, center_color: Color) -> void:
	_segments = segments
	_center_text = center_text
	_center_color = center_color
	queue_redraw()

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
	else:
		# Segments laid out clockwise from the top (-90°).
		var angle: float = -PI / 2.0
		for seg: Dictionary in _segments:
			var value: float = maxf(0.0, float(seg.get("value", 0.0)))
			if value <= 0.0:
				continue
			var sweep: float = (value / total) * TAU
			var seg_color: Color = seg.get("color", Color.WHITE)
			var points: int = maxi(8, int(sweep / TAU * 96.0))
			draw_arc(center, mid_radius, angle, angle + sweep, points, seg_color, ring_width, true)
			angle += sweep

	# Total in the hole.
	if _center_text != "":
		var font: Font = ThemeDB.fallback_font
		var font_size: int = maxi(12, int(radius * HOLE_RATIO * 0.9))
		var text_size: Vector2 = font.get_string_size(
			_center_text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		# draw_string anchors at the text baseline, so offset down by the ascent for centring.
		var pos: Vector2 = center - Vector2(text_size.x * 0.5, 0.0) \
			+ Vector2(0.0, font.get_ascent(font_size) - text_size.y * 0.5)
		draw_string(font, pos, _center_text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, _center_color)
