## SaveSlotCard — displays a single save slot with thumbnail, metadata, and save/load buttons.
## Built programmatically in _ready(). Configure via exported properties before adding to tree.
class_name SaveSlotCard
extends PanelContainer

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so roles are attached with `keep_color`: the role supplies size + outline,
## the palette keeps supplying colour.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

signal save_requested(slot_index: int)
signal load_requested(slot_index: int)

@export var slot_index: int = 0
@export var is_auto: bool = false

var has_data: bool = false

var _thumbnail: TextureRect
var _empty_thumb: ColorRect
var _empty_thumb_label: Label
var _slot_label: Label
var _layer_badge: Label
var _timestamp_label: Label
var _playtime_label: Label
var _save_btn: Button
var _load_btn: Button

var _normal_style: StyleBoxFlat
var _hover_style: StyleBoxFlat
var _badge_style: StyleBoxFlat


func _ready() -> void:
	_build_ui()
	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	_apply_theme()
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _build_ui() -> void:
	_normal_style = StyleBoxFlat.new()
	_normal_style.set_border_width_all(1)
	_normal_style.set_corner_radius_all(8)
	_normal_style.content_margin_top = 14
	_normal_style.content_margin_bottom = 14
	_normal_style.content_margin_left = 14
	_normal_style.content_margin_right = 14
	add_theme_stylebox_override("panel", _normal_style)

	_hover_style = _normal_style.duplicate()

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	add_child(hbox)

	# -- Thumbnail --
	var thumb_container := Control.new()
	thumb_container.custom_minimum_size = Vector2(96, 54)
	hbox.add_child(thumb_container)

	_thumbnail = TextureRect.new()
	_thumbnail.custom_minimum_size = Vector2(96, 54)
	_thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_thumbnail.visible = false
	thumb_container.add_child(_thumbnail)

	_empty_thumb = ColorRect.new()
	_empty_thumb.custom_minimum_size = Vector2(96, 54)
	_empty_thumb.color = Color(0.08, 0.08, 0.1, 0.8)
	thumb_container.add_child(_empty_thumb)

	_empty_thumb_label = Label.new()
	_empty_thumb_label.text = "+"
	UITextStandard.attach(_empty_thumb_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_empty_thumb_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_thumb_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_thumb_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty_thumb.add_child(_empty_thumb_label)

	# -- Info column --
	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 4)
	hbox.add_child(info_vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	info_vbox.add_child(top_row)

	_slot_label = Label.new()
	UITextStandard.attach(_slot_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	top_row.add_child(_slot_label)

	_layer_badge = Label.new()
	UITextStandard.attach(_layer_badge, UITextStandard.Role.SECTION, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_layer_badge.visible = false
	_badge_style = StyleBoxFlat.new()
	_badge_style.set_corner_radius_all(4)
	_badge_style.content_margin_top = 2
	_badge_style.content_margin_bottom = 2
	_badge_style.content_margin_left = 6
	_badge_style.content_margin_right = 6
	_layer_badge.add_theme_stylebox_override("normal", _badge_style)
	top_row.add_child(_layer_badge)

	_timestamp_label = Label.new()
	UITextStandard.attach(_timestamp_label, UITextStandard.Role.CAPTION, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_timestamp_label.visible = false
	info_vbox.add_child(_timestamp_label)

	_playtime_label = Label.new()
	UITextStandard.attach(_playtime_label, UITextStandard.Role.CAPTION, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_playtime_label.visible = false
	info_vbox.add_child(_playtime_label)

	# -- Button column --
	var btn_vbox := VBoxContainer.new()
	btn_vbox.add_theme_constant_override("separation", 4)
	btn_vbox.size_flags_vertical = SIZE_SHRINK_CENTER
	hbox.add_child(btn_vbox)

	_save_btn = Button.new()
	_save_btn.text = "SAVE"
	_save_btn.pressed.connect(func() -> void: save_requested.emit(slot_index))
	btn_vbox.add_child(_save_btn)

	_load_btn = Button.new()
	_load_btn.text = "LOAD"
	_load_btn.pressed.connect(func() -> void: load_requested.emit(slot_index))
	btn_vbox.add_child(_load_btn)

	# Initial state
	if is_auto:
		_save_btn.visible = false
		_slot_label.text = "Auto-save"
	else:
		_slot_label.text = "Slot %d" % slot_index


func _apply_theme() -> void:
	if not _normal_style or not _hover_style:
		return

	_normal_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_cell")
	_normal_style.border_color = CyberDeckThemeMgr.get_color(&"border_normal")
	_hover_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_hover")
	_hover_style.border_color = CyberDeckThemeMgr.get_color(&"border_normal")

	if _badge_style:
		_badge_style.bg_color = CyberDeckThemeMgr.get_color(&"border_faint")

	if _empty_thumb_label:
		_empty_thumb_label.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"dim"))
	if _slot_label:
		_slot_label.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"primary"))
	if _layer_badge:
		_layer_badge.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"dim"))
	if _timestamp_label:
		_timestamp_label.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"dim"))
	if _playtime_label:
		_playtime_label.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"dim"))

	if _save_btn:
		_style_slot_button(_save_btn, CyberDeckThemeMgr.get_color(&"primary"))
	if _load_btn:
		_style_slot_button(_load_btn, CyberDeckThemeMgr.get_color(&"dim"))


func populate(metadata: Dictionary) -> void:
	has_data = true

	# Thumbnail
	var thumb_path: String = metadata.get("screenshot_path", "")
	if thumb_path != "" and FileAccess.file_exists(thumb_path):
		var img := Image.load_from_file(thumb_path)
		if img != null:
			var tex := ImageTexture.create_from_image(img)
			_thumbnail.texture = tex
			_thumbnail.visible = true
			_empty_thumb.visible = false
		else:
			_thumbnail.visible = false
			_empty_thumb.visible = true
	else:
		_thumbnail.visible = false
		_empty_thumb.visible = true

	# Layer badge
	var layer_id: String = metadata.get("active_layer", "unknown")
	_layer_badge.text = _layer_display_name(layer_id)
	_layer_badge.visible = true

	# Timestamp
	var ts: String = metadata.get("timestamp", "")
	_timestamp_label.text = _format_timestamp(ts)
	_timestamp_label.visible = true

	# Playtime
	var seconds: int = int(metadata.get("playtime_seconds", 0))
	_playtime_label.text = _format_playtime(seconds)
	_playtime_label.visible = true

	# Buttons
	_save_btn.visible = not is_auto
	_load_btn.visible = true

	# Slot label
	if is_auto:
		_slot_label.text = "Auto-save"
	else:
		_slot_label.text = "Slot %d" % slot_index

	modulate.a = 1.0


func set_empty() -> void:
	has_data = false
	_thumbnail.visible = false
	_empty_thumb.visible = true
	_layer_badge.visible = false
	_timestamp_label.visible = false
	_playtime_label.visible = false
	_save_btn.visible = not is_auto
	_load_btn.visible = false

	if is_auto:
		_slot_label.text = "Auto-save — Empty"
	else:
		_slot_label.text = "Slot %d — Empty" % slot_index

	modulate.a = 0.6


func _layer_display_name(layer_id: String) -> String:
	match layer_id:
		"ff27":
			return "3D Overworld"
		"icons_tcg":
			return "TCG Match"
		_:
			return "Unknown"


func _format_timestamp(iso_string: String) -> String:
	if iso_string.is_empty():
		return "Unknown date"
	var parts := iso_string.split("T")
	if parts.size() < 2:
		return iso_string
	var date_part: String = parts[0]
	var time_part: String = parts[1].left(5)
	return "%s \u2014 %s" % [date_part, time_part]


func _format_playtime(total_seconds: int) -> String:
	var hours: int = int(total_seconds / 3600.0)
	var minutes: int = int((total_seconds % 3600) / 60.0)
	if hours > 0:
		return "%dh %02dm played" % [hours, minutes]
	return "%dm played" % minutes


func _style_slot_button(btn: Button, color: Color) -> void:
	UITextStandard.attach(btn, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	btn.custom_minimum_size = Vector2(70, 28)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.border_color = color
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(4)
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate()
	hover.bg_color = CyberDeckThemeMgr.get_color(&"bg_hover")
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.1, 0.1, 0.12, 1.0)
	btn.add_theme_stylebox_override("pressed", pressed)

	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", color)
	btn.add_theme_color_override("font_hover_color", CyberDeckThemeMgr.get_color(&"primary"))
	btn.add_theme_color_override("font_pressed_color", CyberDeckThemeMgr.get_color(&"dim"))


func _on_mouse_entered() -> void:
	add_theme_stylebox_override("panel", _hover_style)


func _on_mouse_exited() -> void:
	add_theme_stylebox_override("panel", _normal_style)
