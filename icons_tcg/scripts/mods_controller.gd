## ModsController — the Mods submenu, reached from the Icons & Minions splash via the MODS
## button. It clones the main menu's format (a "MODS" title above a column of equal,
## responsively-sized buttons spanning the title's width) and carries the same ProfileBar
## top bar. Its buttons launch the three modding/free-play tools — Sandbox Mode, Deck
## Builder, Card Editor — by emitting signals the host (TCGMainController) acts on, so the
## actual launch/return flow stays in one place. Hosted as a child of TCGMainController,
## which shows/hides its menu and listens for back_requested; it never frees itself or
## touches the parent layer directly.
class_name ModsController
extends PanelContainer

signal back_requested
signal sandbox_requested
signal deck_builder_requested
signal card_editor_requested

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

	var deck_btn: Button = _make_button("DECK BUILDER")
	deck_btn.pressed.connect(func() -> void: deck_builder_requested.emit())
	column.add_child(deck_btn)

	var editor_btn: Button = _make_button("CARD EDITOR")
	editor_btn.pressed.connect(func() -> void: card_editor_requested.emit())
	column.add_child(editor_btn)

	# A blank, invisible button between Card Editor and Back. It occupies an equal slot in the
	# column so the four real buttons keep the same height/spacing as the five-button main menu
	# and Back sits at the bottom — but it draws nothing and ignores input.
	var spacer_btn: Button = _make_button("")
	spacer_btn.disabled = true
	spacer_btn.focus_mode = Control.FOCUS_NONE
	spacer_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer_btn.modulate = Color(1, 1, 1, 0)
	column.add_child(spacer_btn)

	var back_btn: Button = _make_button("BACK")
	# BACK reads as the leave action: grey fill, red border + text.
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# One large, responsive font size shared by every button.
	MenuStyle.normalize_button_fonts([sandbox_btn, deck_btn, editor_btn, back_btn], 120, 16)

	# Identical top bar (profile left, Shop button right) overlaid on top of the menu.
	add_child(ProfileBar.new())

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
