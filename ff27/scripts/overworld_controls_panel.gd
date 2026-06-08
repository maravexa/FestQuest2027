## OverworldControlsPanel — the rebindable key-mapping screen reached from the Overworld pause
## menu's "Controls" button. Lists every managed input action (KeybindManager), grouped by
## category, each with a button showing its current key. Clicking a key button puts that row into
## "listening" mode; the next key the player presses becomes the new binding (Esc cancels). A
## footer offers "Reset to Defaults" and "Back".
##
## All bindings live in KeybindManager — this panel is a pure view/editor over it and re-reads the
## label for any row through `binding_changed`, so an auto-unbound (displaced) row updates itself
## the moment a key is reassigned away from it. Built entirely in code, reusing the shared MenuStyle
## chrome so it reads like the rest of the menus. Hosted on the pause CanvasLayer (PROCESS_MODE_ALWAYS),
## so it keeps receiving input while the game tree is paused.
class_name OverworldControlsPanel
extends Control

## Emitted when the player backs out (Back button or Esc while not listening).
signal back_requested

## action(StringName) → its key Button, so binding_changed can refresh a single row in place.
var _rows: Dictionary = {}

## True while waiting to capture a key for _listening_action; the next key press commits the rebind.
var _listening: bool = false
var _listening_action: StringName = &""
var _listening_button: Button = null

var _status_label: Label = null

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false

func _ready() -> void:
	KeybindManager.binding_changed.connect(_on_binding_changed)

func _build_ui() -> void:
	# Dimmed full-screen backdrop that swallows clicks so the menu behind stays inert (modal).
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(620, 0)
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Controls"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Click a binding, then press a key to reassign it. Esc cancels."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	vbox.add_child(hint)

	# Scrollable list of category headers + binding rows, height-capped so a long list scrolls
	# instead of overflowing the screen.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 460)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	_populate_rows(list)

	# Status line for one-off feedback (e.g. an auto-unbind notice). Empty most of the time.
	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_status_label.custom_minimum_size = Vector2(0, 18)
	vbox.add_child(_status_label)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	vbox.add_child(footer)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Defaults"
	MenuStyle.style_menu_button(reset_btn, 16, 200, 42)
	reset_btn.pressed.connect(_on_reset_all)
	footer.add_child(reset_btn)

	var back_btn := Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 16, 160, 42)
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(_emit_back)
	footer.add_child(back_btn)

## Builds the category headers and one row per managed action under `list`.
func _populate_rows(list: VBoxContainer) -> void:
	var current_category: String = ""
	for entry: Dictionary in KeybindManager.get_actions():
		var category: String = str(entry["category"])
		if category != current_category:
			current_category = category
			var header := Label.new()
			header.text = category
			header.add_theme_font_size_override("font_size", 17)
			header.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
			# A little breathing room above each new section (not the first).
			if not _rows.is_empty():
				var spacer := Control.new()
				spacer.custom_minimum_size = Vector2(0, 8)
				list.add_child(spacer)
			list.add_child(header)
		list.add_child(_build_row(entry["action"], str(entry["label"])))

## Builds a single binding row: the action label on the left, the current-key button on the right.
func _build_row(action: StringName, label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = label_text
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var key_button := Button.new()
	key_button.text = KeybindManager.get_key_label(action)
	key_button.clip_text = true
	MenuStyle.style_menu_button(key_button, 15, 180, 38)
	key_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	key_button.pressed.connect(_begin_listen.bind(action, key_button))
	row.add_child(key_button)

	_rows[action] = key_button
	return row

# ---------------------------------------------------------------------------
# Show / hide
# ---------------------------------------------------------------------------

## Opens the panel: makes it visible, drops any stale listening state, and resyncs every row
## label from KeybindManager (in case a binding changed while it was hidden).
func open() -> void:
	_cancel_listen()
	_status_label.text = ""
	_refresh_all()
	visible = true

# ---------------------------------------------------------------------------
# Rebind flow
# ---------------------------------------------------------------------------

## Puts a row into listening mode. Any previous listening row is restored first, so only one row
## ever waits for a key at a time.
func _begin_listen(action: StringName, button: Button) -> void:
	_cancel_listen()
	_listening = true
	_listening_action = action
	_listening_button = button
	_status_label.text = ""
	button.text = "Press a key…"

## Restores the listening row's label and leaves listening mode. Safe to call when not listening.
func _cancel_listen() -> void:
	if _listening and is_instance_valid(_listening_button):
		_listening_button.text = KeybindManager.get_key_label(_listening_action)
	_listening = false
	_listening_action = &""
	_listening_button = null

## Commits the captured keycode to the listening action through KeybindManager, noting if it
## displaced another action's binding. The actual label refresh happens via binding_changed.
func _commit(keycode: int) -> void:
	var action: StringName = _listening_action
	# End listening before the rebind so binding_changed's refresh sees the final label, not the
	# transient "Press a key…" text.
	_listening = false
	_listening_action = &""
	_listening_button = null

	var displaced: StringName = KeybindManager.action_using(keycode, action)
	KeybindManager.rebind(action, keycode)

	if displaced != &"":
		_status_label.text = "%s was unbound (key reassigned)." % _label_for(displaced)
	else:
		_status_label.text = ""

func _on_reset_all() -> void:
	_cancel_listen()
	KeybindManager.reset_all()
	_status_label.text = "All controls reset to defaults."

func _emit_back() -> void:
	_cancel_listen()
	back_requested.emit()

# ---------------------------------------------------------------------------
# Sync
# ---------------------------------------------------------------------------

## Refreshes one row (or every row when `action` is empty, e.g. after Reset to Defaults). If the
## row being refreshed is the one currently listening, listening is dropped so its label settles.
func _on_binding_changed(action: StringName) -> void:
	if action == &"":
		_refresh_all()
		return
	if _listening and action == _listening_action:
		_listening = false
		_listening_action = &""
		_listening_button = null
	if _rows.has(action):
		(_rows[action] as Button).text = KeybindManager.get_key_label(action)

func _refresh_all() -> void:
	for action: StringName in _rows:
		(_rows[action] as Button).text = KeybindManager.get_key_label(action)

## The human label authored for an action in KeybindManager.ACTIONS (falls back to the raw id).
func _label_for(action: StringName) -> String:
	for entry: Dictionary in KeybindManager.get_actions():
		if entry["action"] == action:
			return str(entry["label"])
	return str(action)

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## While listening, the next key press commits the rebind (Esc cancels). Otherwise Esc backs out.
## Handled in _unhandled_input and accept_event'd so a captured key (or the back-out Esc) never
## also reaches the player controller or the pause menu beneath.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if _listening:
		if event is InputEventKey and event.pressed and not event.echo:
			accept_event()
			var keycode: int = (event as InputEventKey).keycode
			if keycode == KEY_ESCAPE:
				_cancel_listen()
			else:
				_commit(keycode)
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		_emit_back()
