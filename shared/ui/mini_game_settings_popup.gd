## MiniGameSettingsPopup — the per-mini-game Settings popup opened from the shared pause menu's
## "Settings" button. A modal framed panel with the three tabs down the LEFT side (Controls, Audio,
## Video) and the selected tab's settings on the RIGHT, exactly as a desktop settings dialog reads.
##
## Every setting it shows and writes is scoped to ONE mini-game (the `game` id passed to open(), e.g.
## "tcg" / "empire"); it is a pure view/editor over MiniGameSettings, which owns the per-game state
## and persistence. So editing the TCG's controls or graphics here never touches the TD's, the
## Arena's, etc. — the isolation lives in the manager; this popup just renders the active game's slice.
##
##   • Controls — every rebindable hotkey for this game, grouped by category. Click a key button, then
##     press the new key; the manager handles conflicts (it unbinds a clashing key within this game).
##     Esc while capturing cancels the rebind rather than closing the popup.
##   • Audio   — the one tab that is NOT per-game: it embeds the shared AudioSettingsPanel, which
##     edits AudioMgr's global master/music/sfx mix. Sound belongs to the whole game, so scoping it
##     per mini-game would mean a player who muted the music still hearing it one screen over. The
##     panel says so on its face, and Reset-to-Defaults on this tab resets the mix, not this game.
##   • Video   — two sections. DISPLAY is global (window resolution / fullscreen, read and written
##     straight through VideoSettings, which is the autoload that actually applies them to the
##     DisplayServer); below it sit this game's own graphics options, if it has any. Click a value
##     to cycle it. Reset-to-Defaults on this tab resets the per-game half only — the display mode
##     is a device preference shared with every other screen, so it is not this game's to discard.
##
## Built entirely in code on the shared MenuStyle chrome, and runs on PROCESS_MODE_ALWAYS so it keeps
## taking input while the mini-game tree is paused beneath it.
class_name MiniGameSettingsPopup
extends Control

## Emitted when the popup is dismissed (Close button or Esc), so the host pause menu can drop its
## reference and resume taking Esc itself.
signal closed

## The three tabs, in sidebar order.
const TABS: Array[Dictionary] = [
	{"id": &"controls", "label": "Controls", "enabled": true},
	{"id": &"audio",    "label": "Audio",    "enabled": true},
	{"id": &"video",    "label": "Video",    "enabled": true},
]

## The global VideoSettings keys the Video tab's DISPLAY section offers, in display order.
##
## Deliberately just the window ones. The rest of VideoSettings.ORDER (render distance, clouds,
## water quality, …) drives the 3D overworld and means nothing to a mini-game — but resolution and
## fullscreen mean something everywhere, and without them the portable Icons TCG standalone (which
## never shows the overworld pause menu that hosts OverworldVideoPanel) shipped with no way at all
## to change display mode, despite VideoSettings already applying both at boot.
const DISPLAY_KEYS: Array[StringName] = [&"resolution_index", &"fullscreen", &"ui_scale"]

var _game: StringName = &""
var _active_tab: StringName = &"controls"

var _title_label: Label
var _content_host: Control
var _tab_buttons: Dictionary = {}        # tab id(StringName) → Button
var _pad_buttons: Dictionary = {}
var _panel: PanelContainer
var _main_split: BoxContainer
var _sidebar: BoxContainer
var _rows: Array[BoxContainer] = []
var _footer_buttons: Array[Button] = []
var _divider: VSeparator
var _control_buttons: Dictionary = {}    # action(StringName) → value Button
var _video_buttons: Dictionary = {}      # key(StringName) → value Button
var _display_buttons: Dictionary = {}    # VideoSettings key(StringName) → value Button
var _reset_button: Button
var _status_label: Label

## Non-empty while waiting for the player to press a key for a rebind: { action, button, prev_text }.
var _capturing: Dictionary = {}


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_shell()
	visible = false


func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	MiniGameSettings.controls_changed.connect(_on_controls_changed)
	MiniGameSettings.video_changed.connect(_on_video_changed)
	# The DISPLAY rows write through VideoSettings, which can also be changed from elsewhere
	# (the overworld's own Video panel), so follow its signal rather than only our own clicks.
	VideoSettings.changed.connect(_on_display_changed)
	resized.connect(_fit_shell)
	_fit_shell.call_deferred()


# ---------------------------------------------------------------------------
# Shell
# ---------------------------------------------------------------------------

func _build_shell() -> void:
	# Dimmed full-screen backdrop that swallows clicks so the pause menu behind stays inert (modal).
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
	_panel = panel
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(740, 540)
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	panel.add_child(outer)

	_title_label = Label.new()
	_title_label.text = "Settings"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.add_theme_font_size_override("font_size", 26)
	_title_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	outer.add_child(_title_label)

	# Main split: tab sidebar on the left, content on the right.
	var main := BoxContainer.new()
	_main_split = main
	main.add_theme_constant_override("separation", 16)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(main)

	var sidebar := BoxContainer.new()
	sidebar.vertical = true
	_sidebar = sidebar
	sidebar.add_theme_constant_override("separation", 8)
	sidebar.custom_minimum_size = Vector2(170, 0)
	main.add_child(sidebar)
	for tab: Dictionary in TABS:
		var btn := Button.new()
		btn.text = str(tab["label"])
		btn.toggle_mode = true  # so the active tab renders in its pressed state
		MenuStyle.style_menu_button(btn, 18, 160, 46)
		# `enabled` greys a tab that has nothing to configure yet. All three are live today; the
		# hook stays because it is how the next stub tab gets added without a special case.
		if not bool(tab["enabled"]):
			MenuStyle.style_disabled_button(btn)
		var id: StringName = tab["id"]
		btn.pressed.connect(_select_tab.bind(id))
		sidebar.add_child(btn)
		_tab_buttons[id] = btn

	var sep := VSeparator.new()
	_divider = sep
	main.add_child(sep)

	_content_host = VBoxContainer.new()
	_content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_content_host)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", UITouch.font_px(13))
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_status_label.custom_minimum_size = Vector2(0, 18)
	outer.add_child(_status_label)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	outer.add_child(footer)

	_reset_button = Button.new()
	_reset_button.text = "Reset to Defaults"
	MenuStyle.style_menu_button(_reset_button, 16, 200, 42)
	_reset_button.pressed.connect(_on_reset)
	footer.add_child(_reset_button)
	_footer_buttons.append(_reset_button)

	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_menu_button(close_btn, 16, 160, 42)
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_close)
	footer.add_child(close_btn)
	_footer_buttons.append(close_btn)


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------

## Opens the popup for a mini-game id (the pause context's prefix, e.g. "tcg"). Rebuilds the per-game
## content and shows `start_tab` (Controls by default). A no-op for an unmanaged game id.
func open(game: StringName, start_tab: StringName = &"controls") -> void:
	if not MiniGameSettings.has_game(game):
		push_warning("MiniGameSettingsPopup: no settings for game '%s'" % game)
		return
	_game = game
	_cancel_capture()
	_status_label.text = ""
	var game_label: String = MiniGameSettings.game_name(game)
	_title_label.text = ("%s — Settings" % game_label) if game_label != "" else "Settings"
	_select_tab(start_tab if _tab_buttons.has(start_tab) else &"controls")
	visible = true
	# Seed keyboard / controller focus on the tab list. Without a focus owner Godot's directional
	# walk has nowhere to start, and ui_focus_next has no default pad binding — so the popup opened
	# reachable only by mouse. Deferred so it lands after the tab rebuild above.
	_focus_first_tab.call_deferred()


## Focuses the first tab button, so the arrows / d-pad have somewhere to walk from.
func _focus_first_tab() -> void:
	for id: StringName in _tab_buttons:
		var btn: Button = _tab_buttons[id] as Button
		if btn != null and btn.is_inside_tree() and btn.visible:
			btn.grab_focus()
			return


func _close() -> void:
	_cancel_capture()
	visible = false
	closed.emit()
	queue_free()


# ---------------------------------------------------------------------------
# Tabs
# ---------------------------------------------------------------------------

func _select_tab(tab: StringName) -> void:
	_active_tab = tab
	_cancel_capture()
	# Highlight the active tab; rebuild the right-hand content for it.
	for id: StringName in _tab_buttons:
		(_tab_buttons[id] as Button).button_pressed = (id == tab)
	for child: Node in _content_host.get_children():
		child.queue_free()
	_rows.clear()
	_control_buttons.clear()
	_pad_buttons.clear()
	_video_buttons.clear()
	_display_buttons.clear()
	match tab:
		&"controls":
			_build_controls_tab()
		&"audio":
			_build_audio_tab()
		&"video":
			_build_video_tab()
	# Every tab is resettable now; on Audio it resets the global mix rather than this game's
	# settings, which _on_reset's status line spells out.
	_reset_button.disabled = false
	_fit_shell.call_deferred()


# ---------------------------------------------------------------------------
# Controls tab
# ---------------------------------------------------------------------------

func _build_controls_tab() -> void:
	var hint_text: String = "Choose a Key or Pad binding, then press the replacement. Esc cancels."
	var hint := _make_hint(hint_text)
	_content_host.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_host.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var current_category: String = ""
	for entry: Dictionary in MiniGameSettings.controls_for(_game):
		var category: String = str(entry["category"])
		if category != current_category:
			current_category = category
			list.add_child(_make_category_header(category))
		list.add_child(_build_control_row(entry))

	var aim_specs := MiniGameSettings.video_specs_for(_game).filter(func(spec: Dictionary) -> bool: return spec.get("section","") == "controls")
	if not aim_specs.is_empty():
		list.add_child(_make_category_header("Aim"))
		for spec: Dictionary in aim_specs: list.add_child(_build_video_row(spec.key))


func _build_control_row(entry: Dictionary) -> BoxContainer:
	var action: StringName = entry["action"]
	var row := BoxContainer.new()
	_rows.append(row)
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = str(entry["label"])
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var pad_button := Button.new()
	pad_button.text = "Pad: " + MiniGameSettings.get_joy_label(_game, action)
	pad_button.clip_text = true
	MenuStyle.style_menu_button(pad_button, 15, 140, 38)
	pad_button.pressed.connect(_begin_capture.bind(action, pad_button, "pad"))
	row.add_child(pad_button)
	_pad_buttons[action] = pad_button

	var key_button := Button.new()
	key_button.text = MiniGameSettings.get_key_label(_game, action)
	key_button.clip_text = true
	MenuStyle.style_menu_button(key_button, 15, 170, 38)
	key_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	key_button.pressed.connect(_begin_capture.bind(action, key_button))
	row.add_child(key_button)

	_control_buttons[action] = key_button
	return row


# ---------------------------------------------------------------------------
# Audio tab
# ---------------------------------------------------------------------------

## The only tab whose contents are global rather than scoped to `_game` — see the class docs. The
## shared panel is embedded rather than duplicated so this tab, the title screen, the CyberGIRL and
## the TCG profile all edit the same mix through the same widget.
func _build_audio_tab() -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	_content_host.add_child(spacer)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_host.add_child(scroll)
	scroll.add_child(AudioSettingsPanel.new())

	var tail := Control.new()
	tail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_host.add_child(tail)


# ---------------------------------------------------------------------------
# Video tab
# ---------------------------------------------------------------------------

func _build_video_tab() -> void:
	var hint := _make_hint("Click a value to cycle it. Display settings apply to the whole game.")
	_content_host.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_host.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	list.add_child(_make_category_header("Display"))
	for key: StringName in DISPLAY_KEYS:
		list.add_child(_build_display_row(key))

	list.add_child(_make_category_header(MiniGameSettings.game_name(_game)))
	var specs: Array = MiniGameSettings.video_specs_for(_game).filter(func(spec: Dictionary) -> bool: return spec.get("section","") != "controls")
	if specs.is_empty():
		# Say so rather than leaving the section blank. A game earns per-game rows once its renderer
		# actually reads one; until then an honest empty beats switches wired to nothing.
		list.add_child(_make_hint("No graphics options for this game yet."))
		return
	for spec: Dictionary in specs:
		list.add_child(_build_video_row(spec["key"]))


## A DISPLAY row: global window setting, read/written straight through VideoSettings (which applies
## it to the DisplayServer and persists it) rather than through this game's MiniGameSettings slice.
func _build_display_row(key: StringName) -> BoxContainer:
	var row := BoxContainer.new()
	_rows.append(row)
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = VideoSettings.label_for(key)
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var value_button := Button.new()
	value_button.text = VideoSettings.display_value(key)
	value_button.clip_text = true
	MenuStyle.style_menu_button(value_button, 15, 170, 38)
	value_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	value_button.pressed.connect(func() -> void: VideoSettings.cycle(key))
	row.add_child(value_button)

	_display_buttons[key] = value_button
	return row


func _build_video_row(key: StringName) -> BoxContainer:
	var row := BoxContainer.new()
	_rows.append(row)
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = MiniGameSettings.video_label(_game, key)
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var value_button := Button.new()
	value_button.text = MiniGameSettings.video_display(_game, key)
	value_button.clip_text = true
	MenuStyle.style_menu_button(value_button, 15, 170, 38)
	value_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	value_button.pressed.connect(func() -> void: MiniGameSettings.cycle_video(_game, key))
	row.add_child(value_button)

	_video_buttons[key] = value_button
	return row


# ---------------------------------------------------------------------------
# Key-capture (rebind)
# ---------------------------------------------------------------------------

## Starts listening for the next key press to bind to `action`. The row button shows the prompt; a
## second key press (handled in _input) commits the rebind, and Esc cancels.
func _begin_capture(action: StringName, button: Button, kind: String = "key") -> void:
	_cancel_capture()
	_capturing = {"action": action, "button": button, "prev_text": button.text, "kind": kind}
	button.text = "Move / press pad…" if kind == "pad" else "Press a key…"
	_status_label.text = ""

## Restores the captured row's label and clears the capture state. Safe to call when not capturing.
func _cancel_capture() -> void:
	if _capturing.is_empty():
		return
	var button: Button = _capturing.get("button")
	if is_instance_valid(button):
		button.text = str(_capturing.get("prev_text", button.text))
	_capturing = {}


# ---------------------------------------------------------------------------
# Sync (manager → UI)
# ---------------------------------------------------------------------------

func _on_controls_changed(game: StringName, action: StringName) -> void:
	if game != _game or _active_tab != &"controls":
		return
	if action == &"":
		_select_tab(&"controls")
		return
	if _pad_buttons.has(action):
		(_pad_buttons[action] as Button).text = "Pad: " + MiniGameSettings.get_joy_label(_game, action)
	if _control_buttons.has(action):
		(_control_buttons[action] as Button).text = MiniGameSettings.get_key_label(_game, action)


func _on_video_changed(game: StringName, key: StringName) -> void:
	if game != _game or _active_tab != &"video":
		return
	if key == &"":
		for k: StringName in _video_buttons:
			(_video_buttons[k] as Button).text = MiniGameSettings.video_display(_game, k)
		return
	if _video_buttons.has(key):
		(_video_buttons[key] as Button).text = MiniGameSettings.video_display(_game, key)


## Repaints the DISPLAY rows when a window setting moves — including from another screen.
func _on_display_changed(key: StringName) -> void:
	if _active_tab != &"video":
		return
	if key == &"":
		for k: StringName in _display_buttons:
			(_display_buttons[k] as Button).text = VideoSettings.display_value(k)
		return
	if _display_buttons.has(key):
		(_display_buttons[key] as Button).text = VideoSettings.display_value(key)


# ---------------------------------------------------------------------------
# Reset
# ---------------------------------------------------------------------------

func _on_reset() -> void:
	match _active_tab:
		&"controls":
			MiniGameSettings.reset_controls(_game)
			_status_label.text = "Controls reset to defaults."
		&"audio":
			AudioMgr.reset_mix()
			_status_label.text = "Audio levels reset to defaults (all games)."
		&"video":
			# DISPLAY remains device-wide and is not reset here. Owner-backed rows explicitly reset
			# their shared owner too (Elements' Animation Speed is the TCG pacing preference).
			MiniGameSettings.reset_video(_game)
			if MiniGameSettings.video_specs_for(_game).is_empty():
				_status_label.text = "This game has no per-game video settings to reset."
			else:
				_status_label.text = "%s video settings reset to defaults%s." % [
					MiniGameSettings.game_name(_game),
					" (including shared Animation Speed)" if _game == &"iconic_elements" else ""]


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _make_hint(text: String) -> Label:
	var hint := Label.new()
	hint.text = text
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", UITouch.font_px(13))
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	return hint

func _make_category_header(text: String) -> Label:
	var header := Label.new()
	header.text = text.to_upper()
	header.add_theme_font_size_override("font_size", UITouch.font_px(14))
	header.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	return header


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## Handled in _input (which runs before the pause menu's _unhandled_input) so this popup takes Esc
## and the rebind keystroke first. While capturing, the next key press commits the rebind (Esc
## cancels it); otherwise Esc closes the popup. Only key presses are consumed, so button clicks
## still reach the UI.
func _input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if not visible: return
	if event is InputEventKey and (not event.pressed or event.echo): return
	if not _capturing.is_empty():
		if event is InputEventKey and event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_cancel_capture()
			return
		var pad := str(_capturing.get("kind", "key")) == "pad"
		if pad and ((event is InputEventJoypadButton and event.pressed) or (event is InputEventJoypadMotion and absf(event.axis_value) >= 0.65)):
			var action: StringName = _capturing.action
			_capturing = {}
			MiniGameSettings.rebind_pad(_game, action, event)
			get_viewport().set_input_as_handled()
		elif not pad and event is InputEventKey:
			var action: StringName = _capturing.action
			_capturing = {}
			MiniGameSettings.rebind(_game, action, int(event.keycode))
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _fit_shell() -> void:
	if _panel == null: return
	var available := get_viewport_rect().size - Vector2(24, 24)
	var narrow := available.x < 740.0
	_panel.custom_minimum_size = Vector2(minf(740, maxf(1, available.x)), minf(540, maxf(1, available.y)))
	_panel.size = _panel.custom_minimum_size
	_main_split.vertical = narrow
	_sidebar.vertical = not narrow
	_sidebar.custom_minimum_size.x = 0 if narrow else 170
	_divider.visible = not narrow
	for button: Button in _tab_buttons.values():
		button.custom_minimum_size.x = 0 if narrow else 160
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for button: Button in _footer_buttons:
		button.custom_minimum_size.x = 0 if narrow else (200 if button == _reset_button else 160)
	for row: BoxContainer in _rows:
		row.vertical = available.x < 500.0
		for child: Node in row.get_children():
			if child is Label:
				child.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Focus remains on the same control when the orientation changes.
