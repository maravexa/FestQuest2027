## UnifiedMods — the shared Mods submenu used by every mini-game, a faithful copy of the Icons &
## Minions / IconsTD Mods screen: a "MODS" title above a scrollable button list carrying the single
## DEV TOOLS toggle, with the unified top bar overlaid.
##
## The DEV TOOLS toggle flips all three shared developer tools together via the global DevTools
## autoload — the ">_" Dev Console button on every top bar, plus the Deck/Card editor buttons on the
## shared EditorNavBar — and shows a coloured ON/OFF badge. This is how a mini-game enables the dev
## console + log, exactly like Icons & Minions.
##
## Code-instantiated (UnifiedMods.new()) and hosted as a child of a layer's main controller, which
## shows/hides its own menu and listens for back_requested.
class_name UnifiedMods
extends PanelContainer

signal back_requested

const TOGGLE_ON_COLOR: Color = Color("#5CE65C")
const TOGGLE_OFF_COLOR: Color = Color("#C0392B")
const TOGGLE_INDICATOR_MARGIN: int = 80
const TOGGLE_INDICATOR_PADDING: int = 24
const BUTTON_HEIGHT_RATIO: float = 0.115
const BUTTON_MIN_HEIGHT: int = 48

var _dev_tools_indicator: Label = null
var _mod_list: VBoxContainer = null
var _sized_buttons: Array[Button] = []

## Every [mod_id (String), indicator (Label)] pair for the content-pack rows, so _refresh_states
## can re-read each mod's live enabled state from ModLoader.
var _mod_indicators: Array[Array] = []

# Optional roster config forwarded to this screen's top bar so its SHOP / DECK buttons open the
# shared deck builder against the host mini-game's Icon roster. Set by the host before add_child().
var _roster_get: Callable = Callable()
var _roster_set: Callable = Callable()
var _roster_limit: int = 4
var _roster_title: String = "ROSTER"
var _roster_seasons: Array = [Constants.Season.S25]
var _roster_configured: bool = false

## Which mini-game hosts this Mods screen — forwarded to its top bar so the Dev Console it opens
## filters cheats per game (see DevCheats). Set by the host before add_child(); defaults to I&M.
var game_context: int = DevCheats.Game.ICONS_MINIONS

## Stable id of the host mini-game (e.g. &"icons_td"). Set by the host before add_child(); used to
## list only the content packs targeting this game under the DEV TOOLS toggle.
var game_id: StringName = &""

## Configures the top bar (SHOP / DECK) for the host mini-game's roster. Call before add_child().
func configure_roster(get_cb: Callable, set_cb: Callable, limit: int, title: String, seasons: Array) -> void:
	_roster_get = get_cb
	_roster_set = set_cb
	_roster_limit = limit
	_roster_title = title
	_roster_seasons = seasons
	_roster_configured = true


func _ready() -> void:
	# Full-rect for safety: hosts add this to a PanelContainer (which fits it) but a plain-Control
	# host would not, so anchor it to fill explicitly either way.
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()


func _build_ui() -> void:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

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

	var dev: Array = _make_toggle_button("DEV TOOLS")
	var dev_btn: Button = dev[0]
	_dev_tools_indicator = dev[1]
	dev_btn.pressed.connect(func() -> void: DevTools.toggle_dev_tools_enabled())
	_mod_list.add_child(dev_btn)

	# Content packs targeting this mini-game, listed under DEV TOOLS as live ON/OFF toggles
	# (the bundled example pack + any user-installed mods for this game).
	var mod_buttons: Array[Button] = _build_mod_rows()

	var back_btn: Button = _make_button("BACK")
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	_sized_buttons = [dev_btn]
	_sized_buttons.append_array(mod_buttons)
	_sized_buttons.append(back_btn)
	resized.connect(_apply_button_heights)
	_apply_button_heights.call_deferred()

	MenuStyle.normalize_button_fonts(_sized_buttons, 120, 16, 0.85)
	dev_btn.resized.connect(func() -> void: _sync_indicator_font(dev_btn, _dev_tools_indicator))
	_sync_indicator_font.call_deferred(dev_btn, _dev_tools_indicator)

	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.deck_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.card_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	ModLoader.mod_enabled_changed.connect(func(_id: StringName, _on: bool) -> void: _refresh_states())
	_refresh_states()

	var bar := ProfileBar.new()
	if _roster_configured:
		bar.configure_roster(_roster_get, _roster_set, _roster_limit, _roster_title, _roster_seasons)
	bar.game_context = game_context
	add_child(bar)


## Builds one live ON/OFF toggle row per content pack targeting this screen's mini-game, added to
## the mod list under the DEV TOOLS toggle. Pressing a row flips the whole pack on/off through
## ModLoader (content is unregistered/re-registered immediately — no restart). Returns the row
## buttons so they share the responsive sizing.
func _build_mod_rows() -> Array[Button]:
	var out: Array[Button] = []
	for mod: Dictionary in ModLoader.get_mods_for_game(game_id):
		var mod_id: String = str(mod.get("mod_id", ""))
		var row: Array = _make_toggle_button(str(mod.get("name", mod.get("mod_id", "Mod"))))
		var btn: Button = row[0]
		var indicator: Label = row[1]
		btn.pressed.connect(func() -> void:
			ModLoader.set_mod_enabled(mod_id, not ModLoader.is_mod_enabled(mod_id)))
		_mod_list.add_child(btn)
		btn.resized.connect(func() -> void: _sync_indicator_font(btn, indicator))
		_sync_indicator_font.call_deferred(btn, indicator)
		_mod_indicators.append([mod_id, indicator])
		out.append(btn)
	return out


func _refresh_states() -> void:
	_apply_indicator(_dev_tools_indicator, DevTools.is_dev_tools_enabled())
	for pair: Array in _mod_indicators:
		_apply_indicator(pair[1] as Label, ModLoader.is_mod_enabled(str(pair[0])))


func _apply_button_heights() -> void:
	if size.y <= 0.0:
		return
	var h: int = maxi(BUTTON_MIN_HEIGHT, int(round(size.y * BUTTON_HEIGHT_RATIO)))
	for b: Button in _sized_buttons:
		if is_instance_valid(b) and b.custom_minimum_size.y != float(h):
			b.custom_minimum_size.y = h


func _apply_indicator(indicator: Label, on: bool) -> void:
	if indicator == null:
		return
	indicator.text = "ON" if on else "OFF"
	indicator.add_theme_color_override("font_color", TOGGLE_ON_COLOR if on else TOGGLE_OFF_COLOR)


func _make_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return btn


func _make_toggle_button(text: String) -> Array:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	for state: String in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = btn.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null:
			sb.content_margin_right = TOGGLE_INDICATOR_MARGIN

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


func _sync_indicator_font(button: Button, indicator: Label) -> void:
	if not is_instance_valid(button) or not is_instance_valid(indicator):
		return
	var fs: int = button.get_theme_font_size("font_size")
	if fs <= 0:
		return
	if indicator.get_theme_font_size("font_size") != fs:
		indicator.add_theme_font_size_override("font_size", fs)

	var font: Font = indicator.get_theme_font("font")
	if font == null:
		return
	var badge_w: float = maxf(
		font.get_string_size("ON", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x,
		font.get_string_size("OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var strip: int = maxi(TOGGLE_INDICATOR_MARGIN, int(ceil(badge_w)) + TOGGLE_INDICATOR_PADDING)

	for state: String in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = button.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null and sb.content_margin_right != float(strip):
			sb.content_margin_right = strip

	indicator.offset_left = -(strip - 6)
	indicator.offset_right = -12
