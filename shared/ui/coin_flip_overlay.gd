class_name CoinFlipOverlay
extends Control
## Short, input-blocking presentation of a match's already-resolved opening toss.

signal finished

const GOLD := Color("f2cc4d")
const INK := Color("17131f")
const SPIN_DURATION := 2.0
const RESULT_DURATION := 1.0
const FLIP_COUNT := 10
const FACE_ICON_PADDING := 24

var _coin: PanelContainer
var _face: Label
var _face_icon: TextureRect
var _result: Label
var winner_text := "FIRST PLAYER GOES FIRST"
## Optional pair of face textures. Empty preserves the standard I / II coin.
var face_textures: Array[Texture2D] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 200
	# Keep the board visible around a translucent horizontal banner. The full-size
	# root still catches input until the already-resolved toss has been presented.
	var banner := PanelContainer.new()
	banner.name = "CoinFlipBanner"
	banner.anchor_left = 0.0
	banner.anchor_top = 1.0 / 3.0
	banner.anchor_right = 1.0
	banner.anchor_bottom = 2.0 / 3.0
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var banner_style := StyleBoxFlat.new()
	banner_style.bg_color = Color(0.015, 0.015, 0.025, 0.84)
	banner_style.border_color = Color(GOLD, 0.72)
	banner_style.border_width_top = 2
	banner_style.border_width_bottom = 2
	banner.add_theme_stylebox_override("panel", banner_style)
	add_child(banner)

	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(centre)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 20)
	centre.add_child(column)
	var heading := Label.new()
	heading.text = "COIN FLIP"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 42)
	heading.add_theme_color_override("font_color", Color.WHITE)
	column.add_child(heading)

	var coin_holder := CenterContainer.new()
	coin_holder.custom_minimum_size = Vector2(180, 180)
	column.add_child(coin_holder)
	_coin = PanelContainer.new()
	_coin.custom_minimum_size = Vector2(160, 160)
	var coin_style := StyleBoxFlat.new()
	coin_style.bg_color = GOLD
	coin_style.border_color = Color.WHITE
	coin_style.set_border_width_all(5)
	coin_style.set_corner_radius_all(80)
	_coin.add_theme_stylebox_override("panel", coin_style)
	coin_holder.add_child(_coin)
	_face = Label.new()
	_face.text = "?"
	_face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_face.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_face.add_theme_font_size_override("font_size", 70)
	_face.add_theme_color_override("font_color", INK)
	_coin.add_child(_face)
	var face_icon_margin := MarginContainer.new()
	face_icon_margin.add_theme_constant_override("margin_left", FACE_ICON_PADDING)
	face_icon_margin.add_theme_constant_override("margin_top", FACE_ICON_PADDING)
	face_icon_margin.add_theme_constant_override("margin_right", FACE_ICON_PADDING)
	face_icon_margin.add_theme_constant_override("margin_bottom", FACE_ICON_PADDING)
	face_icon_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_coin.add_child(face_icon_margin)
	_face_icon = TextureRect.new()
	_face_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_face_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_face_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face_icon.visible = false
	face_icon_margin.add_child(_face_icon)

	_result = Label.new()
	_result.text = ""
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result.add_theme_font_size_override("font_size", 32)
	_result.add_theme_color_override("font_color", GOLD)
	column.add_child(_result)
	_play.call_deferred(winner_text)

func _play(winner_text: String) -> void:
	_coin.pivot_offset = _coin.size * 0.5
	var result_face := 0 if winner_text.begins_with("YOU") or winner_text.begins_with("PLAYER 1") else 1
	# Start on whichever side makes the final half-turn land on the resolved face. Swap faces only
	# while the whole coin is edge-on so the artwork reads as part of the rotating coin, not as a
	# separate image blinking over its surface.
	var visible_face := (result_face + FLIP_COUNT) % 2
	_set_face(visible_face)
	for _index in FLIP_COUNT:
		visible_face = 1 - visible_face
		var tween := create_tween()
		var half_flip := SPIN_DURATION / float(FLIP_COUNT * 2)
		tween.tween_property(_coin, "scale:x", 0.08, half_flip)
		tween.tween_callback(_set_face.bind(visible_face))
		tween.tween_property(_coin, "scale:x", 1.0, half_flip)
		await tween.finished
	_set_face(result_face)
	_result.text = winner_text
	# The resolved side remains readable for exactly one authored second.
	var settle := create_tween()
	settle.tween_property(_coin, "scale", Vector2(1.12, 1.12), 0.12)
	settle.tween_property(_coin, "scale", Vector2.ONE, 0.16)
	settle.tween_interval(RESULT_DURATION - 0.28)
	await settle.finished
	finished.emit()
	queue_free()

func _set_face(index: int) -> void:
	var uses_icons := face_textures.size() >= 2 and face_textures[index] != null
	_face.visible = not uses_icons
	_face_icon.visible = uses_icons
	if uses_icons:
		_face_icon.texture = face_textures[index]
	else:
		_face.text = "I" if index == 0 else "II"
