## BoardBackground — themed background behind the Icons TCG board.
## Draws parchment (S25-S26) or cyber (FF27/S27) theme via _draw().
## Instantiated and themed by CardBattleController based on launch context.
class_name BoardBackground
extends Control

var _theme_name: String = "cyber"
var _opponent_image: TextureRect = null
var _player_image: TextureRect = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = -1
	resized.connect(queue_redraw)
	_opponent_image = _make_half_image(0.0, 0.5)
	_player_image = _make_half_image(0.5, 1.0)
	add_child(_opponent_image)
	add_child(_player_image)

func _make_half_image(top_anchor: float, bottom_anchor: float) -> TextureRect:
	var image := TextureRect.new()
	image.anchor_left = 0.0
	image.anchor_top = top_anchor
	image.anchor_right = 1.0
	image.anchor_bottom = bottom_anchor
	image.offset_left = 0.0
	image.offset_top = 0.0
	image.offset_right = 0.0
	image.offset_bottom = 0.0
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return image

## Paints independently chosen art under each player's half. Null keeps that half transparent so
## the procedural parchment/cyber theme remains the fallback. The art is cover-cropped, never warped.
func set_half_backgrounds(player_texture: Texture2D, opponent_texture: Texture2D) -> void:
	if not is_instance_valid(_player_image) or not is_instance_valid(_opponent_image):
		return
	_player_image.texture = player_texture
	_opponent_image.texture = opponent_texture

func apply_parchment_theme() -> void:
	_theme_name = "parchment"
	queue_redraw()

func apply_cyber_theme() -> void:
	_theme_name = "cyber"
	queue_redraw()

func _draw() -> void:
	match _theme_name:
		"parchment":
			_draw_parchment()
		_:
			_draw_cyber()

func _draw_parchment() -> void:
	var w := size.x
	var h := size.y

	# Base: warm dark brown — like an old tavern table
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.12, 0.10, 0.07, 1.0))

	# Subtle horizontal grain lines (aged parchment effect)
	var line_color := Color(0.15, 0.12, 0.08, 0.15)
	var y_pos := 0.0
	while y_pos < h:
		var offset := sin(y_pos * 0.05) * 3.0
		draw_line(
			Vector2(0.0, y_pos + offset),
			Vector2(w, y_pos + offset + sin(y_pos * 0.03) * 2.0),
			line_color, 1.0
		)
		y_pos += 40.0

	# Subtle vertical fold lines at ~33% and ~66% width
	for x_frac: float in [0.33, 0.66]:
		draw_line(
			Vector2(w * x_frac, 0.0),
			Vector2(w * x_frac + 2.0, h),
			Color(0.1, 0.08, 0.05, 0.1), 1.5
		)

func _draw_cyber() -> void:
	var w := size.x
	var h := size.y

	# Base: very dark blue-black
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.02, 0.02, 0.06, 1.0))

	# Subtle cyan grid lines
	var grid_color := Color(0.0, 0.4, 0.6, 0.06)
	var grid_spacing := 60.0

	var x := 0.0
	while x <= w:
		draw_line(Vector2(x, 0.0), Vector2(x, h), grid_color, 0.5)
		x += grid_spacing

	var y := 0.0
	while y <= h:
		draw_line(Vector2(0.0, y), Vector2(w, y), grid_color, 0.5)
		y += grid_spacing

	# Center glow line at the divider area
	var center_y := h * 0.5
	draw_line(
		Vector2(0.0, center_y),
		Vector2(w, center_y),
		Color(0.0, 0.5, 0.8, 0.15), 2.0
	)

	# Accent dots at grid intersections
	x = 0.0
	while x <= w:
		y = 0.0
		while y <= h:
			draw_circle(Vector2(x, y), 1.5, Color(0.0, 0.4, 0.6, 0.08))
			y += grid_spacing
		x += grid_spacing
