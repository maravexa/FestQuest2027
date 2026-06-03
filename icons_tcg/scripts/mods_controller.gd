## ModsController — the Mods submenu, reached from the Icons & Minions splash via the MODS
## button. It clones the main menu's format (a "MODS" title above a column of equal,
## responsively-sized buttons spanning the title's width) and carries the same ProfileBar
## top bar. Its Sandbox Mode, Deck Editor, and Card Editor buttons launch their tools by
## emitting signals the host (TCGMainController) acts on, so the actual launch/return flow
## stays in one place. The Developer Console button is a toggle (not a launcher): it flips the
## global DevTools state that controls whether the ">" Developer Console button appears on the
## ProfileBar, with an ON/OFF indicator to its right showing the current state. Hosted as a
## child of TCGMainController, which shows/hides its menu and listens for back_requested; it
## never frees itself or touches the parent layer directly.
class_name ModsController
extends PanelContainer

signal back_requested
signal sandbox_requested
signal deck_editor_requested
signal card_editor_requested

## Colours for the Developer Console toggle's ON/OFF indicator: green when on, red when off.
const TOGGLE_ON_COLOR: Color = Color("#5CE65C")
const TOGGLE_OFF_COLOR: Color = Color("#C0392B")

## The ON/OFF indicator beside the Developer Console toggle, reflecting the DevTools state.
var _console_state_label: Label = null

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()

func _build_ui() -> void:
	# Outer margins frame the screen; the top margin clears the ProfileBar overlay.
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	# A row of [spacer | content column | spacer] centers the column horizontally and sizes it
	# to the middle 60% of the row: the spacers and column expand at a 1 : 3 : 1 stretch ratio
	# (3 / (1 + 3 + 1) = 60%), matching the main menu.
	var row: HBoxContainer = HBoxContainer.new()
	frame.add_child(row)

	var left_spacer: Control = Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_spacer.size_flags_stretch_ratio = 1.0
	row.add_child(left_spacer)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 3.0
	column.add_theme_constant_override("separation", 24)
	row.add_child(column)

	var right_spacer: Control = Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_spacer.size_flags_stretch_ratio = 1.0
	row.add_child(right_spacer)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "MODS", 108)
	column.add_child(title)

	var sandbox_btn: Button = _make_button("SANDBOX MODE")
	sandbox_btn.pressed.connect(func() -> void: sandbox_requested.emit())
	column.add_child(sandbox_btn)

	var deck_btn: Button = _make_button("DECK EDITOR")
	deck_btn.pressed.connect(func() -> void: deck_editor_requested.emit())
	column.add_child(deck_btn)

	var editor_btn: Button = _make_button("CARD EDITOR")
	editor_btn.pressed.connect(func() -> void: card_editor_requested.emit())
	column.add_child(editor_btn)

	# Developer Console: a toggle (not a launcher) for whether the ">" dev-console button appears
	# on the ProfileBar. The button fills the column like its siblings; an ON/OFF indicator,
	# coloured green for on / red for off, sits to its right showing the current DevTools state.
	var console_row: HBoxContainer = HBoxContainer.new()
	console_row.size_flags_horizontal = Control.SIZE_FILL
	console_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	console_row.add_theme_constant_override("separation", 16)
	column.add_child(console_row)

	var console_btn: Button = _make_button("DEVELOPER CONSOLE")
	console_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	console_btn.pressed.connect(_on_console_toggle_pressed)
	console_row.add_child(console_btn)

	_console_state_label = Label.new()
	_console_state_label.add_theme_font_size_override("font_size", 56)
	_console_state_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_console_state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_console_state_label.custom_minimum_size = Vector2(160, 0)
	_console_state_label.add_theme_constant_override("outline_size", 4)
	_console_state_label.add_theme_color_override("font_outline_color", Color.BLACK)
	console_row.add_child(_console_state_label)

	var back_btn: Button = _make_button("BACK")
	# BACK reads as the leave action: grey fill, red border + text.
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# One large, responsive font size shared by every button.
	MenuStyle.normalize_button_fonts([sandbox_btn, deck_btn, editor_btn, console_btn, back_btn], 120, 16)

	# Reflect the current toggle state, and keep the indicator in sync if it changes elsewhere.
	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _refresh_console_state())
	_refresh_console_state()

	# Identical top bar (profile left, Shop button right) overlaid on top of the menu.
	add_child(ProfileBar.new())

## Flips the global DevTools toggle that shows/hides the ProfileBar's ">" Developer Console
## button. The ON/OFF indicator refreshes via the button_visible_changed signal.
func _on_console_toggle_pressed() -> void:
	DevTools.toggle_button_visible()

## Updates the ON/OFF indicator to the current DevTools state: "ON" in green, "OFF" in red.
func _refresh_console_state() -> void:
	if _console_state_label == null:
		return
	var on: bool = DevTools.is_button_visible()
	_console_state_label.text = "ON" if on else "OFF"
	_console_state_label.add_theme_color_override("font_color", TOGGLE_ON_COLOR if on else TOGGLE_OFF_COLOR)

## Builds a menu button that fills the column width (set by the title) and shares the
## remaining vertical space equally with its siblings. clip_text keeps the button's own
## text from inflating its layout width so the column stays as wide as the title.
func _make_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	return btn
