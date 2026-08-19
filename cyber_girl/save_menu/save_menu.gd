## SaveMenu — CyberGIRL detail view for managing save slots.
## Slot 0 is auto-save (load-only). Slots 1–5 are manual saves.
## Builds its own UI in _ready(). Opened via _open_detail("save_menu") in CyberGirlMenu.
class_name SaveMenu
extends Control

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so roles are attached with `keep_color`: the role supplies size + outline,
## the palette keeps supplying colour.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

const SLOT_COUNT: int = 6

## Set by CyberGirlMenu._show_detail_scene() for back navigation.
var back_callback: Callable

var _slot_cards: Array[SaveSlotCard] = []
var _slot_list: VBoxContainer
var _dimmer: ColorRect
var _dialog_panel: PanelContainer
var _dialog_style: StyleBoxFlat
var _dialog_label: Label
var _dialog_sub_label: Label
var _confirm_btn: Button
var _cancel_btn: Button
var _toast_label: Label
var _toast_tween: Tween

## Stored references for _apply_theme() to update.
var _bg: ColorRect
var _sep: ColorRect
var _title: Label
var _back_btn: Button
var _section_headers: Array[Label] = []

var _pending_overwrite_slot: int = -1


func _ready() -> void:
	_build_ui()
	_refresh_all_slots()
	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	_apply_theme()


func _build_ui() -> void:
	# Background
	_bg = ColorRect.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)

	# Main layout
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 0)
	add_child(vbox)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 0)
	var header_margin := MarginContainer.new()
	header_margin.add_theme_constant_override("margin_top", 12)
	header_margin.add_theme_constant_override("margin_bottom", 12)
	header_margin.add_theme_constant_override("margin_left", 20)
	header_margin.add_theme_constant_override("margin_right", 20)
	header_margin.add_child(header)
	vbox.add_child(header_margin)

	_title = Label.new()
	_title.text = "SAVE / LOAD"
	UITextStandard.attach(_title, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)

	_back_btn = Button.new()
	_back_btn.text = "BACK"
	UITextStandard.attach(_back_btn, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_back_btn.pressed.connect(_on_back_pressed)
	header.add_child(_back_btn)

	# Separator
	_sep = ColorRect.new()
	_sep.custom_minimum_size.y = 1
	vbox.add_child(_sep)

	# Scroll area
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_slot_list = VBoxContainer.new()
	_slot_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slot_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_slot_list)

	var list_margin := MarginContainer.new()
	list_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_margin.add_theme_constant_override("margin_top", 16)
	list_margin.add_theme_constant_override("margin_bottom", 16)
	list_margin.add_theme_constant_override("margin_left", 20)
	list_margin.add_theme_constant_override("margin_right", 20)

	# Re-parent: slot_list inside margin inside scroll
	scroll.remove_child(_slot_list)
	list_margin.add_child(_slot_list)
	scroll.add_child(list_margin)

	# Auto-save section
	_add_section_header("AUTO-SAVE")
	var auto_card := _create_slot_card(0, true)
	_slot_list.add_child(auto_card)
	_slot_cards.append(auto_card)

	# Spacer
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 12
	_slot_list.add_child(spacer)

	# Manual saves section
	_add_section_header("MANUAL SAVES")
	for i: int in range(1, SLOT_COUNT):
		var card := _create_slot_card(i, false)
		_slot_list.add_child(card)
		_slot_cards.append(card)

	# Toast label (floating, bottom center)
	_toast_label = Label.new()
	UITextStandard.attach(_toast_label, UITextStandard.Role.BODY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_label.offset_top = -40
	_toast_label.offset_bottom = -20
	_toast_label.visible = false
	add_child(_toast_label)

	# Overwrite confirmation overlay
	_build_confirm_dialog()


func _add_section_header(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	UITextStandard.attach(lbl, UITextStandard.Role.SECTION, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_slot_list.add_child(lbl)
	_section_headers.append(lbl)


func _create_slot_card(idx: int, auto: bool) -> SaveSlotCard:
	var card := SaveSlotCard.new()
	card.slot_index = idx
	card.is_auto = auto
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.save_requested.connect(_on_save_requested)
	card.load_requested.connect(_on_load_requested)
	return card


func _build_confirm_dialog() -> void:
	_dimmer = ColorRect.new()
	_dimmer.color = Color(0.0, 0.0, 0.0, 0.6)
	_dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	_dimmer.visible = false
	add_child(_dimmer)

	_dialog_panel = PanelContainer.new()
	_dialog_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_dialog_panel.visible = false
	add_child(_dialog_panel)

	_dialog_style = StyleBoxFlat.new()
	_dialog_style.set_border_width_all(1)
	_dialog_style.set_corner_radius_all(12)
	_dialog_style.content_margin_top = 24
	_dialog_style.content_margin_bottom = 24
	_dialog_style.content_margin_left = 32
	_dialog_style.content_margin_right = 32
	_dialog_panel.add_theme_stylebox_override("panel", _dialog_style)

	var dvbox := VBoxContainer.new()
	dvbox.add_theme_constant_override("separation", 16)
	_dialog_panel.add_child(dvbox)

	_dialog_label = Label.new()
	_dialog_label.text = "OVERWRITE SLOT?"
	UITextStandard.attach(_dialog_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_dialog_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dvbox.add_child(_dialog_label)

	_dialog_sub_label = Label.new()
	_dialog_sub_label.text = "This action cannot be undone."
	UITextStandard.attach(_dialog_sub_label, UITextStandard.Role.BODY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_dialog_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dvbox.add_child(_dialog_sub_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	dvbox.add_child(btn_row)

	_confirm_btn = Button.new()
	_confirm_btn.text = "OVERWRITE"
	_confirm_btn.pressed.connect(_execute_overwrite)
	btn_row.add_child(_confirm_btn)

	_cancel_btn = Button.new()
	_cancel_btn.text = "CANCEL"
	_cancel_btn.pressed.connect(_cancel_overwrite)
	btn_row.add_child(_cancel_btn)


func _apply_theme() -> void:
	if not _bg:
		return

	_bg.color = CyberDeckThemeMgr.get_color(&"bg_solid")
	_sep.color = CyberDeckThemeMgr.get_color(&"faint")

	_title.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	_style_header_button(_back_btn)

	for lbl: Label in _section_headers:
		lbl.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	if _toast_label:
		_toast_label.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"primary"))

	if _dialog_style:
		_dialog_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_solid")
		_dialog_style.border_color = CyberDeckThemeMgr.get_color(&"faint")
	if _dialog_label:
		_dialog_label.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"primary"))
	if _dialog_sub_label:
		_dialog_sub_label.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"dim"))
	if _confirm_btn:
		_style_dialog_button(_confirm_btn, CyberDeckThemeMgr.get_color(&"primary"))
	if _cancel_btn:
		_style_dialog_button(_cancel_btn, CyberDeckThemeMgr.get_color(&"dim"))


# ---------------------------------------------------------------------------
# Slot refresh
# ---------------------------------------------------------------------------

func _refresh_all_slots() -> void:
	for card: SaveSlotCard in _slot_cards:
		var metadata: Dictionary = SaveManager.get_slot_metadata(card.slot_index)
		if metadata.is_empty():
			# Check FF27SaveManager for legacy saves without metadata
			var ff27_name: String = SaveManager.get_ff27_slot_name(card.slot_index)
			var ff27: Node = Engine.get_singleton("FF27SaveManager") if Engine.has_singleton("FF27SaveManager") else get_node_or_null("/root/FF27SaveManager")
			if ff27 != null and ff27.has_method("has_save") and ff27.has_save(ff27_name):
				var ff27_meta: Dictionary = ff27._read_metadata(ff27_name) if ff27.has_method("_read_metadata") else {}
				if not ff27_meta.is_empty():
					card.populate({
						"slot_index": card.slot_index,
						"is_auto": card.is_auto,
						"timestamp": ff27_meta.get("timestamp", ""),
						"playtime_seconds": int(ff27_meta.get("play_time", 0.0)),
						"active_layer": "ff27",
						"screenshot_path": "",
					})
				else:
					card.set_empty()
			else:
				card.set_empty()
		else:
			card.populate(metadata)


# ---------------------------------------------------------------------------
# Save flow
# ---------------------------------------------------------------------------

func _on_save_requested(slot_index: int) -> void:
	var card := _find_card(slot_index)
	if card == null:
		return

	if card.has_data:
		_pending_overwrite_slot = slot_index
		_dialog_label.text = "OVERWRITE SLOT %d?" % slot_index
		_dimmer.visible = true
		_dialog_panel.visible = true
	else:
		_execute_save(slot_index)


func _execute_overwrite() -> void:
	var slot: int = _pending_overwrite_slot
	_pending_overwrite_slot = -1
	_dimmer.visible = false
	_dialog_panel.visible = false
	_execute_save(slot)


func _cancel_overwrite() -> void:
	_pending_overwrite_slot = -1
	_dimmer.visible = false
	_dialog_panel.visible = false


func _execute_save(slot_index: int) -> void:
	# Save cross-layer state (includes metadata + thumbnail)
	var success: bool = SaveManager.save_game(slot_index)

	# Also save FF27-specific state with matching slot name
	var ff27: Node = get_node_or_null("/root/FF27SaveManager")
	if ff27 != null and ff27.has_method("save_game"):
		var ff27_name: String = SaveManager.get_ff27_slot_name(slot_index)
		ff27.save_game(ff27_name)

	if success:
		_show_toast("SAVED TO SLOT %d" % slot_index, CyberDeckThemeMgr.get_color(&"primary"))
		# Refresh just this slot
		var metadata: Dictionary = SaveManager.get_slot_metadata(slot_index)
		var card := _find_card(slot_index)
		if card != null and not metadata.is_empty():
			card.populate(metadata)
	else:
		_show_toast("SAVE FAILED", Color(1.0, 0.3, 0.3))


# ---------------------------------------------------------------------------
# Load flow
# ---------------------------------------------------------------------------

func _on_load_requested(slot_index: int) -> void:
	# Load cross-layer state
	var success: bool = SaveManager.load_game(slot_index)

	# Also load FF27-specific state
	var ff27: Node = get_node_or_null("/root/FF27SaveManager")
	if ff27 != null and ff27.has_method("load_game"):
		var ff27_name: String = SaveManager.get_ff27_slot_name(slot_index)
		if ff27.has_save(ff27_name):
			ff27.load_game(ff27_name)

	if success:
		_show_toast("LOADING...", CyberDeckThemeMgr.get_color(&"primary"))
		# Close CyberGIRL after a short delay
		await get_tree().create_timer(0.3).timeout
		GameLayerMgr.close_cyber_girl()
	else:
		_show_toast("LOAD FAILED", Color(1.0, 0.3, 0.3))


# ---------------------------------------------------------------------------
# Toast
# ---------------------------------------------------------------------------

func _show_toast(message: String, color: Color) -> void:
	if _toast_tween != null and _toast_tween.is_running():
		_toast_tween.kill()

	_toast_label.text = message
	_toast_label.add_theme_color_override("font_color", color)
	_toast_label.visible = true
	_toast_label.modulate.a = 1.0

	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.0)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(func() -> void: _toast_label.visible = false)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _find_card(slot_index: int) -> SaveSlotCard:
	for card: SaveSlotCard in _slot_cards:
		if card.slot_index == slot_index:
			return card
	return null


func _on_back_pressed() -> void:
	if back_callback.is_valid():
		back_callback.call()


func _style_header_button(btn: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.border_color = CyberDeckThemeMgr.get_color(&"faint")
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(4)
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate()
	hover.bg_color = CyberDeckThemeMgr.get_color(&"bg_hover")
	btn.add_theme_stylebox_override("hover", hover)

	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))
	btn.add_theme_color_override("font_hover_color", CyberDeckThemeMgr.get_color(&"primary"))


func _style_dialog_button(btn: Button, color: Color) -> void:
	UITextStandard.attach(btn, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	btn.custom_minimum_size = Vector2(100, 32)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.border_color = color
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	normal.content_margin_left = 16
	normal.content_margin_right = 16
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
