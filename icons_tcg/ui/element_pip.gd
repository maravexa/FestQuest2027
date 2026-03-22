## ElementPip — a small colored circle representing exactly 1 element stack.
## Used by CardSlot to show floating element counters on the slot border.
## One pip is created per stack — 4 fire stacks = 4 red pips.
class_name ElementPip
extends Control

var element_color: Color = Color.WHITE

const PIP_SIZE := 10.0

func setup(color: Color) -> void:
	element_color = color
	custom_minimum_size = Vector2(PIP_SIZE + 2.0, PIP_SIZE + 2.0)
	queue_redraw()

func _draw() -> void:
	var center := Vector2(size.x / 2.0, size.y / 2.0)
	var radius := PIP_SIZE / 2.0

	# High contrast border — white for dark element colors, black for light ones
	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	var border_color: Color
	if brightness > 0.5:
		border_color = Color(0.05, 0.05, 0.05, 0.9)  # black border for light pips
	else:
		border_color = Color(0.95, 0.95, 0.95, 0.9)  # white border for dark pips

	# Border circle (slightly larger)
	draw_circle(center, radius + 1.5, border_color)
	# Filled circle in element color
	draw_circle(center, radius, element_color)
	# No number — each pip represents exactly 1 stack
