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

## Static, non-animating preview numbers shown during target hover. Unlike the floating
## texts above they neither drift nor fade — they sit on each affected creature (like the
## translucent damage tracers) until cleared, so the player can read exactly how much damage
## or healing a hovered attack would deal before committing.
## Each: { position: Vector2 (local), text: String, color: Color, font_size: int }
var _preview_texts: Array[Dictionary] = []

const FLOAT_DURATION: float = 1.5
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


## Replaces the static hover-preview numbers. Entries: { global_pos: Vector2, text: String,
## color: Color, size_multiplier: float (optional, default 1.0) }. These don't animate — they
## stay until the next set_preview_text() / clear_preview_text(), mirroring the tracer overlay.
func set_preview_text(entries: Array[Dictionary]) -> void:
	_preview_texts.clear()
	var inv: Transform2D = get_global_transform().affine_inverse()
	for e: Dictionary in entries:
		_preview_texts.append({
			"position": inv * (e["global_pos"] as Vector2),
			"text": String(e["text"]),
			"color": e["color"] as Color,
			"font_size": int(48 * float(e.get("size_multiplier", 1.0))),
		})
	queue_redraw()


func clear_preview_text() -> void:
	if _preview_texts.is_empty():
		return
	_preview_texts.clear()
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font

	for t: Dictionary in _texts:
		if t.opacity <= 0.01:
			continue
		_draw_label(font, t.position, t.text, t.color, t.opacity, int(t.font_size * t.scale))

	# Static hover-preview numbers — full opacity, no scale animation.
	for p: Dictionary in _preview_texts:
		_draw_label(font, p.position, p.text, p.color, 1.0, p.font_size)


## Draws a single outlined number centered horizontally on center_pos. Shared by the animated
## floating texts and the static hover-preview numbers so both read identically.
func _draw_label(font: Font, center_pos: Vector2, text: String, color: Color, opacity: float, font_size: int) -> void:
	var text_color := Color(color.r, color.g, color.b, opacity)

	# Contrast-aware outline: dark text gets white outline, light text gets black
	var brightness: float = color.r * 0.299 + color.g * 0.587 + color.b * 0.114
	var outline_color: Color
	if brightness < 0.3:
		outline_color = Color(1, 1, 1, opacity * 0.9)
	else:
		outline_color = Color(0, 0, 0, opacity * 0.9)

	# Center the text horizontally
	var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	var draw_pos: Vector2 = center_pos - Vector2(text_size.x * 0.5, 0)

	# Draw outline (8 offset draws for thick outline effect)
	var outline_offset: float = 2.0
	for offset: Vector2 in [
		Vector2(-outline_offset, 0), Vector2(outline_offset, 0),
		Vector2(0, -outline_offset), Vector2(0, outline_offset),
		Vector2(-outline_offset, -outline_offset), Vector2(outline_offset, outline_offset),
		Vector2(-outline_offset, outline_offset), Vector2(outline_offset, -outline_offset)
	]:
		draw_string(font, draw_pos + offset, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline_color)

	# Draw main text
	draw_string(font, draw_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)
