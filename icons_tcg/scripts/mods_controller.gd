## ModsController — the Mods submenu, reached from the Icons & Minions splash via the MODS
## button. It clones the main menu's format (a "MODS" title above a column of equal,
## responsively-sized buttons spanning the title's width) and carries the same ProfileBar
## top bar. The Sandbox Mode button launches its tool by emitting a signal the host
## (TCGMainController) acts on, so that launch/return flow stays in one place. The Dev Console,
## Deck Editor, and Card Editor buttons are toggles (not launchers): each flips a
## global DevTools state and shows a coloured ON/OFF indicator pinned inside its own right edge.
##   - Dev Console gates the ">_" dev-console button on every ProfileBar.
##   - Deck Editor / Card Editor gate the DECK EDITOR / CARD EDITOR buttons on the shared
##     EditorNavBar (the bottom bar on the Shop / Deck Builder / Deck Editor / Card Editor
##     screens), so those tools are reachable from the deck builder only once toggled on here.
## Hosted as a child of TCGMainController, which shows/hides its menu and listens for
## back_requested; it never frees itself or touches the parent layer directly.
class_name ModsController
extends PanelContainer

signal back_requested
signal sandbox_requested

## Colours for a toggle button's ON/OFF indicator: green when on, red when off.
const TOGGLE_ON_COLOR: Color = Color("#5CE65C")
const TOGGLE_OFF_COLOR: Color = Color("#C0392B")

## The ON/OFF indicators pinned inside each toggle button, kept in sync with the DevTools state.
var _console_indicator: Label = null
var _deck_editor_indicator: Label = null
var _card_editor_indicator: Label = null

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

	# Sandbox Mode stays a plain launcher (updated on a later pass).
	var sandbox_btn: Button = _make_button("SANDBOX MODE")
	sandbox_btn.pressed.connect(func() -> void: sandbox_requested.emit())
	column.add_child(sandbox_btn)

	# Deck Editor / Card Editor: toggles for the DECK EDITOR / CARD EDITOR buttons on the shared
	# EditorNavBar. Flipping them here shows/hides those buttons on the deck builder bottom bar.
	var deck: Array = _make_toggle_button("DECK EDITOR")
	var deck_btn: Button = deck[0]
	var deck_label: Label = deck[1]
	_deck_editor_indicator = deck[2]
	deck_btn.pressed.connect(func() -> void: DevTools.toggle_deck_editor_enabled())
	column.add_child(deck_btn)

	var card: Array = _make_toggle_button("CARD EDITOR")
	var card_btn: Button = card[0]
	var card_label: Label = card[1]
	_card_editor_indicator = card[2]
	card_btn.pressed.connect(func() -> void: DevTools.toggle_card_editor_enabled())
	column.add_child(card_btn)

	# Dev Console: a toggle for whether the ">_" dev-console button appears on the ProfileBar.
	var console: Array = _make_toggle_button("DEV CONSOLE")
	var console_btn: Button = console[0]
	var console_label: Label = console[1]
	_console_indicator = console[2]
	console_btn.pressed.connect(func() -> void: DevTools.toggle_button_visible())
	column.add_child(console_btn)

	var back_btn: Button = _make_button("BACK")
	# BACK reads as the leave action: grey fill, red border + text.
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# One responsive font size shared across EVERY button, sized to FILL the buttons vertically. The
	# plain-text buttons (Sandbox / Back) are measured by their box; the toggle buttons render their
	# text through a child label (so the label and the ON/OFF indicator never overlap), so those
	# labels are measured too. A single height fit over all of them picks the size that fills the
	# shortest button and applies it uniformly, so the text grows to fill each tall menu button rather
	# than reading small. Width is not a constraint — every button/label clips its text instead.
	# NOTE: fill_ratio is left at its 1.0 default on purpose. A ratio > 1.0 sizes the font so its line
	# height exceeds the plain buttons' content box, which makes their layout minimum height exceed the
	# equal share the column hands them; they then overflow and squeeze the toggle buttons, whose
	# labels are the binding fit constraint, so the size oscillates every layout pass and the screen
	# relayouts forever (a hard UI freeze). Keep fill_ratio <= 1.0 here.
	MenuStyle.normalize_button_and_label_fonts_to_height(
		[sandbox_btn, back_btn], [deck_label, card_label, console_label], 200, 16)
	# Lock each ON/OFF indicator to its label's font size. Connected AFTER normalize so, on every
	# resize, the label is sized first and the indicator reads the freshly-set size (no lag).
	for pair: Array in [[deck_label, _deck_editor_indicator], [card_label, _card_editor_indicator],
			[console_label, _console_indicator]]:
		var lbl: Label = pair[0]
		var ind: Label = pair[1]
		lbl.resized.connect(func() -> void: _sync_indicator_font(lbl, ind))
		_sync_indicator_font.call_deferred(lbl, ind)

	# Reflect the current toggle states, and keep the indicators in sync if they change elsewhere.
	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.deck_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.card_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	_refresh_states()

	# Identical top bar (profile left, Shop button right) overlaid on top of the menu.
	add_child(ProfileBar.new())

## Updates every toggle's ON/OFF indicator to its current DevTools state.
func _refresh_states() -> void:
	_apply_indicator(_console_indicator, DevTools.is_button_visible())
	_apply_indicator(_deck_editor_indicator, DevTools.is_deck_editor_enabled())
	_apply_indicator(_card_editor_indicator, DevTools.is_card_editor_enabled())

## Sets one indicator to "ON" (green) or "OFF" (red).
func _apply_indicator(indicator: Label, on: bool) -> void:
	if indicator == null:
		return
	indicator.text = "ON" if on else "OFF"
	indicator.add_theme_color_override("font_color", TOGGLE_ON_COLOR if on else TOGGLE_OFF_COLOR)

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

## Builds a full-width toggle button (the same width as the other menu buttons). Its text and a
## coloured ON/OFF indicator live in a child row that fills the button: the label expands to take
## the left, the indicator takes only its own width on the right, so the two can never overlap and
## the whole thing reads as one bordered button rather than a button with a label floating beside
## it. Returns [button, label, indicator] so the caller can wire the press, normalize the label,
## and keep the indicator in sync.
func _make_toggle_button(text: String) -> Array:
	# A plain styled button with no text of its own — the row below renders the text.
	var btn: Button = Button.new()
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2.ZERO

	# Fill the button's content area (inset by its content margins), mouse-transparent so clicks
	# pass through to the button beneath.
	var row: HBoxContainer = HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 20
	row.offset_right = -20
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var label: Label = Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.add_theme_color_override("font_color", Color.WHITE)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)

	var indicator: Label = Label.new()
	indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	indicator.add_theme_constant_override("outline_size", 4)
	indicator.add_theme_color_override("font_outline_color", Color.BLACK)
	indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(indicator)

	return [btn, label, indicator]

## Matches an indicator label's font size to its sibling text label's current font size.
func _sync_indicator_font(label: Label, indicator: Label) -> void:
	if not is_instance_valid(label) or not is_instance_valid(indicator):
		return
	var fs: int = label.get_theme_font_size("font_size")
	if fs > 0 and indicator.get_theme_font_size("font_size") != fs:
		indicator.add_theme_font_size_override("font_size", fs)
