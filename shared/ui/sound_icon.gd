## SoundIcon — the speaker glyph drawn for the audio buttons (ProfileBar, in-match top bar).
##
## Drawn rather than shipped as an image: the icon has to read at 24 px in the match top bar and at
## ~48 px on the ProfileBar, in whatever colour the host bar is painted in, and a vector redraw does
## that without an asset per size. It is a pure view — it holds no audio state and never touches
## AudioMgr; the host sets `muted` and this repaints.
##
## Two states, and the difference must be obvious at a glance:
##   • not muted → speaker + two sound waves radiating from the cone
##   • muted     → speaker + a cross where the waves were
class_name SoundIcon
extends Control

## The glyph is authored on this square grid and scaled to whatever the host sizes the control to,
## so every call site gets identical proportions.
const GRID: float = 24.0

## Speaker cone/body geometry on the GRID square.
const BODY_RECT: Rect2 = Rect2(2.0, 9.0, 6.0, 6.0)
## Kept as Array[Vector2] rather than a PackedVector2Array: the packed constructor is not a constant
## expression, so a `const` built from one fails to parse.
const CONE: Array[Vector2] = [
	Vector2(8.0, 9.0), Vector2(13.5, 3.5), Vector2(13.5, 20.5), Vector2(8.0, 15.0),
]

## Wave arcs (radii on the GRID square) and the cross that replaces them when muted.
const WAVE_ORIGIN: Vector2 = Vector2(13.0, 12.0)
const WAVE_RADII: Array[float] = [4.0, 6.8]
const WAVE_ARC_DEGREES: float = 55.0
const CROSS_A: Vector2 = Vector2(16.0, 8.0)
const CROSS_B: Vector2 = Vector2(22.0, 16.0)

## Glyph colour. Set by the host bar (white on the ProfileBar, matched to the top bar in a match).
var color: Color = Color.WHITE:
	set(value):
		color = value
		queue_redraw()

## Whether to draw the crossed-out (muted) form.
var muted: bool = false:
	set(value):
		if muted == value:
			return
		muted = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var extent: float = minf(size.x, size.y)
	if extent <= 0.0:
		return
	var scale: float = extent / GRID
	# Centre the square glyph inside whatever rect the host gave us.
	var origin: Vector2 = (size - Vector2(extent, extent)) * 0.5
	var line_width: float = maxf(1.0, 2.0 * scale)

	# Solid speaker: the body block and the cone read as one shape at any size.
	draw_rect(Rect2(origin + BODY_RECT.position * scale, BODY_RECT.size * scale), color)
	var cone: PackedVector2Array = PackedVector2Array()
	for point: Vector2 in CONE:
		cone.append(origin + point * scale)
	draw_colored_polygon(cone, color)

	if muted:
		draw_line(origin + CROSS_A * scale, origin + CROSS_B * scale, color, line_width, true)
		draw_line(origin + Vector2(CROSS_B.x, CROSS_A.y) * scale,
			origin + Vector2(CROSS_A.x, CROSS_B.y) * scale, color, line_width, true)
		return

	# Two arcs radiating from the cone. The outer one is dimmer so the pair reads as sound falling
	# off with distance rather than as two concentric rings.
	var centre: Vector2 = origin + WAVE_ORIGIN * scale
	var start: float = deg_to_rad(-WAVE_ARC_DEGREES)
	var end: float = deg_to_rad(WAVE_ARC_DEGREES)
	for i: int in WAVE_RADII.size():
		var tint: Color = color if i == 0 else Color(color.r, color.g, color.b, color.a * 0.7)
		draw_arc(centre, WAVE_RADII[i] * scale, start, end, 16, tint, line_width, true)
