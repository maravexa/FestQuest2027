## SaveLoadPanel — Save/Load UI for the CyberGIRL Settings menu.
## Provides manual save, slot-based load, and auto-save toggle.
class_name SaveLoadPanel
extends PanelContainer

## Theme context for this screen's text roles. This screen previously took NO theme at all — it
## kept the engine's default white text inside a cyan device — so it now both attaches roles for
## size and follows CyberDeckThemeMgr for colour, like the rest of the CyberGIRL shell.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

var back_callback: Callable

var _content: VBoxContainer
var _heading: Label
var _save_btn: Button
var _load_btn: Button
var _auto_save_btn: Button
var _new_game_btn: Button
var _back_btn: Button

var _slot_list: VBoxContainer
var _confirm_panel: PanelContainer
var _confirm_label: Label
var _confirm_yes: Button
var _confirm_no: Button

var _status_label: Label
var _status_tween: Tween

var _selected_slot: String = ""
var _showing_slots: bool = false
var _showing_confirm: bool = false


func _ready() -> void:
	_build_ui()
	_refresh_auto_save_label()


func setup(context: Dictionary) -> void:
	pass


func _build_ui() -> void:
	MenuStyle.apply_black_background(self)

	var center: CenterContainer = CenterContainer.new()
	add_child(center)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 12)
	center.add_child(_content)

	# Heading
	_heading = Label.new()
	MenuStyle.style_heading(_heading, "===== Save / Load =====", 32)
	_content.add_child(_heading)

	# Separator
	var sep: Label = Label.new()
	sep.text = "─────────────────────────"
	sep.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	sep.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(sep)

	# Save Game button
	_save_btn = Button.new()
	_save_btn.text = "Save Game"
	MenuStyle.style_menu_button(_save_btn, 22, 350, 50)
	_save_btn.pressed.connect(_on_save_pressed)
	_content.add_child(_save_btn)

	# Load Game button
	_load_btn = Button.new()
	_load_btn.text = "Load Game"
	MenuStyle.style_menu_button(_load_btn, 22, 350, 50)
	_load_btn.pressed.connect(_on_load_pressed)
	_content.add_child(_load_btn)

	# Auto-save toggle
	_auto_save_btn = Button.new()
	MenuStyle.style_menu_button(_auto_save_btn, 22, 350, 50)
	_auto_save_btn.pressed.connect(_on_auto_save_toggle)
	_content.add_child(_auto_save_btn)

	# New Game button
	_new_game_btn = Button.new()
	_new_game_btn.text = "New Game"
	MenuStyle.style_menu_button(_new_game_btn, 18, 350, 40)
	_new_game_btn.pressed.connect(_on_new_game_pressed)
	_content.add_child(_new_game_btn)

	var sep2: Label = Label.new()
	sep2.text = "─────────────────────────"
	sep2.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	sep2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(sep2)

	# Back button
	_back_btn = Button.new()
	_back_btn.text = "Back"
	MenuStyle.style_menu_button(_back_btn, 22, 350, 50)
	_back_btn.pressed.connect(_on_back_pressed)
	_content.add_child(_back_btn)

	# Status label for confirmations
	_status_label = Label.new()
	UITextStandard.attach(_status_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_status_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.visible = false
	_content.add_child(_status_label)

	# Slot list container (hidden by default)
	_slot_list = VBoxContainer.new()
	_slot_list.add_theme_constant_override("separation", 8)
	_slot_list.visible = false
	_content.add_child(_slot_list)

	# Confirmation panel (hidden by default)
	_confirm_panel = PanelContainer.new()
	_confirm_panel.visible = false
	var confirm_box: VBoxContainer = VBoxContainer.new()
	confirm_box.add_theme_constant_override("separation", 10)
	_confirm_panel.add_child(confirm_box)

	_confirm_label = Label.new()
	_confirm_label.text = "Load this save? Unsaved progress will be lost."
	UITextStandard.attach(_confirm_label, UITextStandard.Role.BODY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_confirm_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))
	_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	confirm_box.add_child(_confirm_label)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	confirm_box.add_child(btn_row)

	_confirm_yes = Button.new()
	_confirm_yes.text = "Yes"
	MenuStyle.style_menu_button(_confirm_yes, 20, 120, 40)
	_confirm_yes.pressed.connect(_on_confirm_load)
	btn_row.add_child(_confirm_yes)

	_confirm_no = Button.new()
	_confirm_no.text = "No"
	MenuStyle.style_menu_button(_confirm_no, 20, 120, 40)
	_confirm_no.pressed.connect(_on_cancel_load)
	btn_row.add_child(_confirm_no)

	var confirm_bg: StyleBoxFlat = StyleBoxFlat.new()
	confirm_bg.bg_color = Color(0.1, 0.1, 0.15, 0.95)
	confirm_bg.border_color = Color(0.6, 0.4, 0.2, 0.8)
	confirm_bg.set_border_width_all(2)
	confirm_bg.set_corner_radius_all(8)
	confirm_bg.content_margin_top = 16
	confirm_bg.content_margin_bottom = 16
	confirm_bg.content_margin_left = 24
	confirm_bg.content_margin_right = 24
	_confirm_panel.add_theme_stylebox_override("panel", confirm_bg)

	_content.add_child(_confirm_panel)


func _refresh_auto_save_label() -> void:
	var state: String = "ON" if FF27SaveManager._auto_save_enabled else "OFF"
	_auto_save_btn.text = "Auto-Save: %s" % state


func _show_status(text: String, color: Color = Color(0.3, 1.0, 0.4)) -> void:
	if _status_tween and _status_tween.is_running():
		_status_tween.kill()

	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)
	_status_label.visible = true
	_status_label.modulate.a = 1.0

	_status_tween = create_tween()
	_status_tween.tween_interval(1.5)
	_status_tween.tween_property(_status_label, "modulate:a", 0.0, 0.5)
	_status_tween.tween_callback(func() -> void: _status_label.visible = false)


func _on_save_pressed() -> void:
	_hide_slots()
	_hide_confirm()
	var success: bool = FF27SaveManager.save_game("manual_1")
	if success:
		_show_status("Game Saved!")
	else:
		_show_status("Save Failed!", Color(1.0, 0.3, 0.3))


func _on_load_pressed() -> void:
	_hide_confirm()
	if _showing_slots:
		_hide_slots()
		return
	_show_slots()


func _on_auto_save_toggle() -> void:
	FF27SaveManager._auto_save_enabled = not FF27SaveManager._auto_save_enabled
	_refresh_auto_save_label()


func _on_new_game_pressed() -> void:
	_confirm_label.text = "Start a new game? All saves will be deleted."
	_confirm_panel.visible = true
	_showing_confirm = true
	_selected_slot = "__new_game__"


func _show_slots() -> void:
	_showing_slots = true
	_slot_list.visible = true

	# Clear existing children.
	for child: Node in _slot_list.get_children():
		child.queue_free()

	var slots: Array[Dictionary] = FF27SaveManager.get_save_slots()

	if slots.is_empty():
		var empty_label: Label = Label.new()
		empty_label.text = "No saves found."
		UITextStandard.attach(empty_label, UITextStandard.Role.BODY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_slot_list.add_child(empty_label)
		return

	for slot_meta: Dictionary in slots:
		var slot_name: String = slot_meta.get("slot", "unknown")
		var timestamp: String = slot_meta.get("timestamp", "---")
		var play_time: float = slot_meta.get("play_time", 0.0)
		var play_min: int = int(play_time / 60.0)
		var play_sec: int = int(fmod(play_time, 60.0))

		var btn: Button = Button.new()
		btn.text = "%s  |  %s  |  %dm %ds" % [slot_name, timestamp, play_min, play_sec]
		MenuStyle.style_menu_button(btn, 16, 500, 40)
		btn.pressed.connect(_on_slot_selected.bind(slot_name))
		_slot_list.add_child(btn)


func _hide_slots() -> void:
	_showing_slots = false
	_slot_list.visible = false


func _on_slot_selected(slot: String) -> void:
	_selected_slot = slot
	_confirm_label.text = "Load this save? Unsaved progress will be lost."
	_confirm_panel.visible = true
	_showing_confirm = true


func _on_confirm_load() -> void:
	_confirm_panel.visible = false
	_showing_confirm = false

	if _selected_slot == "__new_game__":
		# Delete all saves and reset to initial state.
		var slots: Array[Dictionary] = FF27SaveManager.get_save_slots()
		for slot_meta: Dictionary in slots:
			FF27SaveManager.delete_save(slot_meta.get("slot", ""))
		FF27SaveManager.new_game()
		_show_status("Starting fresh...")
		await get_tree().create_timer(0.3).timeout
		GameLayerMgr.pop_layer()
		GameLayerMgr.close_cyber_girl()
		return

	_hide_slots()
	var success: bool = FF27SaveManager.load_game(_selected_slot)
	if success:
		_show_status("Game Loaded!")
		# Close CyberGIRL menu after a short delay.
		await get_tree().create_timer(0.3).timeout
		GameLayerMgr.pop_layer()
		GameLayerMgr.close_cyber_girl()
	else:
		_show_status("Load Failed!", Color(1.0, 0.3, 0.3))


func _on_cancel_load() -> void:
	_confirm_panel.visible = false
	_showing_confirm = false
	_selected_slot = ""


func _hide_confirm() -> void:
	_confirm_panel.visible = false
	_showing_confirm = false


func _on_back_pressed() -> void:
	if back_callback.is_valid():
		back_callback.call()
	else:
		GameLayerMgr.pop_layer()
