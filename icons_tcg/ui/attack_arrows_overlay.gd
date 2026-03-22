## AttackArrowsOverlay — draws attack arrows from attacker to target.
## Sits as a full-rect overlay above the board. mouse_filter = IGNORE so clicks pass through.
## Supports two modes:
##   Flash arrows     — appear on attack resolution, fade out over FLASH_DURATION seconds.
##   Persistent arrows — appear during end-of-combat preview, stay until cleared.
class_name AttackArrowsOverlay
extends Control

## Active arrows — each has a lifetime and current opacity.
## Each entry: {
##   from_pos: Vector2,
##   to_pos: Vector2,
##   damage: int,
##   element: Constants.ElementType,
##   opacity: float,       # current opacity (1.0 = full, fades to 0.0)
##   lifetime: float,      # -1 = persistent (preview), >0 = seconds remaining (flash)
##   max_lifetime: float,  # original lifetime for calculating fade
## }
var _arrows: Array[Dictionary] = []

const FLASH_DURATION: float = 1.0  # seconds to fade out

func _process(delta: float) -> void:
	var needs_redraw := false
	var to_remove: Array[int] = []

	for i in range(_arrows.size()):
		var arrow := _arrows[i]
		if arrow.lifetime > 0:
			# Flash arrow — decrement lifetime, fade opacity
			arrow.lifetime -= delta
			arrow.opacity = clampf(arrow.lifetime / arrow.max_lifetime, 0.0, 1.0)
			needs_redraw = true
			if arrow.lifetime <= 0:
				to_remove.append(i)
		# Persistent arrows (lifetime == -1) don't fade

	# Remove expired flash arrows (reverse order to preserve indices)
	for i in range(to_remove.size() - 1, -1, -1):
		_arrows.remove_at(to_remove[i])

	if needs_redraw or not to_remove.is_empty():
		queue_redraw()

	# Disable processing when no flash arrows remain
	var has_flash := false
	for arrow: Dictionary in _arrows:
		if arrow.lifetime > 0:
			has_flash = true
			break
	if not has_flash:
		set_process(false)

## Add a flash arrow — appears bright and fades out over FLASH_DURATION seconds.
func add_flash_arrow(from_global: Vector2, to_global: Vector2, damage: int, element: Constants.ElementType) -> void:
	_arrows.append({
		"from_pos": get_global_transform().affine_inverse() * from_global,
		"to_pos": get_global_transform().affine_inverse() * to_global,
		"damage": damage,
		"element": element,
		"opacity": 1.0,
		"lifetime": FLASH_DURATION,
		"max_lifetime": FLASH_DURATION,
	})
	set_process(true)
	queue_redraw()

## Set persistent arrows (for end-of-combat preview) — replaces any existing persistent arrows.
## arrow_data entries must have: from_global, to_global, damage, element.
func set_persistent_arrows(arrow_data: Array[Dictionary]) -> void:
	# Remove existing persistent arrows, keep flash arrows
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return a.lifetime > 0)

	# Add new persistent ones
	for data: Dictionary in arrow_data:
		_arrows.append({
			"from_pos": get_global_transform().affine_inverse() * data.from_global,
			"to_pos": get_global_transform().affine_inverse() * data.to_global,
			"damage": data.damage,
			"element": data.element,
			"opacity": 1.0,
			"lifetime": -1.0,  # persistent
			"max_lifetime": -1.0,
		})
	queue_redraw()

## Clear persistent arrows only (flash arrows fade on their own).
func clear_persistent_arrows() -> void:
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return a.lifetime > 0)
	queue_redraw()

## Clear everything.
func clear_all() -> void:
	_arrows.clear()
	set_process(false)
	queue_redraw()

func _draw() -> void:
	for arrow: Dictionary in _arrows:
		_draw_arrow(arrow)

func _draw_arrow(arrow: Dictionary) -> void:
	var from: Vector2 = arrow.from_pos
	var to: Vector2 = arrow.to_pos
	var damage: int = arrow.damage
	var element: Constants.ElementType = arrow.element
	var opacity: float = arrow.opacity

	if opacity <= 0.01:
		return

	# Element color with current opacity
	var element_color: Color = Constants.ELEMENT_COLORS.get(element, Color("#947A66"))
	element_color.a = opacity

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

	# Contrasting border color
	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	var border_color: Color
	if brightness > 0.5:
		border_color = Color(0.1, 0.1, 0.1, opacity * 0.8)
	else:
		border_color = Color(0.85, 0.85, 0.85, opacity * 0.7)

	# Border line (thicker, drawn first)
	draw_line(from, to, border_color, thickness + 2.5, true)

	# Main arrow line
	draw_line(from, to, element_color, thickness, true)

	# Arrowhead
	var direction: Vector2 = (to - from).normalized()
	var perpendicular: Vector2 = Vector2(-direction.y, direction.x)
	var head_size: float = thickness * 3.0
	var head_base: Vector2 = to - direction * head_size

	# Border arrowhead
	var head_points := PackedVector2Array([
		to,
		head_base + perpendicular * head_size * 0.5,
		head_base - perpendicular * head_size * 0.5,
	])
	draw_colored_polygon(head_points, border_color)

	# Inner arrowhead
	var inner_size: float = head_size * 0.7
	var inner_base: Vector2 = to - direction * inner_size
	var inner_points := PackedVector2Array([
		to,
		inner_base + perpendicular * inner_size * 0.5,
		inner_base - perpendicular * inner_size * 0.5,
	])
	draw_colored_polygon(inner_points, element_color)

	# Damage number at midpoint
	var midpoint: Vector2 = (from + to) * 0.5
	var text_offset: Vector2 = perpendicular * (thickness + 8.0)
	var text_pos: Vector2 = midpoint + text_offset

	var font: Font = ThemeDB.fallback_font
	var font_size: int = int(10 + thickness)
	var damage_text: String = str(damage)
	var text_size: Vector2 = font.get_string_size(damage_text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)

	# Background pill
	var pill_rect := Rect2(
		text_pos - Vector2(text_size.x * 0.5 + 4.0, text_size.y * 0.5 + 2.0),
		text_size + Vector2(8.0, 4.0)
	)
	var pill_bg := Color(0.0, 0.0, 0.0, opacity * 0.7)
	var pill_border := Color(element_color.r, element_color.g, element_color.b, opacity * 0.8)
	draw_rect(pill_rect, pill_bg, true)
	draw_rect(pill_rect, pill_border, false, 1.5)

	# Damage number: shadow then colored text
	var text_draw_pos: Vector2 = text_pos - Vector2(text_size.x * 0.5, -text_size.y * 0.3)
	var shadow_color := Color(0.0, 0.0, 0.0, opacity * 0.8)
	var text_color := Color(element_color.r, element_color.g, element_color.b, opacity)
	draw_string(font, text_draw_pos + Vector2(1.0, 1.0), damage_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow_color)
	draw_string(font, text_draw_pos, damage_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)
