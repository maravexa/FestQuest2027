## FloatingCombatText — overlay that draws damage/heal numbers that float upward
## and fade out. Attach to a full-rect Control above the board.
class_name FloatingCombatText
extends Control

## Active floating text instances
var _texts: Array[Dictionary] = []
# Each: {
#   position: Vector2,        # current position (local)
#   text: String,              # the number to display
#   color: Color,              # text color
#   opacity: float,            # current opacity (1.0 → 0.0)
#   lifetime: float,           # seconds remaining
#   max_lifetime: float,       # original lifetime
#   scale: float,              # current scale (starts 1.3, settles to 1.0)
#   font_size: int,            # base font size
# }

const FLOAT_DURATION: float = 1.0
const FLOAT_DISTANCE: float = 60.0  # pixels to drift upward
const INITIAL_SCALE: float = 1.3
const HORIZONTAL_SCATTER: float = 20.0  # random horizontal offset to prevent stacking


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	var to_remove: Array[int] = []

	for i in range(_texts.size()):
		var t: Dictionary = _texts[i]
		t.lifetime -= delta

		# Fade opacity
		t.opacity = clampf(t.lifetime / t.max_lifetime, 0.0, 1.0)

		# Float upward
		t.position.y -= FLOAT_DISTANCE * delta / FLOAT_DURATION

		# Scale settles from INITIAL_SCALE to 1.0
		var progress: float = 1.0 - (t.lifetime / t.max_lifetime)
		t.scale = lerpf(INITIAL_SCALE, 1.0, minf(progress * 3.0, 1.0))

		if t.lifetime <= 0:
			to_remove.append(i)

	# Remove expired (reverse order to preserve indices)
	for i in range(to_remove.size() - 1, -1, -1):
		_texts.remove_at(to_remove[i])

	if _texts.size() > 0:
		queue_redraw()
	else:
		set_process(false)


func spawn_text(global_pos: Vector2, text: String, color: Color, size_multiplier: float = 1.0) -> void:
	# Convert to local position
	var local_pos: Vector2 = get_global_transform().affine_inverse() * global_pos

	# Add random horizontal scatter so stacked hits don't overlap perfectly
	local_pos.x += randf_range(-HORIZONTAL_SCATTER, HORIZONTAL_SCATTER)

	_texts.append({
		"position": local_pos,
		"text": text,
		"color": color,
		"opacity": 1.0,
		"lifetime": FLOAT_DURATION,
		"max_lifetime": FLOAT_DURATION,
		"scale": INITIAL_SCALE,
		"font_size": int(48 * size_multiplier),
	})

	set_process(true)
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font

	for t: Dictionary in _texts:
		if t.opacity <= 0.01:
			continue

		var text_color := Color(t.color.r, t.color.g, t.color.b, t.opacity)

		# Contrast-aware outline: dark text gets white outline, light text gets black
		var brightness: float = t.color.r * 0.299 + t.color.g * 0.587 + t.color.b * 0.114
		var outline_color: Color
		if brightness < 0.3:
			outline_color = Color(1, 1, 1, t.opacity * 0.9)
		else:
			outline_color = Color(0, 0, 0, t.opacity * 0.9)

		var font_size: int = int(t.font_size * t.scale)
		var pos: Vector2 = t.position

		# Center the text horizontally
		var text_size: Vector2 = font.get_string_size(t.text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		var draw_pos: Vector2 = pos - Vector2(text_size.x * 0.5, 0)

		# Draw outline (8 offset draws for thick outline effect)
		var outline_offset: float = 2.0
		for offset: Vector2 in [
			Vector2(-outline_offset, 0), Vector2(outline_offset, 0),
			Vector2(0, -outline_offset), Vector2(0, outline_offset),
			Vector2(-outline_offset, -outline_offset), Vector2(outline_offset, outline_offset),
			Vector2(-outline_offset, outline_offset), Vector2(outline_offset, -outline_offset)
		]:
			draw_string(font, draw_pos + offset, t.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline_color)

		# Draw main text
		draw_string(font, draw_pos, t.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)
