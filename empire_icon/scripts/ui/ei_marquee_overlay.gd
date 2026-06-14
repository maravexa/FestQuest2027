## EIMarqueeOverlay — a top-most transparent Control that draws the box-select marquee.
## The match controller sets `rect` and toggles `active`, then calls queue_redraw().
class_name EIMarqueeOverlay
extends Control

var active: bool = false
var rect: Rect2 = Rect2()

const FILL := Color(0.3, 1.0, 0.4, 0.12)
const BORDER := Color(0.4, 1.0, 0.5, 0.9)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _draw() -> void:
	if not active or rect.size == Vector2.ZERO:
		return
	draw_rect(rect, FILL, true)
	draw_rect(rect, BORDER, false, 1.5)
