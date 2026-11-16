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
var _radio: JukeboxPanel
var _mixer_page: Control
var _radio_page: Control
var _mixer_button: Button
var _radio_button: Button


func _init() -> void:
	z_index = 100
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	(_panel._rows[&"master"]["slider"] as HSlider).grab_focus.call_deferred()

## Convenience constructor: builds the popup, parents it to `host` and returns it.
static func open_over(host: Node) -> AudioSettingsPopup:
	var popup := AudioSettingsPopup.new()
	host.add_child(popup)
	return popup


## Baseline sizes fit short screens; the mixer expands its rows, tracks, and text with its body.
const POPUP_UI_SCALE: float = 1.0
## How much of the screen the frame takes: anchor insets per side (0.06 = 88% of the width,
## 0.07 = 86% of the height).
const FRAME_INSET_H: float = 0.06
const FRAME_INSET_V: float = 0.07

func _build() -> void:
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	# The frame is anchored to most of the screen rather than centred at a fixed width, so the
	# mixer reads at the same proportion of a phone as of a desktop window.
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.anchor_left = FRAME_INSET_H
	panel.anchor_right = 1.0 - FRAME_INSET_H
	panel.anchor_top = FRAME_INSET_V
	panel.anchor_bottom = 1.0 - FRAME_INSET_V
	MenuStyle.apply_popup_panel(panel)
	add_child(panel)

	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	margin.add_child(outer)

	var title := Label.new()
	title.text = "Audio"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITouch.font_px(roundi(26.0 * POPUP_UI_SCALE)))
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	outer.add_child(title)

	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 12)
	outer.add_child(tabs)
	_mixer_button = Button.new()
	_mixer_button.text = "MIXER"
	MenuStyle.style_menu_button(_mixer_button, 16, 180, 42)
	_mixer_button.pressed.connect(_show_page.bind(false))
	tabs.add_child(_mixer_button)
	_radio_button = Button.new()
	_radio_button.text = "RADIO"
	MenuStyle.style_menu_button(_radio_button, 16, 180, 42)
	_radio_button.pressed.connect(_show_page.bind(true))
	tabs.add_child(_radio_button)

	# Equal-height mixer rows consume the full body, including their slider tracks.
	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)

	_mixer_page = VBoxContainer.new()
	_mixer_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mixer_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_mixer_page)
	_panel = AudioSettingsPanel.new()
	_panel.ui_scale = POPUP_UI_SCALE
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mixer_page.add_child(_panel)

	_radio_page = MarginContainer.new()
	_radio_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_radio_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_radio_page)
	_radio = JukeboxPanel.new()
	_radio.radio_mode = true
	_radio_page.add_child(_radio)
	_show_page(false)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 24)
	outer.add_child(footer)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Defaults"
	MenuStyle.style_menu_button(reset_btn, roundi(16.0 * POPUP_UI_SCALE), roundi(200.0 * POPUP_UI_SCALE), roundi(42.0 * POPUP_UI_SCALE))
	reset_btn.pressed.connect(AudioMgr.reset_mix)
	footer.add_child(reset_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_menu_button(close_btn, roundi(16.0 * POPUP_UI_SCALE), roundi(160.0 * POPUP_UI_SCALE), roundi(42.0 * POPUP_UI_SCALE))
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_close)
	footer.add_child(close_btn)

func _show_page(radio: bool) -> void:
	if _mixer_page == null or _radio_page == null:
		return
	_mixer_page.visible = not radio
	_radio_page.visible = radio
	_mixer_button.disabled = not radio
	_radio_button.disabled = radio


func _close() -> void:
	closed.emit()
	queue_free()


## Handled in _input rather than _unhandled_input so this popup consumes Esc before the screen
## underneath, which would otherwise navigate away behind it.
func _input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()
