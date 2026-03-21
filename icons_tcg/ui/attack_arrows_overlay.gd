## AttackArrowsOverlay — draws attack arrows from each attacker to the opponent identity square.
## Sits as a full-rect overlay above the board. mouse_filter = IGNORE so clicks pass through.
class_name AttackArrowsOverlay
extends Control

# Each arrow: {from_pos: Vector2, to_pos: Vector2, damage: int, element: Constants.ElementType}
var arrows: Array[Dictionary] = []

func set_arrows(arrow_data: Array[Dictionary]) -> void:
	arrows = arrow_data
	queue_redraw()

func clear_arrows() -> void:
	arrows.clear()
	queue_redraw()

func _draw() -> void:
	for arrow: Dictionary in arrows:
		_draw_single_arrow(arrow)

func _draw_single_arrow(arrow: Dictionary) -> void:
	var from: Vector2 = arrow.from_pos
	var to: Vector2 = arrow.to_pos
	var damage: int = arrow.damage
	var element: Constants.ElementType = arrow.element

	# Element color
	var element_color: Color = Constants.ELEMENT_COLORS.get(element, Color(0.7, 0.6, 0.5))

	# Arrow thickness based on damage
	var thickness: float
	if damage <= 2:
		thickness = 2.0
	elif damage <= 4:
		thickness = 3.5
	elif damage <= 6:
		thickness = 5.0
	else:
		thickness = 6.5

	# Contrasting border color based on element brightness
	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	var border_color: Color
	if brightness > 0.5:
		border_color = Color(0.1, 0.1, 0.1, 0.8)
	else:
		border_color = Color(0.85, 0.85, 0.85, 0.7)

	var direction: Vector2 = (to - from).normalized()
	var perpendicular: Vector2 = Vector2(-direction.y, direction.x)

	# Border line (drawn first, slightly thicker)
	draw_line(from, to, border_color, thickness + 2.5, true)
	# Main arrow line
	draw_line(from, to, element_color, thickness, true)

	# Arrowhead triangle at the tip
	var head_size: float = thickness * 3.0
	var head_base: Vector2 = to - direction * head_size
	var head_points := PackedVector2Array([
		to,
		head_base + perpendicular * head_size * 0.5,
		head_base - perpendicular * head_size * 0.5,
	])
	draw_colored_polygon(head_points, border_color)

	# Smaller filled arrowhead on top
	var inner_head_size: float = head_size * 0.7
	var inner_base: Vector2 = to - direction * inner_head_size
	var inner_points := PackedVector2Array([
		to,
		inner_base + perpendicular * inner_head_size * 0.5,
		inner_base - perpendicular * inner_head_size * 0.5,
	])
	draw_colored_polygon(inner_points, element_color)

	# Damage label at arrow midpoint, offset to the right of the line
	var midpoint: Vector2 = (from + to) * 0.5
	var text_offset: Vector2 = perpendicular * (thickness + 8.0)
	var text_pos: Vector2 = midpoint + text_offset

	var font: Font = ThemeDB.fallback_font
	var font_size: int = int(10 + thickness)
	var damage_text: String = str(damage)
	var text_size: Vector2 = font.get_string_size(damage_text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)

	# Dark pill background for readability
	var pill_rect := Rect2(
		text_pos - Vector2(text_size.x * 0.5 + 4.0, text_size.y * 0.5 + 2.0),
		text_size + Vector2(8.0, 4.0)
	)
	draw_rect(pill_rect, Color(0.0, 0.0, 0.0, 0.7), true)
	draw_rect(pill_rect, element_color * 0.8, false, 1.5)

	# Damage number: shadow then colored text
	var text_draw_pos: Vector2 = text_pos + Vector2(-text_size.x * 0.5, text_size.y * 0.3)
	draw_string(font, text_draw_pos + Vector2(1.0, 1.0), damage_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.0, 0.0, 0.0, 0.8))
	draw_string(font, text_draw_pos, damage_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, element_color)
