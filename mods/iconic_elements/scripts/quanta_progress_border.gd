extends Control
## Border-only quanta meter. Top and bottom illuminate together from left to right.
## The right edge stays open while filling and only connects at the 75-quanta cap.

var progress := 0.0:
	set(value):
		progress = clampf(value, 0.0, 1.0)
		queue_redraw()
var color := Color.WHITE:
	set(value):
		color = value
		queue_redraw()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func configure(amount: int, element_color: Color) -> void:
	progress = clampf(float(amount) / 75.0, 0.0, 1.0)
	color = element_color

func completion_edge_visible() -> bool:
	return is_equal_approx(progress, 1.0)

func _draw() -> void:
	if progress <= 0.0 or size.x <= 0.0 or size.y <= 0.0:
		return
	var inset := 1.5
	var left := inset
	var top := inset
	var right := size.x - inset
	var bottom := size.y - inset
	var end_x := lerpf(left, right, progress)
	draw_line(Vector2(left, top), Vector2(end_x, top), color, 3.0, true)
	draw_line(Vector2(end_x, bottom), Vector2(left, bottom), color, 3.0, true)
	if completion_edge_visible():
		draw_line(Vector2(right, top), Vector2(right, bottom), color, 3.0, true)
