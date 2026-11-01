## MenuStyle — shared button and label styling for all full-screen menus.
## All methods are static so this can be used without instantiation.
class_name MenuStyle

## Selected tabs use one semantic treatment throughout full-screen menus.
const ACTIVE_TAB_GOLD: Color = Color("#FFD24A")
const EXIT_FILL: Color = Color("#A02C20")
const EXIT_HOVER_FILL: Color = Color("#C0392B")
const EXIT_PRESSED_FILL: Color = Color("#7E1E16")


## Applies the standard dark-panel button style used across CyberGIRL, TCG Main, and Guild Select.
static func style_menu_button(button: Button, font_size: int = 22, min_width: int = 350, min_height: int = 50) -> void:
	# On touch devices the font is density-lifted and the height floored to a finger-sized
	# target; desktop keeps the authored sizes (both UITouch helpers are identity there).
	button.add_theme_font_size_override("font_size", UITouch.font_px(font_size))
	button.custom_minimum_size = Vector2(min_width, UITouch.button_height(min_height))
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.15, 0.15, 0.2, 0.9)
	normal.border_color = Color(0.4, 0.4, 0.5, 0.8)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	normal.content_margin_left = 20
	normal.content_margin_right = 20
	button.add_theme_stylebox_override("normal", normal)

	# Hover lightens both the fill and the border: the border becomes a lighter shade of
	# its own normal color (rather than a fixed grey), matching the background highlight so
	# the two read as the same "lit" state.
	var hover := normal.duplicate()
	hover.bg_color = Color(0.2, 0.2, 0.28, 0.95)
	hover.border_color = normal.border_color.lightened(0.25)
	button.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.1, 0.1, 0.15, 1.0)
	button.add_theme_stylebox_override("pressed", pressed)

	button.add_theme_stylebox_override("focus", hover)

	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.8))
	button.add_theme_color_override("font_pressed_color", Color(0.7, 0.7, 0.8))


## Keeps sibling tabs visually consistent: inactive text is readable secondary text and the
## selected tab is gold in every pointer/focus state. Call again whenever selection changes.
static func style_tab_state(button: Button, active: bool) -> void:
	var color: Color = ACTIVE_TAB_GOLD if active else UITextStandard.COLOR_SECONDARY
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_hover_color", color.lightened(0.15))
	button.add_theme_color_override("font_pressed_color", color)
	button.add_theme_color_override("font_focus_color", color)


## Applies the standard menu-button style, then tints the button's background with the
## given color (used by the Campaign menu, where each rarity tier has its own cell color).
## Hover/pressed states are derived from the base color so the button still reacts to input.
static func style_menu_button_colored(button: Button, color: Color, font_size: int = 22, min_width: int = 350, min_height: int = 50) -> void:
	style_menu_button(button, font_size, min_width, min_height)

	var normal := (button.get_theme_stylebox("normal") as StyleBoxFlat).duplicate() as StyleBoxFlat
	normal.bg_color = color
	button.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = color.lightened(0.15)
	# Lighten the border to a brighter shade of its own color, mirroring the fill highlight.
	hover.border_color = normal.border_color.lightened(0.25)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = color.darkened(0.2)
	button.add_theme_stylebox_override("pressed", pressed)


## Styles a primary "exit" button: red background, white border, white text. Builds on the
## shared menu-button shape (call style_menu_button first), then recolours every state.
static func style_exit_button(button: Button) -> void:
	button.set_meta(SEMANTIC_COLOR_META, true)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (button.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		# Brighten the red a touch on hover so the button still reacts to the cursor.
		style.bg_color = EXIT_HOVER_FILL if state in ["hover", "focus"] else (
			EXIT_PRESSED_FILL if state == "pressed" else EXIT_FILL)
		style.border_color = Color.WHITE
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)


## Styles a primary "start" button: keeps the dark menu-button fill but recolours the border
## and text green. Builds on the shared menu-button shape (call style_menu_button first), then
## recolours every state — hover brightens the green so the button still reacts to the cursor.
static func style_start_button(button: Button) -> void:
	var green: Color = Color("#2ECC71")
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (button.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.border_color = green.lightened(0.25) if state == "hover" else green
		style.set_border_width_all(2)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", green)
	button.add_theme_color_override("font_hover_color", green.lightened(0.3))
	button.add_theme_color_override("font_pressed_color", green.darkened(0.1))


## The Dev Console's green — the game's one "this is a developer tool" signal.
const DEV_TOOL_GREEN: Color = Color("#5CE65C")
const DEV_TOOL_GREEN_BRIGHT: Color = Color("#9CFF9C")

## Styles a developer-tool button: BLACK fill, green border, green text — the ProfileBar ">_" Dev
## Console treatment, lifted here so every dev entry point wears the same badge instead of each
## screen inventing its own. The Deck Editor and Card Editor nav buttons use it too: they open the
## same class of tool, so they should not read as ordinary (or merely orange) navigation.
##
## Builds on the shared menu-button shape — call style_menu_button first.
static func style_dev_tool_button(button: Button) -> void:
	button.set_meta(SEMANTIC_COLOR_META, true)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (button.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.bg_color = Color.BLACK
		style.border_color = DEV_TOOL_GREEN_BRIGHT if state == "hover" else DEV_TOOL_GREEN
		style.set_border_width_all(3)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", DEV_TOOL_GREEN)
	button.add_theme_color_override("font_hover_color", DEV_TOOL_GREEN_BRIGHT)
	button.add_theme_color_override("font_pressed_color", DEV_TOOL_GREEN.darkened(0.15))


## MODS orange — the game's one "this is modded content" signal, the sibling of DEV_TOOL_GREEN.
## Every route into mod content wears it: the MODS button on all five title screens, the card
## browser's Mods / per-pack Source filters, and the Card Editor's Save Mod (which writes one).
## Pumpkin, deliberately deeper than a signal amber. The earlier #FF9A3C read as orange in the places
## it is thin — border and text on a black mod button — but the Shop's SAVE TO MOD paints base_color
## as a SOLID fill (see _paint_shop_button), and a large flat area of that value reads almost yellow.
## The badge has to survive both uses, so the canonical value is the one that still says "orange" at
## full-panel size; it stays legible as text because it is highly saturated with a near-peak red.
const MOD_ORANGE: Color = Color("#E2701A")
## Hover partner. Lightened pumpkin rather than the old pale peach, so hover reads as the same colour
## brightening instead of a hue change.
const MOD_ORANGE_BRIGHT: Color = Color("#FF9440")

## Marker meta set on a button whose colour carries MEANING (mod orange today) rather than taste.
## apply_button_theme refuses to repaint such a button, so a screen can hand its whole button list
## to the themer without stripping the semantic ones out first.
const SEMANTIC_COLOR_META: StringName = &"menu_style_semantic_color"


## Styles a MOD button: BLACK fill, orange border, orange text — the exact shape of
## style_dev_tool_button in the mod palette, so "developer tool" (green) and "mod content" (orange)
## read as two members of one family rather than two inventions.
##
## Builds on the shared menu-button shape — call style_menu_button first.
static func style_mod_button(button: Button) -> void:
	# The badge is THEME-PROOF: every title screen re-styles its menu buttons from the active UITheme
	# on theme_changed, which would repaint the orange away seconds after it was applied. Semantic
	# colour is not decoration, so the button is marked and apply_button_theme skips it — the same
	# outcome the screens get for EXIT by hand-excluding it from their theme list, without each of
	# the five having to remember.
	button.set_meta(SEMANTIC_COLOR_META, true)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (button.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.bg_color = Color.BLACK
		style.border_color = MOD_ORANGE_BRIGHT if state == "hover" else MOD_ORANGE
		style.set_border_width_all(3)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", MOD_ORANGE)
	button.add_theme_color_override("font_hover_color", MOD_ORANGE_BRIGHT)
	button.add_theme_color_override("font_pressed_color", MOD_ORANGE.darkened(0.15))


## Navigation colors carry the same meaning in every mini-game and survive theme changes.
const QUICK_PLAY_SILVER: Color = Color("#C0C0C0")
const DECK_PURPLE: Color = Color("#631EA3")

static func style_campaign_button(button: Button) -> void:
	style_navigation_button(button, COIN_GOLD)

static func style_multiplayer_button(button: Button) -> void:
	style_navigation_button(button, DECK_PURPLE)

static func style_quick_play_button(button: Button) -> void:
	style_navigation_button(button, QUICK_PLAY_SILVER)

static func style_navigation_button(button: Button, accent: Color) -> void:
	button.set_meta(SEMANTIC_COLOR_META, true)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		style.bg_color = Color.BLACK
		style.border_color = accent.lightened(0.25) if state in ["hover", "focus"] else accent
		style.set_border_width_all(3)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", accent)
	button.add_theme_color_override("font_hover_color", accent)
	button.add_theme_color_override("font_focus_color", accent)
	button.add_theme_color_override("font_pressed_color", accent)


## Styles a "back" button. Back/close/leave IS the "exit this menu" action, so it uses the
## exact same red-background white-text treatment as style_exit_button — one shared pattern
## for every button that leaves the current screen. Builds on the shared menu-button shape
## (call style_menu_button first).
static func style_back_button(button: Button) -> void:
	style_exit_button(button)


## Styles a "Save to Core" commit button: a solid green fill (matching the Card Editor's Save to
## Core), white text in every state. Used by the dev-tool editors so the "commit to disk" action
## reads consistently green across the Card / Map / Faction editors.
##
## Builds that disallow committing to res:// (BuildProfile.allow_save_to_core — the portable Icons
## TCG standalone) get the button HIDDEN and disabled instead of styled. Routing the removal through
## the shared styler means every editor that uses it loses the action without its own guard; editors
## that build the button by hand (the Card Editor, the Theme Editor) check the predicate themselves.
static func style_save_to_core_button(button: Button) -> void:
	if not BuildProfile.allow_save_to_core():
		button.visible = false
		button.disabled = true
		return
	var make_style: Callable = func(bg: Color) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = bg
		s.border_color = bg.lightened(0.25)
		s.set_border_width_all(1)
		s.set_corner_radius_all(6)
		s.content_margin_left = 12
		s.content_margin_right = 12
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		return s
	button.add_theme_stylebox_override("normal", make_style.call(Color("#2E8B2E")))
	button.add_theme_stylebox_override("hover", make_style.call(Color("#36A336")))
	button.add_theme_stylebox_override("pressed", make_style.call(Color("#236B23")))
	button.add_theme_stylebox_override("focus", make_style.call(Color("#36A336")))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)


## Normalizes a set of menu buttons to share one responsive font size: the largest size in
## [min_size, max_size] whose text fits inside *every* button (both width and height, after
## the buttons' content margins). Re-fits whenever any button is resized so the text stays
## proportional across resolutions and uniform across the whole menu. Buttons should use
## clip_text = true so their own text never inflates their layout width.
## `scale` shrinks the fitted size by a final factor (e.g. 0.85 for 15% smaller) after the
## common fit is found, so the text stays proportional but reads smaller than full-fit.
static func normalize_button_fonts(buttons: Array, max_size: int, min_size: int = 12, scale: float = 1.0, visible_only := false) -> void:
	for b: Variant in buttons:
		var btn: Button = b as Button
		if btn != null:
			var callback := _normalize_buttons_now.bind(buttons, max_size, min_size, scale, visible_only)
			if not btn.resized.is_connected(callback):
				btn.resized.connect(callback)
	_normalize_buttons_now.bind(buttons, max_size, min_size, scale, visible_only).call_deferred()


## Picks the common font size that fits every button and applies it to all of them. The
## binding constraint is whichever button has the least room for its text; that button's
## best fit becomes the shared size so no button clips. Only writes the override when the
## size actually changes, so the relayout it triggers settles instead of looping.
static func _normalize_buttons_now(buttons: Array, max_size: int, min_size: int, scale: float = 1.0, visible_only := false) -> void:
	var common: int = max_size
	for b: Variant in buttons:
		if not is_instance_valid(b):
			continue
		var btn: Button = b as Button
		if btn == null or btn.has_meta("design_main_action") or btn.text.is_empty() or (visible_only and not btn.is_visible_in_tree()):
			continue
		var font: Font = btn.get_theme_font("font")
		if font == null:
			continue
		var avail_w: float = btn.size.x
		var avail_h: float = btn.size.y
		var sb: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null:
			avail_w -= sb.content_margin_left + sb.content_margin_right
			avail_h -= sb.content_margin_top + sb.content_margin_bottom
		if avail_w <= 0.0 or avail_h <= 0.0:
			continue
		var fit: int = min_size
		for size: int in range(max_size, min_size - 1, -1):
			var dims: Vector2 = font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
			if dims.x <= avail_w and dims.y <= avail_h:
				fit = size
				break
		common = mini(common, fit)

	# Apply the optional final shrink, clamped so it never drops below the floor.
	var final_size: int = maxi(min_size, int(round(common * scale)))
	for b: Variant in buttons:
		if not is_instance_valid(b):
			continue
		var btn: Button = b as Button
		if btn != null and not btn.has_meta("design_main_action") and btn.get_theme_font_size("font_size") != final_size:
			btn.add_theme_font_size_override("font_size", final_size)


## Normalizes a set of labels to share one responsive font size: the largest size in
## [min_size, max_size] whose text fits inside *every* label's current width. Mirrors
## normalize_button_fonts for plain labels (e.g. the Campaign posters' titles), re-fitting on
## resize so the size stays proportional across resolutions and identical across the set. The
## labels should use clip_text = true so their own text never inflates their layout width.
static func normalize_label_fonts(labels: Array, max_size: int, min_size: int = 10) -> void:
	for l: Variant in labels:
		var lbl: Label = l as Label
		if lbl != null:
			lbl.resized.connect(_normalize_labels_now.bind(labels, max_size, min_size))
	_normalize_labels_now.bind(labels, max_size, min_size).call_deferred()


## Picks the common font size that fits every label and applies it to all of them. The binding
## constraint is whichever label has the least width for its text. Only writes the override when
## the size actually changes, so the relayout it triggers settles instead of looping.
static func _normalize_labels_now(labels: Array, max_size: int, min_size: int) -> void:
	var common: int = max_size
	for l: Variant in labels:
		if not is_instance_valid(l):
			continue
		var lbl: Label = l as Label
		if lbl == null or lbl.text.is_empty():
			continue
		var font: Font = lbl.get_theme_font("font")
		if font == null:
			continue
		var avail_w: float = lbl.size.x
		if avail_w <= 0.0:
			continue
		var fit: int = min_size
		for size: int in range(max_size, min_size - 1, -1):
			if font.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= avail_w:
				fit = size
				break
		common = mini(common, fit)
	for l: Variant in labels:
		if not is_instance_valid(l):
			continue
		var lbl: Label = l as Label
		if lbl != null and lbl.get_theme_font_size("font_size") != common:
			lbl.add_theme_font_size_override("font_size", common)


## Normalizes a mixed set of menu buttons and inner labels to ONE shared responsive font size: the
## largest size in [min_size, max_size] whose text fits inside *every* button (width AND height,
## after the buttons' content margins) AND *every* label (the label's own width and height). The
## single common size is applied to all of them, so a toggle button that renders its text through a
## child label (kept separate from its ON/OFF indicator) ends up at exactly the same size as the
## plain-text buttons beside it. Re-fits whenever any button or label is resized. Buttons and labels
## should use clip_text = true so their own text never inflates their layout.
static func normalize_button_and_label_fonts(buttons: Array, labels: Array, max_size: int, min_size: int = 12) -> void:
	for b: Variant in buttons:
		var btn: Button = b as Button
		if btn != null:
			btn.resized.connect(_normalize_mixed_now.bind(buttons, labels, max_size, min_size))
	for l: Variant in labels:
		var lbl: Label = l as Label
		if lbl != null:
			lbl.resized.connect(_normalize_mixed_now.bind(buttons, labels, max_size, min_size))
	_normalize_mixed_now.bind(buttons, labels, max_size, min_size).call_deferred()


## Picks the common font size that fits every button (by its box, less content margins) and every
## label (by its own box), then applies it to all of them. The binding constraint is whichever
## element has the least room for its text. Only writes the override when the size changes, so the
## relayout it triggers settles instead of looping.
static func _normalize_mixed_now(buttons: Array, labels: Array, max_size: int, min_size: int) -> void:
	var common: int = max_size
	for b: Variant in buttons:
		if not is_instance_valid(b):
			continue
		var btn: Button = b as Button
		if btn == null or btn.text.is_empty():
			continue
		var font: Font = btn.get_theme_font("font")
		if font == null:
			continue
		var avail_w: float = btn.size.x
		var avail_h: float = btn.size.y
		var sb: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null:
			avail_w -= sb.content_margin_left + sb.content_margin_right
			avail_h -= sb.content_margin_top + sb.content_margin_bottom
		common = mini(common, _fit_text_box(font, btn.text, avail_w, avail_h, max_size, min_size))
	for l: Variant in labels:
		if not is_instance_valid(l):
			continue
		var lbl: Label = l as Label
		if lbl == null or lbl.text.is_empty():
			continue
		var font: Font = lbl.get_theme_font("font")
		if font == null:
			continue
		common = mini(common, _fit_text_box(font, lbl.text, lbl.size.x, lbl.size.y, max_size, min_size))
	for b: Variant in buttons:
		if not is_instance_valid(b):
			continue
		var btn: Button = b as Button
		if btn != null and btn.get_theme_font_size("font_size") != common:
			btn.add_theme_font_size_override("font_size", common)
	for l: Variant in labels:
		if not is_instance_valid(l):
			continue
		var lbl: Label = l as Label
		if lbl != null and lbl.get_theme_font_size("font_size") != common:
			lbl.add_theme_font_size_override("font_size", common)


## Largest font size in [min_size, max_size] whose rendered `text` fits within both `avail_w` and
## `avail_h`. Returns max_size when the box has no size yet (not laid out), so it never over-constrains
## the shared fit before a real measurement is available.
static func _fit_text_box(font: Font, text: String, avail_w: float, avail_h: float, max_size: int, min_size: int) -> int:
	if avail_w <= 0.0 or avail_h <= 0.0:
		return max_size
	for size: int in range(max_size, min_size - 1, -1):
		var dims: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
		if dims.x <= avail_w and dims.y <= avail_h:
			return size
	return min_size


## Normalizes a mixed set of menu buttons and inner labels to ONE shared font sized to fill their
## HEIGHT: the largest size in [min_size, max_size] whose rendered text height fits inside *every*
## button (after content margins) and *every* label, so the text grows to fill the buttons vertically
## and stays uniform across them. Unlike normalize_button_and_label_fonts, width is NOT a constraint —
## the elements should use clip_text = true so an over-long line clips rather than shrinking the whole
## set. Re-fits whenever any button or label is resized so the fill stays proportional across
## resolutions. Used by the Mods menu, whose tall buttons should read as large vertically-filled text.
## `fill_ratio` lets the text grow past a pure line-height fit so uppercase glyphs visually fill the
## button rather than floating in the middle: the measured line height is allowed to reach
## fill_ratio × the available height (1.0 = strict line-height fit). The extra room a font reserves
## for descenders (which uppercase menu labels barely use) is what gets reclaimed, and clip_text
## guards against any overshoot, so the caps read large top-to-bottom without distorting the layout.
## WARNING: keep fill_ratio <= 1.0 whenever any element in `buttons` renders its OWN text. A ratio
## above 1.0 picks a font whose line height exceeds that button's content box, so the button's layout
## minimum height exceeds the share its container gives it; it overflows and steals space from its
## siblings, their measured height shrinks, the next fit drops, and the size oscillates forever — a
## hard UI freeze. Ratios > 1.0 are only safe when every measured element is a label that does not
## contribute a font-driven minimum size (e.g. a child label in an anchored, non-container parent).
static func normalize_button_and_label_fonts_to_height(buttons: Array, labels: Array, max_size: int, min_size: int = 12, fill_ratio: float = 1.0) -> void:
	for b: Variant in buttons:
		var btn: Button = b as Button
		if btn != null:
			btn.resized.connect(_normalize_height_now.bind(buttons, labels, max_size, min_size, fill_ratio))
	for l: Variant in labels:
		var lbl: Label = l as Label
		if lbl != null:
			lbl.resized.connect(_normalize_height_now.bind(buttons, labels, max_size, min_size, fill_ratio))
	_normalize_height_now.bind(buttons, labels, max_size, min_size, fill_ratio).call_deferred()


## Picks the common font size that fills every button's content height and every label's height, then
## applies it to all of them. The binding constraint is whichever element has the least vertical room
## for its text. `fill_ratio` scales the available height the fit is measured against, so the glyphs
## can grow to fill the buttons (see normalize_button_and_label_fonts_to_height). Only writes the
## override when the size changes, so the relayout it triggers settles.
static func _normalize_height_now(buttons: Array, labels: Array, max_size: int, min_size: int, fill_ratio: float = 1.0) -> void:
	var common: int = max_size
	for b: Variant in buttons:
		if not is_instance_valid(b):
			continue
		var btn: Button = b as Button
		if btn == null or btn.text.is_empty():
			continue
		var font: Font = btn.get_theme_font("font")
		if font == null:
			continue
		var avail_h: float = btn.size.y
		var sb: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null:
			avail_h -= sb.content_margin_top + sb.content_margin_bottom
		common = mini(common, _fit_text_height(font, btn.text, avail_h * fill_ratio, max_size, min_size))
	for l: Variant in labels:
		if not is_instance_valid(l):
			continue
		var lbl: Label = l as Label
		if lbl == null or lbl.text.is_empty():
			continue
		var font: Font = lbl.get_theme_font("font")
		if font == null:
			continue
		common = mini(common, _fit_text_height(font, lbl.text, lbl.size.y * fill_ratio, max_size, min_size))
	for b: Variant in buttons:
		if not is_instance_valid(b):
			continue
		var btn: Button = b as Button
		if btn != null and btn.get_theme_font_size("font_size") != common:
			btn.add_theme_font_size_override("font_size", common)
	for l: Variant in labels:
		if not is_instance_valid(l):
			continue
		var lbl: Label = l as Label
		if lbl != null and lbl.get_theme_font_size("font_size") != common:
			lbl.add_theme_font_size_override("font_size", common)


## Largest font size in [min_size, max_size] whose rendered `text` height fits within `avail_h`, with
## width unconstrained. Returns max_size when the box has no height yet (not laid out), so it never
## over-constrains the shared fit before a real measurement is available.
static func _fit_text_height(font: Font, text: String, avail_h: float, max_size: int, min_size: int) -> int:
	if avail_h <= 0.0:
		return max_size
	for size: int in range(max_size, min_size - 1, -1):
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).y <= avail_h:
			return size
	return min_size


## Normalizes a set of RichTextLabels to share one responsive font size, the BBCode counterpart
## of normalize_label_fonts (e.g. the Campaign posters' spins lines, which differ in length from
## tier to tier). `entries` is an Array of { "rich": RichTextLabel, "plain": String }: the
## tag-free plain text is what gets measured, since BBCode tags take no width. Re-fits on resize
## so the size stays identical across the set and proportional across resolutions.
static func normalize_richtext_fonts(entries: Array, max_size: int, min_size: int = 10) -> void:
	for e: Variant in entries:
		var rich: RichTextLabel = (e as Dictionary).get("rich") as RichTextLabel
		if rich != null:
			rich.resized.connect(_normalize_richtexts_now.bind(entries, max_size, min_size))
	_normalize_richtexts_now.bind(entries, max_size, min_size).call_deferred()


## Picks the common font size that fits every rich label and applies it to all of them via the
## "normal_font_size" override. The binding constraint is whichever label has the least width for
## its text. Only writes when the size changes, so the relayout it triggers settles.
static func _normalize_richtexts_now(entries: Array, max_size: int, min_size: int) -> void:
	var common: int = max_size
	for e: Variant in entries:
		var d: Dictionary = e as Dictionary
		var rich_raw: Variant = d.get("rich")
		if not is_instance_valid(rich_raw):
			continue
		var rich: RichTextLabel = rich_raw as RichTextLabel
		var plain: String = str(d.get("plain", ""))
		if rich == null or plain.is_empty():
			continue
		var font: Font = rich.get_theme_font("normal_font")
		if font == null:
			font = ThemeDB.fallback_font
		var avail_w: float = rich.size.x
		if avail_w <= 0.0:
			continue
		var fit: int = min_size
		for size: int in range(max_size, min_size - 1, -1):
			if font.get_string_size(plain, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= avail_w:
				fit = size
				break
		common = mini(common, fit)
	for e: Variant in entries:
		var rich2_raw: Variant = (e as Dictionary).get("rich")
		if not is_instance_valid(rich2_raw):
			continue
		var rich2: RichTextLabel = rich2_raw as RichTextLabel
		if rich2 != null and rich2.get_theme_font_size("normal_font_size") != common:
			rich2.add_theme_font_size_override("normal_font_size", common)


## Gold used for the doubloon coin face.
const COIN_GOLD: Color = Color("#FFD24A")

## Builds a doubloon coin: a gold circle with a coloured border, sized to `diameter`. Used by
## the ProfileBar's Shop button and the Campaign posters' reward lines. Border defaults to
## black; callers can pass another colour (e.g. white on the Shop button). `border_scale`
## multiplies the computed ring thickness (e.g. 2.0 for a border twice as thick).
## Mouse-transparent and shrink-centered so it drops cleanly into a row beside text.
static func make_coin(diameter: int, border_color: Color = Color.BLACK, border_scale: float = 1.0) -> Panel:
	var coin: Panel = Panel.new()
	coin.custom_minimum_size = Vector2(diameter, diameter)
	coin.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = COIN_GOLD
	style.border_color = border_color
	style.set_border_width_all(maxi(2, int(round(diameter / 13.0 * border_scale))))
	style.set_corner_radius_all(int(round(diameter / 2.0)))
	coin.add_theme_stylebox_override("panel", style)
	return coin


## Builds a profile-banner stylebox copying the Campaign bounty poster: a tinted `fill` framed
## by a thick border in `border` (see CampaignMainController._poster_style — same darkened fill
## and tier-coloured border, with a thicker rule so the banner reads as a bold button frame).
## Callers pass the exact fill/border so the same builder serves the lit, selected, and dimmed
## (locked) states.
static func banner_stylebox(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(5)
	style.set_corner_radius_all(8)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 16
	style.content_margin_right = 16
	return style


## Applies a black background to a PanelContainer root.
static func apply_black_background(panel: PanelContainer) -> void:
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color.BLACK
	panel.add_theme_stylebox_override("panel", bg_style)


## Gold border + translucent-black fill — the shared "framed popup" look used by the sandbox
## Ctrl+Click menus and the styled confirmation dialogs, so every overlaid popup reads the same.
const POPUP_BORDER_GOLD: Color = Color(0.8, 0.6, 0.0, 0.85)
const POPUP_FILL_BLACK: Color = Color(0.05, 0.05, 0.07, 0.9)


## Builds the shared popup-panel stylebox: a translucent near-black fill framed by a gold border,
## with rounded corners and comfortable content margins. Pass a border colour to override the gold
## default (e.g. the conjure viewer's undead-purple). Used by the sandbox debug menus and the
## StyledConfirmDialog so every framed popup matches.
static func popup_panel_stylebox(border_color: Color = POPUP_BORDER_GOLD) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = POPUP_FILL_BLACK
	style.border_color = border_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	style.content_margin_left = 16
	style.content_margin_right = 16
	return style


## Applies the shared popup-panel style to a Control that reads a "panel" stylebox (a PanelContainer
## or Panel). Pass a border colour to override the default gold.
static func apply_popup_panel(panel: Control, border_color: Color = POPUP_BORDER_GOLD) -> void:
	panel.add_theme_stylebox_override("panel", popup_panel_stylebox(border_color))


## Styles a heading label (large, centered, with outline).
##
## Delegates to the shared text standard (docs/systems/ui/text.md): `font_size` stays the
## authored size at the 1080p reference, but the label now also gets short-window compensation
## and the standard's size-proportional outline instead of the flat 3 px this used to stamp on
## everything from a 22 px sub-heading to a 72 px title. Every existing caller keeps its size
## argument and its white-on-outline look.
## `color` goes through UITextStandard rather than a theme override applied afterwards: attach()
## owns the label's colour and re-applies it on every resize, so an override set after this call is
## silently reverted the first time the window changes size. Defaults to white, which is what every
## existing caller was getting.
static func style_heading(label: Label, text: String, font_size: int = 36,
		color: Color = Color.WHITE) -> void:
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(label, UITextStandard.Role.DISPLAY, {
		"base_size": font_size,
		"color": color,
	})


## Styles a single heading "word-tile" as coloured text with a thick text outline, over a
## fully transparent container (no fill, no border). Used by the TCG main menu to give each
## word of "ICONS & MINIONS" its own colour scheme. `text_color` paints the glyphs,
## `outline_color` is the text border, `outline_width` sets that border's thickness (use a
## larger value for a "thick" border), and `font_size` keeps the heading size.
static func style_heading_word(label: Label, text: String, text_color: Color, outline_color: Color, outline_width: int, font_size: int = 108) -> void:
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", text_color)
	label.add_theme_constant_override("outline_size", outline_width)
	label.add_theme_color_override("font_outline_color", outline_color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	# Transparent container: no background fill and no border — only the outlined text shows.
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = Color(0, 0, 0, 0)
	style.set_border_width_all(0)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	label.add_theme_stylebox_override("normal", style)


## Restyles a heading "word-tile" (built by style_heading_word) from a themed UITextStyle: glyph
## colour, outline ("font-border") colour + thickness, font size, and the box behind the word
## (fill + border, transparent by default so only the outlined glyphs show). Called from a menu's
## _apply_theme() so the title row restyles live on UIThemeMgr.theme_changed. The word's TEXT and
## alignment are left to the original style_heading_word call — this only repaints.
static func apply_title_word_theme(label: Label, style: UITextStyle) -> void:
	if style == null:
		return
	label.add_theme_color_override("font_color", style.text_color)
	label.add_theme_color_override("font_outline_color", style.outline_color)
	label.add_theme_constant_override("outline_size", style.outline_width)
	if style.font_size > 0:
		label.add_theme_font_size_override("font_size", style.font_size)
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = style.fill_color
	box.border_color = style.border_color
	box.set_border_width_all(style.border_width)
	box.set_corner_radius_all(style.corner_radius)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	label.add_theme_stylebox_override("normal", box)


## Greys out a menu button to mark it as a disabled stub. Call after style_menu_button:
## desaturates the fill and border across every state and dims the text so it reads as
## inactive. Pair with `disabled = true` so the button also ignores input.
static func style_disabled_button(button: Button) -> void:
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var base: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
		var style: StyleBoxFlat = base.duplicate() as StyleBoxFlat
		style.bg_color = Color(0.14, 0.14, 0.16, 0.9)
		style.border_color = Color(0.32, 0.32, 0.36, 0.8)
		button.add_theme_stylebox_override(state, style)
	var dim: Color = Color(0.55, 0.55, 0.6)
	button.add_theme_color_override("font_color", dim)
	button.add_theme_color_override("font_disabled_color", dim)


## Makes a label responsively size its own font to fill the width it is given, re-fitting
## whenever it is resized so menu text stays proportional across resolutions instead of
## using fixed pixel sizes. max_size is the largest font allowed (used when there is room
## to spare); the text is shrunk no smaller than min_size to fit the available box.
static func autoscale_label(label: Label, max_size: int, min_size: int = 10) -> void:
	label.clip_text = true
	label.resized.connect(_fit_label.bind(label, max_size, min_size))
	# Fit once the label has been laid out and has a real size to measure against.
	_fit_label.bind(label, max_size, min_size).call_deferred()


## Picks the largest font size in [min_size, max_size] whose rendered text fits within the
## label's current width, and applies it. Width is the binding constraint in the horizontal
## menu layouts this serves; the parents hug the text vertically, so there is always room to
## grow downward. Only writes the override when the chosen size actually changes, so the
## relayout it triggers settles instead of looping.
static func _fit_label(label_obj: Variant, max_size: int, min_size: int) -> void:
	# `label_obj` is untyped because this runs deferred / on the `resized` signal: by the
	# time it fires, the label may have been freed (e.g. the menu was torn down in the same
	# frame). A typed Label parameter would fail at the deferred marshalling boundary when the
	# bound object is freed, so we accept it untyped and bail out if it is no longer valid.
	if not is_instance_valid(label_obj):
		return
	var label: Label = label_obj as Label
	if label == null:
		return
	var avail_width: float = label.size.x
	var font: Font = label.get_theme_font("font")
	if avail_width <= 0.0 or font == null or label.text.is_empty():
		return

	var best: int = min_size
	for size: int in range(max_size, min_size - 1, -1):
		# Measure as a single line: every label this serves is one unbreakable token
		# (a tier name) or a one-line reward, so the longest line is the real width.
		if font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= avail_width:
			best = size
			break

	if label.get_theme_font_size("font_size") != best:
		label.add_theme_font_size_override("font_size", best)


## Like autoscale_label, but for a RichTextLabel whose coloured BBCode spans can't live in a
## plain Label. `plain_text` is the rendered text stripped of BBCode tags — it is what gets
## measured to pick the font size, since the tags themselves take no width. Re-fits on resize
## so the line stays proportional across resolutions.
static func autoscale_richtext(rich: RichTextLabel, plain_text: String, max_size: int, min_size: int = 10) -> void:
	rich.resized.connect(_fit_richtext.bind(rich, plain_text, max_size, min_size))
	_fit_richtext.bind(rich, plain_text, max_size, min_size).call_deferred()


## Picks the largest font size in [min_size, max_size] whose rendered `plain_text` fits the
## RichTextLabel's current width, and applies it via the "normal_font_size" override (the key
## RichTextLabel reads for its base font size). Falls back to the engine default font when the
## label has no themed font yet. Only writes when the size changes, so the relayout settles.
static func _fit_richtext(rich_obj: Variant, plain_text: String, max_size: int, min_size: int) -> void:
	# `rich_obj` is untyped for the same reason as `_fit_label`: this runs deferred / on the
	# `resized` signal, so the RichTextLabel may already be freed. Bail out if it is invalid.
	if not is_instance_valid(rich_obj):
		return
	var rich: RichTextLabel = rich_obj as RichTextLabel
	if rich == null:
		return
	var avail_width: float = rich.size.x
	var font: Font = rich.get_theme_font("normal_font")
	if font == null:
		font = ThemeDB.fallback_font
	if avail_width <= 0.0 or font == null or plain_text.is_empty():
		return

	var best: int = min_size
	for size: int in range(max_size, min_size - 1, -1):
		if font.get_string_size(plain_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= avail_width:
			best = size
			break

	if rich.get_theme_font_size("normal_font_size") != best:
		rich.add_theme_font_size_override("normal_font_size", best)


# ── Unified Theme tokens (UIThemeMgr) ──────────────────────────────────────
# Helpers that recolour menu chrome from a UITheme so screens can restyle on
# UIThemeMgr.theme_changed. The stock menu-context default tokens mirror the
# hardcoded values below, so the first apply reproduces the original look.

## Recolours a menu button from a UITheme's tokens WITHOUT touching its font size or minimum
## size (so it composes with normalize_button_fonts and the button's build-time geometry). Call
## from a screen's _apply_theme(). Mirrors style_menu_button's stylebox/colour treatment.
static func apply_button_theme(button: Button, t: UITheme) -> void:
	# A semantically-coloured button (the orange MODS badge) keeps its colour through every theme
	# change — see SEMANTIC_COLOR_META.
	if button.has_meta(SEMANTIC_COLOR_META):
		return
	button.add_theme_stylebox_override("normal", themed_box(t, t.bg_cell, t.border_normal))
	var hover: StyleBoxFlat = themed_box(t, t.bg_hover, t.border_normal.lightened(0.25))
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_stylebox_override("pressed", themed_box(t, t.bg_pressed, t.border_normal))
	button.add_theme_color_override("font_color", t.text_primary)
	button.add_theme_color_override("font_hover_color", t.text_hover)
	button.add_theme_color_override("font_pressed_color", t.text_dim)


## Builds a StyleBoxFlat from a UITheme's box tokens: fill + border colour with the theme's border
## width, corner radius and content margins. Shared by the themeable screens (buttons, panels, cells).
static func themed_box(t: UITheme, fill: Color, border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(t.border_width)
	sb.set_corner_radius_all(t.corner_radius)
	sb.content_margin_left = t.content_margin_h
	sb.content_margin_right = t.content_margin_h
	sb.content_margin_top = t.content_margin_v
	sb.content_margin_bottom = t.content_margin_v
	return sb


## Sets a PanelContainer/Panel's background to the theme's solid background colour — the themed
## counterpart of apply_black_background (whose default token is black, so the first apply matches).
static func apply_themed_background(panel: Control, t: UITheme) -> void:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = t.bg_solid
	panel.add_theme_stylebox_override("panel", sb)


## Paints a button's normal/hover/pressed/focus/disabled fills from four colours (rounded, lightly
## bordered), keeping white text in every state. The commit / destructive action buttons in the card
## editor and deck editor share this look; it lived as a private copy in each.
static func apply_button_palette(button: Button, normal_col: Color, hover_col: Color, pressed_col: Color, disabled_col: Color) -> void:
	var make_style: Callable = func(bg: Color) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = bg
		s.border_color = bg.lightened(0.25)
		s.set_border_width_all(1)
		s.set_corner_radius_all(6)
		s.content_margin_left = 12
		s.content_margin_right = 12
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		return s
	button.add_theme_stylebox_override("normal", make_style.call(normal_col))
	button.add_theme_stylebox_override("hover", make_style.call(hover_col))
	button.add_theme_stylebox_override("pressed", make_style.call(pressed_col))
	button.add_theme_stylebox_override("focus", make_style.call(hover_col))
	button.add_theme_stylebox_override("disabled", make_style.call(disabled_col))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))
