## ModsController — the Mods submenu, reached from the Icons & Minions splash via the MODS
## button. It clones the main menu's format (a "MODS" title above a column of buttons spanning
## the title's width) and carries the same ProfileBar top bar. The mod buttons live in a
## mouse-wheel-scrollable list and each keeps a FIXED height (a ratio of the screen height, near
## the main menu's button size) regardless of how many are listed — the list scrolls instead of
## shrinking the buttons — so the screen scales to dozens of mods. BACK is pinned below the scroll
## so it never scrolls away. The Dev Tools button is a single toggle (not a launcher): it flips all three
## developer tools — the Dev Console, Deck Editor, and Card Editor — on or off together via
## DevTools, and shows a coloured ON/OFF indicator (on only when all three are enabled) pinned
## inside its right edge.
##   - Dev Console gates the ">_" dev-console button on every ProfileBar AND the dev-command
##     input at the bottom of the in-match combat log (where "sandbox" enables sandbox mode).
##   - Deck Editor / Card Editor gate the DECK EDITOR / CARD EDITOR buttons on the shared
##     EditorNavBar (the bottom bar on the Shop / Deck Builder / Deck Editor / Card Editor
##     screens), so those tools are reachable from the deck builder only once Dev Tools is on.
## Sandbox mode is no longer a launcher here — it is toggled from inside any non-multiplayer-client
## match via the combat-log dev console (the "sandbox" command), so the Mods menu carries no
## Sandbox button.
## Hosted as a child of TCGMainController, which shows/hides its menu and listens for
## back_requested; it never frees itself or touches the parent layer directly.
class_name ModsController
extends PanelContainer

signal back_requested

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

## Fixed button height as a fraction of the screen height, chosen to land near the main menu's
## per-button size (~124px at 1080p) so the Mods buttons read at the same scale. Re-applied on every
## resize so it stays proportional across resolutions, and clamped to BUTTON_MIN_HEIGHT so the
## buttons never collapse on a very short window.
const BUTTON_HEIGHT_RATIO: float = 0.115
const BUTTON_MIN_HEIGHT: int = 48

## The ON/OFF indicator pinned inside the DEV TOOLS toggle, kept in sync with the combined
## DevTools state (on only when all three developer tools are enabled).
var _dev_tools_indicator: Label = null

## The mouse-wheel-scrollable list the mod buttons are added to (the DEV TOOLS toggle today; dozens
## of mod entries eventually). BACK lives outside it, pinned below the scroll.
var _mod_list: VBoxContainer = null

## Every button sharing the fixed responsive height — the mod-list buttons plus the pinned BACK.
var _sized_buttons: Array[Button] = []

## Every [button, indicator] pair carrying a right-edge badge (the DEV TOOLS ON/OFF toggle plus each
## mod row's ON/OFF tag). Re-synced as a SET whenever any sized button resizes — see
## _sync_all_indicators for why a per-button connection isn't enough.
var _indicator_pairs: Array[Array] = []

## Every [mod_id (String), indicator (Label)] pair for the content-pack rows, so _refresh_states
## can re-read each mod's live enabled state from ModLoader.
var _mod_indicators: Array[Array] = []

## Esc-to-back confirmation, driven from _unhandled_input.
var _back_prompt: BackPrompt = null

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

	# The mod buttons live in a mouse-wheel-scrollable list that takes the column's remaining height
	# between the title and the pinned BACK button. Horizontal scrolling is disabled so the inner list
	# is stretched to the column width; the vertical bar appears only once the buttons overflow.
	# ScrollContainer consumes the mouse wheel natively.
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)

	_mod_list = VBoxContainer.new()
	_mod_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mod_list.add_theme_constant_override("separation", 24)
	scroll.add_child(_mod_list)

	# Dev Tools: one toggle that enables all three developer tools at once — the ">_" dev-console
	# button on every ProfileBar, plus the DECK EDITOR / CARD EDITOR buttons on the shared
	# EditorNavBar (the deck builder bottom bar). Flipping it here turns the whole set on/off.
	var dev: Array = _make_toggle_button("DEV TOOLS")
	var dev_btn: Button = dev[0]
	_dev_tools_indicator = dev[1]
	dev_btn.pressed.connect(func() -> void: DevTools.toggle_dev_tools_enabled())
	_mod_list.add_child(dev_btn)

	# Content packs targeting Icons & Minions, listed under DEV TOOLS as live ON/OFF toggles
	# (the bundled example pack + any user-installed mods for this game). Same toggle behaviour
	# as DEV TOOLS: press → ModLoader.set_mod_enabled → signal → badge re-reads the state.
	var mod_buttons: Array[Button] = _build_mod_rows()

	var back_btn: Button = _make_button("BACK")
	# BACK reads as the leave action: grey fill, red border + text. Pinned BELOW the scroll so it
	# never scrolls away, but shares the same fixed height as the mod buttons.
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# Every button shares one FIXED responsive height (see _apply_button_heights) and one shared
	# responsive font size. Heights are applied first; the font is then fitted to that fixed box with
	# the exact same width+height fit the main menu uses (MenuStyle.normalize_button_fonts, same
	# 120 / 16 / 0.85 parameters), so the Mods buttons read identically to the main menu. Because the
	# height is FIXED (a screen-ratio value, not the column's equal share) it no longer depends on the
	# chosen font, so the fit can't feed back into the layout and the screen is stable no matter how
	# many buttons the list holds — the list just scrolls. That is what the two earlier attempts got
	# wrong: they grew the font past a line-height fit, which froze the screen. Toggle buttons render
	# their own text too (their ON/OFF badge is a separate right-edge overlay that never feeds the fit),
	# so they size in lockstep with the plain buttons.
	_sized_buttons = [dev_btn]
	_sized_buttons.append_array(mod_buttons)
	_sized_buttons.append(back_btn)
	resized.connect(_apply_button_heights)
	_apply_button_heights.call_deferred()

	MenuStyle.normalize_button_fonts(
		_sized_buttons, 120, 16, 0.85)
	# Match every ON/OFF badge to its button's own label size, widening the reserved right-edge strip
	# to fit. normalize_button_fonts re-fits the SHARED size from *any* button's resize and writes it
	# to ALL of them, so a badge connected only to its own button's resize goes stale the moment the
	# re-fit is triggered by a different button (BACK or a mod row) — which is the common case, since a
	# toggle's rect is pinned by _apply_button_heights and a font-size override alone never resizes it.
	# Syncing the whole set from every sized button's resize closes that gap. Connected AFTER normalize
	# so its handler runs first and the badges read the fresh size.
	_indicator_pairs.append([dev_btn, _dev_tools_indicator])
	for b: Button in _sized_buttons:
		b.resized.connect(_sync_all_indicators)
	_sync_all_indicators.call_deferred()

	# Reflect the current combined state, and keep the indicators in sync if any underlying toggle
	# changes elsewhere (each of the three dev tools still emits its own signal; mods emit
	# ModLoader.mod_enabled_changed).
	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.deck_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.card_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	ModLoader.mod_enabled_changed.connect(func(_id: StringName, _on: bool) -> void: _refresh_states())
	_refresh_states()

	# Seed keyboard/controller focus on the first toggle so arrows / the D-pad navigate the list
	# (and Enter / pad-A flips a toggle) with no mouse.
	dev_btn.grab_focus.call_deferred()

	# Identical top bar (profile left, Shop button right) overlaid on top of the menu.
	add_child(ProfileBar.new())

	_back_prompt = BackPrompt.attach(self, "Leave Mods?",
		"Press Esc again to return to the main menu.",
		func() -> void: back_requested.emit())


## Esc / pad-B leaves the Mods menu, behind a double-tap confirmation. Driven from this root node so
## any overlay opened above (the ProfileBar's profile / shop) gets the press first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Consumed before request(): confirming frees this screen, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	_back_prompt.request()

## Builds one live ON/OFF toggle row per Icons & Minions content pack, added to the mod list under
## the DEV TOOLS toggle. Pressing a row flips the whole pack on/off through ModLoader (content is
## unregistered/re-registered immediately — no restart). Returns the row buttons so they share the
## responsive sizing + font normalization.
func _build_mod_rows() -> Array[Button]:
	var out: Array[Button] = []
	for mod: Dictionary in ModLoader.get_mods_for_game(&"icons_and_minions"):
		var mod_id: String = str(mod.get("mod_id", ""))
		var row: Array = _make_toggle_button(str(mod.get("name", mod.get("mod_id", "Mod"))))
		var btn: Button = row[0]
		var indicator: Label = row[1]
		btn.pressed.connect(func() -> void:
			ModLoader.set_mod_enabled(mod_id, not ModLoader.is_mod_enabled(mod_id)))
		_mod_list.add_child(btn)
		# Sizing is driven as a set once every row exists — see _sync_all_indicators.
		_indicator_pairs.append([btn, indicator])
		_mod_indicators.append([mod_id, indicator])
		out.append(btn)
	return out


## Updates every toggle's ON/OFF indicator: the DEV TOOLS combined state (on only when all three
## developer tools are enabled) plus each content pack's live ModLoader state.
func _refresh_states() -> void:
	_apply_indicator(_dev_tools_indicator, DevTools.is_dev_tools_enabled())
	for pair: Array in _mod_indicators:
		_apply_indicator(pair[1] as Label, ModLoader.is_mod_enabled(str(pair[0])))

## Sizes every menu button to one FIXED height — a ratio of the screen height, landing near the main
## menu's per-button size — so the buttons stay the same size whether the list holds one mod or dozens
## (the list scrolls instead of shrinking them). Re-applied on every resize so the height stays
## proportional across resolutions. Only custom_minimum_size.y is set (the buttons use SIZE_FILL, not
## EXPAND), which fixes the height without letting the chosen font feed back into the layout. Guarded
## against the pre-layout frame where the control has no size yet.
func _apply_button_heights() -> void:
	if size.y <= 0.0:
		return
	var h: int = maxi(BUTTON_MIN_HEIGHT, int(round(size.y * BUTTON_HEIGHT_RATIO)))
	for b: Button in _sized_buttons:
		if is_instance_valid(b) and b.custom_minimum_size.y != float(h):
			b.custom_minimum_size.y = h

## Sets one indicator to "ON" (green) or "OFF" (red).
func _apply_indicator(indicator: Label, on: bool) -> void:
	if indicator == null:
		return
	indicator.text = "ON" if on else "OFF"
	indicator.add_theme_color_override("font_color", TOGGLE_ON_COLOR if on else TOGGLE_OFF_COLOR)

## Builds a plain menu button that fills the column width (set by the title) and carries a FIXED
## height (applied by _apply_button_heights), rendering its OWN text exactly like the main menu's
## buttons. SIZE_FILL (not EXPAND) keeps the height pinned to that fixed value rather than stretching
## to an equal share. clip_text keeps the text from inflating the layout width; the shared responsive
## size is applied later by MenuStyle.normalize_button_fonts (the same width+height fit the main menu uses).
func _make_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_FILL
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
	btn.size_flags_vertical = Control.SIZE_FILL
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
## Re-syncs every badge to its button's current font size. Driven from every sized button's `resized`
## because normalize_button_fonts fits ONE shared size across the whole set and rewrites all of them
## whenever any single button resizes — so which button triggered the re-fit says nothing about which
## badges went stale. Cheap enough to run for the set (a handful of rows, and each sync early-outs
## when the size already matches).
func _sync_all_indicators() -> void:
	for pair: Array in _indicator_pairs:
		_sync_indicator_font(pair[0] as Button, pair[1] as Label)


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
