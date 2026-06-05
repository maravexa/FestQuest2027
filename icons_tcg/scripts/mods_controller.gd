## ModsController — the Mods submenu, reached from the Icons & Minions splash via the MODS
## button. It clones the main menu's format (a "MODS" title above a column of equal,
## responsively-sized buttons spanning the title's width) and carries the same ProfileBar
## top bar. The Sandbox Mode button launches its tool by emitting a signal the host
## (TCGMainController) acts on, so that launch/return flow stays in one place. The Dev Tools
## button is a single toggle (not a launcher): it flips all three developer tools — the Dev
## Console, Deck Editor, and Card Editor — on or off together via DevTools, and shows a
## coloured ON/OFF indicator (on only when all three are enabled) pinned inside its right edge.
##   - Dev Console gates the ">_" dev-console button on every ProfileBar.
##   - Deck Editor / Card Editor gate the DECK EDITOR / CARD EDITOR buttons on the shared
##     EditorNavBar (the bottom bar on the Shop / Deck Builder / Deck Editor / Card Editor
##     screens), so those tools are reachable from the deck builder only once Dev Tools is on.
## Hosted as a child of TCGMainController, which shows/hides its menu and listens for
## back_requested; it never frees itself or touches the parent layer directly.
class_name ModsController
extends PanelContainer

signal back_requested
signal sandbox_requested

## Colours for a toggle button's ON/OFF indicator: green when on, red when off.
const TOGGLE_ON_COLOR: Color = Color("#5CE65C")
const TOGGLE_OFF_COLOR: Color = Color("#C0392B")

## Minimum width reserved on a toggle button's right edge for its ON/OFF badge, and the initial
## reservation used at build time. _sync_indicator_font widens it at runtime to whatever the badge
## needs at the button's font size. The button's own text is sized (by normalize_button_fonts) to fit
## the width LEFT of this margin, so the badge — pinned as an overlay inside this strip — never
## overlaps the label.
const TOGGLE_INDICATOR_MARGIN: int = 80

## Padding added around the badge text inside its reserved strip, so "ON"/"OFF" never touches the
## button's right edge or the label to its left.
const TOGGLE_INDICATOR_PADDING: int = 24

## The ON/OFF indicator pinned inside the DEV TOOLS toggle, kept in sync with the combined
## DevTools state (on only when all three developer tools are enabled).
var _dev_tools_indicator: Label = null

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

	# Dev Tools: one toggle that enables all three developer tools at once — the ">_" dev-console
	# button on every ProfileBar, plus the DECK EDITOR / CARD EDITOR buttons on the shared
	# EditorNavBar (the deck builder bottom bar). Flipping it here turns the whole set on/off.
	var dev: Array = _make_toggle_button("DEV TOOLS")
	var dev_btn: Button = dev[0]
	_dev_tools_indicator = dev[1]
	dev_btn.pressed.connect(func() -> void: DevTools.toggle_dev_tools_enabled())
	column.add_child(dev_btn)

	var back_btn: Button = _make_button("BACK")
	# BACK reads as the leave action: grey fill, red border + text.
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# One responsive font size shared by EVERY button, using the exact same width+height fit the main
	# menu uses (MenuStyle.normalize_button_fonts, same 120 / 16 / 0.85 parameters): the largest size
	# that fits inside every button's box, scaled to 85%, so the Mods column reads identically to the
	# main menu. This fit is stable by construction — the chosen size never makes a button's text taller
	# than the equal share the column gives it, so a button's minimum height never exceeds its share and
	# the layout can't oscillate. That is what the two earlier attempts got wrong: they grew the font
	# past a line-height fit, which is what froze the screen. Toggle buttons render their own text too
	# (their ON/OFF badge is a separate right-edge overlay that never feeds the fit), so they size in
	# lockstep with the plain buttons.
	MenuStyle.normalize_button_fonts(
		[sandbox_btn, dev_btn, back_btn], 120, 16, 0.85)
	# Match the ON/OFF badge to the button's own label size, widening the reserved right-edge strip
	# to fit. Connected AFTER normalize so the button's font is set first and the badge reads the fresh
	# size on every resize.
	dev_btn.resized.connect(func() -> void: _sync_indicator_font(dev_btn, _dev_tools_indicator))
	_sync_indicator_font.call_deferred(dev_btn, _dev_tools_indicator)

	# Reflect the current combined state, and keep the indicator in sync if any underlying toggle
	# changes elsewhere (each of the three still emits its own signal).
	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.deck_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.card_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	_refresh_states()

	# Identical top bar (profile left, Shop button right) overlaid on top of the menu.
	add_child(ProfileBar.new())

## Updates the DEV TOOLS toggle's ON/OFF indicator to the current combined DevTools state
## (on only when all three developer tools are enabled).
func _refresh_states() -> void:
	_apply_indicator(_dev_tools_indicator, DevTools.is_dev_tools_enabled())

## Sets one indicator to "ON" (green) or "OFF" (red).
func _apply_indicator(indicator: Label, on: bool) -> void:
	if indicator == null:
		return
	indicator.text = "ON" if on else "OFF"
	indicator.add_theme_color_override("font_color", TOGGLE_ON_COLOR if on else TOGGLE_OFF_COLOR)

## Builds a plain menu button that fills the column width (set by the title) and shares the remaining
## vertical space equally with its siblings, rendering its OWN text exactly like the main menu's
## buttons. clip_text keeps the text from inflating the layout width; the shared responsive size is
## applied later by MenuStyle.normalize_button_fonts (the same width+height fit the main menu uses).
func _make_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	# Menu button text reads from the left edge, matching the main menu.
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return btn

## Builds a full-width toggle button that renders its OWN text (left-aligned, exactly like the plain
## buttons and the main menu) with a coloured ON/OFF badge pinned as an overlay inside a reserved strip
## on its right edge. Rendering the text on the button itself — rather than a child label — lets the
## toggle be sized by the same width+height fit as every other button (MenuStyle.normalize_button_fonts),
## which is the proven-stable path. The badge is an anchored overlay whose size never feeds back into the
## layout, so it can't reintroduce the oscillation. The button's right content margin is widened to the
## badge's strip so the button's own text is fitted clear of it. Returns [button, indicator].
func _make_toggle_button(text: String) -> Array:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	# Reserve room on the right for the badge so the button's own text is fitted clear of it. Widening
	# the content margin shrinks the text's available width (which is what normalize_button_fonts
	# measures), keeping the label out of the strip the badge occupies.
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = btn.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null:
			sb.content_margin_right = TOGGLE_INDICATOR_MARGIN

	# The badge: pinned to the reserved strip on the right edge, mouse-transparent so clicks reach the
	# button. Its font is matched to the button's own label and the strip widened to fit it (see
	# _sync_indicator_font). clip_text keeps it from inflating anything.
	var indicator: Label = Label.new()
	indicator.anchor_left = 1.0
	indicator.anchor_right = 1.0
	indicator.anchor_top = 0.0
	indicator.anchor_bottom = 1.0
	indicator.offset_left = -(TOGGLE_INDICATOR_MARGIN - 6)
	indicator.offset_right = -12
	indicator.offset_top = 0
	indicator.offset_bottom = 0
	indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	indicator.clip_text = true
	indicator.add_theme_constant_override("outline_size", 4)
	indicator.add_theme_color_override("font_outline_color", Color.BLACK)
	indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(indicator)

	return [btn, indicator]

## Matches a toggle's ON/OFF badge to its button's current font size, then widens the reserved
## right-edge strip just enough to hold the badge at that size (so the button's left-aligned label
## stays fitted clear of it). The strip is a HORIZONTAL margin, and this menu's shared font fit is
## bound by button HEIGHT (the tall buttons fill vertically long before their wide text fills
## horizontally), so widening it never changes the fitted size — the badge never feeds back into
## normalize_button_fonts, and the layout can't oscillate.
func _sync_indicator_font(button: Button, indicator: Label) -> void:
	if not is_instance_valid(button) or not is_instance_valid(indicator):
		return
	var fs: int = button.get_theme_font_size("font_size")
	if fs <= 0:
		return
	# The badge reads at the SAME size as the button's own label.
	if indicator.get_theme_font_size("font_size") != fs:
		indicator.add_theme_font_size_override("font_size", fs)

	# Reserve a right-edge strip wide enough for the badge at this size. Both states are measured so
	# the wider one ("OFF") sets the width, keeping the strip stable as the badge flips ON/OFF.
	var font: Font = indicator.get_theme_font("font")
	if font == null:
		return
	var badge_w: float = maxf(
		font.get_string_size("ON", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x,
		font.get_string_size("OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var strip: int = maxi(TOGGLE_INDICATOR_MARGIN, int(ceil(badge_w)) + TOGGLE_INDICATOR_PADDING)

	# Push the button's own text clear of the strip. content_margin_right feeds the width side of
	# normalize's fit only; since height binds here, this never disturbs the chosen font size.
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = button.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null and sb.content_margin_right != float(strip):
			sb.content_margin_right = strip

	# Pin the badge inside the strip on the button's right edge (6px from the strip's left, 12px in
	# from the button's right edge), centred in the room that leaves.
	indicator.offset_left = -(strip - 6)
	indicator.offset_right = -12
