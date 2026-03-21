## ElementPip — a small colored circle displaying an element stack count.
## Used by CardSlot to show floating element counters on the slot border.
class_name ElementPip
extends Control

var element_color: Color = Color.WHITE
var stack_count: int = 1

const PIP_SIZE := 14.0

func setup(color: Color, count: int) -> void:
	element_color = color
	stack_count = count
	custom_minimum_size = Vector2(PIP_SIZE + 2.0, PIP_SIZE + 2.0)
	queue_redraw()

func _draw() -> void:
	var center := Vector2(size.x / 2.0, size.y / 2.0)
	var radius := PIP_SIZE / 2.0

	# Dark outline
	draw_circle(center, radius + 1.0, Color(0.0, 0.0, 0.0, 0.6))
	# Filled circle in element color
	draw_circle(center, radius, element_color)

	# Stack count text
	if stack_count > 0:
		var font: Font = ThemeDB.fallback_font
		var font_size: int = 10
		var text: String = str(stack_count)
		var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		var text_pos: Vector2 = center - text_size / 2.0 + Vector2(0.0, text_size.y * 0.35)
		# Dark shadow
		draw_string(font, text_pos + Vector2(1.0, 1.0), text,
			HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Color(0.0, 0.0, 0.0, 0.8))
		# White text
		draw_string(font, text_pos, text,
			HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Color.WHITE)
