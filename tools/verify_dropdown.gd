## Run: godot --headless tools/verify_dropdown.tscn
extends Node

var failures: int = 0
var selections: Array[int] = []

func check(ok: bool, message: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", message])
	if not ok:
		failures += 1

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	get_viewport().push_input(event)

func _ready() -> void:
	var picker := ThemedDropdown.make(&"tcg_menu")
	picker.position = Vector2(40, 40)
	picker.size = Vector2(480, 64)
	picker.add_item("Choose a deck", 100)
	picker.add_separator("Decks")
	picker.add_item("Amber Knights", 42)
	picker.set_item_metadata(2, {"deck": "amber"})
	picker.set_item_text_color(2, Color.ORANGE)
	picker.add_item("Blue Mages", 93)
	picker.add_item("Blue locked", 94)
	picker.set_item_disabled(4, true)
	var portrait := GradientTexture2D.new()
	portrait.width = 32
	portrait.height = 128
	picker.set_item_icon(2, portrait)
	picker.item_selected.connect(func(idx: int) -> void: selections.append(idx))
	add_child(picker)
	await get_tree().process_frame
	await get_tree().process_frame
	check(picker.get_theme_font_size("font_size") >= 30, "tall selector uses available text height")
	picker.grab_focus()
	key(KEY_ENTER)
	await get_tree().process_frame
	await get_tree().process_frame
	check(picker._custom_popup_open and not picker.get_popup().visible, "keyboard opens only shared popup")
	check(picker._custom_rows.get_child(1).disabled, "group heading cannot be selected")
	picker._search.text = "bLuE"
	picker._search.text_changed.emit("bLuE")
	await get_tree().process_frame
	check(picker._matches == [3], "case insensitive filtering skips disabled choices")
	check(picker.item_count == 5 and selections.is_empty(), "filtering preserves items and does not select")
	key(KEY_ENTER)
	await get_tree().process_frame
	check(picker.get_selected_id() == 93 and selections == [3], "Enter emits original item index and ID")
	picker._show_custom_popup("amber")
	await get_tree().process_frame
	key(KEY_ENTER)
	await get_tree().process_frame
	check(picker.get_item_metadata(2) == {"deck": "amber"}, "filtering preserves caller metadata")
	check(picker.get_theme_color("font_color") == Color.ORANGE, "selection retains custom text color")
	check(picker.get_item_icon(2).get_size() == Vector2(128, 128), "portrait is bounded to square thumbnail")
	picker._show_custom_popup("no such deck")
	await get_tree().process_frame
	check(picker._matches.is_empty() and picker._custom_rows.get_child(0).text == "No matches", "empty results are explicit")
	key(KEY_ESCAPE)
	await get_tree().process_frame
	check(picker.selected == 2 and not picker._custom_popup_open and picker.has_focus(), "Escape preserves selection and restores focus")
	picker.select(3)
	await get_tree().process_frame
	check(picker.get_theme_color("font_color") != Color.ORANGE, "programmatic selection clears previous color")
	picker.disabled = true
	picker._show_custom_popup()
	check(not picker._custom_popup_open, "disabled selector cannot open")
	picker.disabled = false
	picker.position = Vector2(1800, 980)
	picker._show_custom_popup()
	await get_tree().process_frame
	var rect := Rect2(picker._custom_panel.position, picker._custom_panel.size)
	check(get_viewport().get_visible_rect().encloses(rect), "popup stays inside viewport at bottom right")
	picker._hide_custom_popup()
	picker.clear()
	picker.add_item("New uncolored entry", 42)
	picker.select(0)
	await get_tree().process_frame
	check(picker.get_item_text_color(0) != Color.ORANGE, "repopulation cannot inherit color by stale index")
	picker.position = Vector2(40, 40)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = picker.get_global_rect().get_center()
	click.pressed = true
	get_viewport().push_input(click, true)
	click = click.duplicate()
	click.pressed = false
	get_viewport().push_input(click, true)
	await get_tree().process_frame
	await get_tree().process_frame
	check(picker._custom_popup_open and not picker.get_popup().visible, "mouse opens only the shared popup")
	picker._hide_custom_popup()
	picker.grab_focus()
	var letter := InputEventKey.new()
	letter.keycode = KEY_N
	letter.unicode = 110
	letter.pressed = true
	get_viewport().push_input(letter)
	await get_tree().process_frame
	check(picker._custom_popup_open and picker._search.text == "n", "typing on focused face starts filtering directly")
	picker._hide_custom_popup()
	picker.queue_free()
	print("Dropdown verification: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
