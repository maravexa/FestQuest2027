## AudioSettingsPopup — a framed modal around AudioSettingsPanel, for the settings screens that
## have no tab strip to embed the panel into.
##
## Used by the title screen's Settings button, the CyberGIRL Settings screen's Audio row, and the
## Icons TCG Player Profile → Settings → AUDIO button. The mini-game pause menu does NOT use this:
## it already has a tabbed dialog (MiniGameSettingsPopup) and embeds the bare panel in its Audio tab.
##
## Shows itself over whatever is beneath, swallows clicks so the screen behind stays inert, and
## takes Esc in _input (ahead of any host's _unhandled_input) so closing the popup never doubles as
## "leave the screen". Frees itself on close after emitting `closed`.
class_name AudioSettingsPopup
extends Control

## Emitted when the popup is dismissed, so a host can drop its reference and resume taking Esc.
signal closed

var _panel: AudioSettingsPanel


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


## Convenience constructor: builds the popup, parents it to `host` and returns it.
static func open_over(host: Node) -> AudioSettingsPopup:
	var popup := AudioSettingsPopup.new()
	host.add_child(popup)
	return popup


func _build() -> void:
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
	panel.custom_minimum_size = Vector2(700, 0)
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	panel.add_child(margin)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 18)
	margin.add_child(outer)

	var title := Label.new()
	title.text = "Audio"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	outer.add_child(title)

	_panel = AudioSettingsPanel.new()
	outer.add_child(_panel)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	outer.add_child(footer)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Defaults"
	MenuStyle.style_menu_button(reset_btn, 16, 200, 42)
	reset_btn.pressed.connect(AudioMgr.reset_mix)
	footer.add_child(reset_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_menu_button(close_btn, 16, 160, 42)
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_close)
	footer.add_child(close_btn)


func _close() -> void:
	closed.emit()
	queue_free()


## Handled in _input rather than _unhandled_input so this popup consumes Esc before the screen
## underneath, which would otherwise navigate away behind it.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()
