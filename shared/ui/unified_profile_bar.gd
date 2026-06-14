## UnifiedProfileBar — the single top bar shared by every mini-game (Empire Icon, IconsTD, and the
## model it mirrors, Icons & Minions). It unifies what used to be three different bars: the profile
## row (picture + banner + username, opening the shared Player Profile preferences), the centered
## doubloon counter, the ">_" Dev Console button, and the right-side SHOP + DECK buttons.
##
## Per the design brief, the SHOP opens the shared UnifiedShop (doubloons + buy cards, with the
## profile row right there on top for picture/banner edits) and the DECK button opens the shared
## UnifiedDeckBuilder — the ONLY screen that differs per game, and only in its saved deck + limit +
## filter, which are injected here as config. Everything else looks and behaves identically.
##
## Instance it in code (add_child(UnifiedProfileBar.new())) on top of a full-rect screen; it is a
## full-rect overlay that ignores mouse input except on its own widgets, so the menu underneath
## stays clickable.
class_name UnifiedProfileBar
extends Control

## Shared screens reused from Icons & Minions (the canonical profile/dev surfaces).
const DEV_CONSOLE_PATH: String = "res://icons_tcg/scenes/dev_console.tscn"
const PLAYER_PROFILE_PATH: String = "res://icons_tcg/scenes/player_profile.tscn"

const BAR_BOTTOM: float = 134.0
const SHOP_FONT_SIZE: int = 48
const USERNAME_COLOR: Color = Color(0.8, 0.8, 0.82)
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")
const HIGHLIGHT_GOLD_BRIGHT: Color = Color("#FFE89A")
const DECK_TEAL: Color = Color("#3FE0B0")
const DECK_TEAL_BRIGHT: Color = Color("#7CF2D4")
const DEV_GREEN: Color = Color("#5CE65C")
const DEV_GREEN_BRIGHT: Color = Color("#9CFF9C")
const PIC_FRAME_BORDER: Color = Color(0.5, 0.5, 0.6, 0.9)
const BAR_BORDER_COLOR: Color = Color(0.4, 0.4, 0.5, 0.9)

# --- Behaviour flags (set before/after add; checked at click time) -----------------------------
## When false, clicking the profile row does NOT open the Player Profile (set on bars that live
## inside a screen which shouldn't re-navigate).
var navigation_enabled: bool = true
## When false, the SHOP and DECK buttons do nothing (set on bars nested inside the shop / deck
## builder so they can't recursively reopen the flow).
var shop_navigation_enabled: bool = true
## When false the ">_" Dev Console button is never shown.
var show_dev_console_button: bool = true
## When false the DECK button is hidden entirely (e.g. a future layer with no editable deck).
var show_deck_button: bool = true

# --- Shop config (forwarded to UnifiedShop) ----------------------------------------------------
var shop_card_class: int = Constants.CardClass.ICON
var shop_seasons: Array = [Constants.Season.S25]

# --- Deck-builder config (forwarded to UnifiedDeckBuilder) --------------------------------------
var deck_get: Callable = Callable()
var deck_set: Callable = Callable()
var deck_limit: int = 4
var deck_card_class: int = Constants.CardClass.ICON
var deck_seasons: Array = [Constants.Season.S25]
var deck_title: String = "ICON DECK"

# --- Widgets -----------------------------------------------------------------------------------
var _banner_panel: Panel = null
var _profile_pic: TextureRect = null
var _profile_pic_frame: PanelContainer = null
var _name_label: Label = null
var _doubloon_label: Label = null
var _dev_button: PanelContainer = null
var _shop_button: PanelContainer = null
var _deck_button: PanelContainer = null

# --- Overlays ----------------------------------------------------------------------------------
var _shop_overlay: Control = null
var _deck_overlay: Control = null
var _dev_console_overlay: Control = null
var _player_profile_overlay: Control = null


## Reaches ProfileMgr at runtime (its compile-time global can resolve unreliably from the autoload
## cluster — see profile_manager.gd). The /root/ lookup always resolves.
func _profile() -> Node:
	return get_node_or_null("/root/ProfileMgr")


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_bar()

	CurrencyMgr.doubloons_changed.connect(func(_v: int) -> void: _refresh())
	var prof: Node = _profile()
	if prof != null:
		prof.profile_created.connect(func(_u: String) -> void: _refresh())
		prof.profile_deleted.connect(_refresh)
		prof.profile_picture_changed.connect(func(_c: StringName) -> void: _refresh())
		prof.banner_changed.connect(func(_b: StringName) -> void: _refresh())
	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _update_dev_visibility())
	_update_dev_visibility()
	_refresh()


# ---------------------------------------------------------------------------
# Bar construction
# ---------------------------------------------------------------------------

func _build_bar() -> void:
	# Bottom rule under the bar.
	var rule: Panel = Panel.new()
	rule.anchor_right = 1.0
	rule.offset_bottom = BAR_BOTTOM
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rule_style: StyleBoxFlat = StyleBoxFlat.new()
	rule_style.bg_color = Color(0, 0, 0, 0)
	rule_style.border_color = BAR_BORDER_COLOR
	rule_style.border_width_bottom = 2
	rule.add_theme_stylebox_override("panel", rule_style)
	add_child(rule)

	# Banner behind the profile row (left 33%). Painted from the active banner; hidden if no profile.
	_banner_panel = Panel.new()
	_banner_panel.anchor_right = 0.33
	_banner_panel.offset_left = 16.0
	_banner_panel.offset_top = 14.0
	_banner_panel.offset_bottom = BAR_BOTTOM
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_banner_panel)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.anchor_right = 1.0
	bar.offset_left = 16.0
	bar.offset_right = -16.0
	bar.offset_top = 14.0
	bar.custom_minimum_size = Vector2(0, 120)
	bar.add_theme_constant_override("separation", 24)
	add_child(bar)

	# Left: profile picture + username (clickable row → Player Profile).
	var profile_row: HBoxContainer = HBoxContainer.new()
	profile_row.add_theme_constant_override("separation", 18)
	profile_row.mouse_filter = Control.MOUSE_FILTER_STOP
	profile_row.tooltip_text = "Profile options"
	profile_row.gui_input.connect(_on_profile_row_input)
	bar.add_child(profile_row)

	_profile_pic_frame = PanelContainer.new()
	_profile_pic_frame.add_theme_stylebox_override("panel", _pic_frame_style(PIC_FRAME_BORDER))
	_profile_pic_frame.custom_minimum_size = Vector2(108, 108)
	_profile_pic_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_profile_pic_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_row.add_child(_profile_pic_frame)

	_profile_pic = TextureRect.new()
	_profile_pic.custom_minimum_size = Vector2(96, 96)
	# A pre-cropped square atlas (built in _refresh_pic via ArtFocus.make_atlas) painted into the
	# square frame — STRETCH_SCALE fits it with no distortion, exactly like the Icons & Minions bar.
	# EXPAND_IGNORE_SIZE is REQUIRED: without it a TextureRect reports the full source-image
	# dimensions (e.g. 756x512 card art) as its minimum size, which balloons the frame, the profile
	# row, and the whole bar down over the menu underneath.
	_profile_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_pic_frame.add_child(_profile_pic)

	_name_label = _label("Challenger", USERNAME_COLOR)
	profile_row.add_child(_name_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)

	# Dev console ">_" button.
	_dev_button = _make_button(">_", DEV_GREEN, Color.BLACK)
	_dev_button.tooltip_text = "Open the Dev Console"
	_dev_button.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_open_dev_console())
	_dev_button.mouse_entered.connect(func() -> void: _restyle(_dev_button, DEV_GREEN_BRIGHT, Color.BLACK))
	_dev_button.mouse_exited.connect(func() -> void: _restyle(_dev_button, DEV_GREEN, Color.BLACK))
	bar.add_child(_dev_button)

	# DECK button (teal) — opens the per-game deck builder.
	_deck_button = _make_button("DECK", DECK_TEAL, Color(0.10, 0.18, 0.16))
	_deck_button.tooltip_text = "Build your Icon deck"
	_deck_button.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_deck_builder())
	_deck_button.mouse_entered.connect(func() -> void: _restyle(_deck_button, DECK_TEAL_BRIGHT, Color(0.10, 0.18, 0.16)))
	_deck_button.mouse_exited.connect(func() -> void: _restyle(_deck_button, DECK_TEAL, Color(0.10, 0.18, 0.16)))
	_deck_button.visible = show_deck_button
	bar.add_child(_deck_button)

	# SHOP button (gold) — opens the shared shop.
	_shop_button = _make_button("SHOP", HIGHLIGHT_GOLD, Color(0.22, 0.22, 0.24))
	_shop_button.tooltip_text = "Open the Shop"
	_shop_button.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_shop())
	_shop_button.mouse_entered.connect(func() -> void: _restyle(_shop_button, HIGHLIGHT_GOLD_BRIGHT, Color(0.22, 0.22, 0.24)))
	_shop_button.mouse_exited.connect(func() -> void: _restyle(_shop_button, HIGHLIGHT_GOLD, Color(0.22, 0.22, 0.24)))
	bar.add_child(_shop_button)

	# Transparent click-catcher over the banner region → opens Player Profile (matches TCG bar).
	var banner_click: Control = Control.new()
	banner_click.anchor_right = 0.33
	banner_click.offset_left = 16.0
	banner_click.offset_top = 14.0
	banner_click.offset_bottom = BAR_BOTTOM
	banner_click.mouse_filter = Control.MOUSE_FILTER_STOP
	banner_click.tooltip_text = "Profile options"
	banner_click.gui_input.connect(_on_profile_row_input)
	add_child(banner_click)

	# Center: doubloon counter.
	_build_doubloon_counter()


func _build_doubloon_counter() -> void:
	var layer: Control = Control.new()
	layer.anchor_right = 1.0
	layer.offset_top = 14.0
	layer.offset_bottom = BAR_BOTTOM
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = _button_style(HIGHLIGHT_GOLD, Color.BLACK)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var coin: Panel = MenuStyle.make_coin(SHOP_FONT_SIZE, Color.BLACK, 2.0)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(coin)
	_doubloon_label = _label("0", HIGHLIGHT_GOLD)
	row.add_child(_doubloon_label)


# ---------------------------------------------------------------------------
# Styling helpers
# ---------------------------------------------------------------------------

func _make_button(text: String, accent: Color, fill: Color) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc.mouse_filter = Control.MOUSE_FILTER_STOP
	pc.add_theme_stylebox_override("panel", _button_style(accent, fill))
	pc.add_child(_label(text, accent))
	return pc


func _restyle(pc: PanelContainer, accent: Color, fill: Color) -> void:
	if pc != null:
		pc.add_theme_stylebox_override("panel", _button_style(accent, fill))


func _button_style(border: Color, fill: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(10)
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


func _pic_frame_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.18, 1.0)
	style.border_color = border
	style.set_border_width_all(4)
	style.set_corner_radius_all(8)
	return style


func _label(text: String, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", SHOP_FONT_SIZE)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 12)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

func _refresh() -> void:
	if _doubloon_label != null:
		_doubloon_label.text = str(CurrencyMgr.get_doubloons_raw())
	var prof: Node = _profile()
	var has_profile: bool = prof != null and prof.has_method("has_profile") and prof.has_profile()
	if _name_label != null:
		_name_label.text = prof.get_username() if has_profile else "Challenger"
	_refresh_pic(prof, has_profile)
	_refresh_banner(prof, has_profile)


func _refresh_pic(prof: Node, has_profile: bool) -> void:
	if _profile_pic == null:
		return
	if not has_profile:
		_profile_pic.texture = null
		return
	var pic_id: StringName = prof.get_profile_picture()
	if pic_id != &"":
		# Build the square crop the bar shows from the source image + its authored focus, exactly like
		# the Icons & Minions ProfileBar — so card and achievement-photo pictures both render as a
		# framed square instead of the raw (wide) source texture.
		_profile_pic.texture = ArtFocus.make_atlas(
			prof.get_picture_source_texture(pic_id), prof.get_picture_focus(pic_id))
	else:
		_profile_pic.texture = null


func _refresh_banner(prof: Node, has_profile: bool) -> void:
	if _banner_panel == null:
		return
	if not has_profile:
		_banner_panel.visible = false
		if _profile_pic_frame != null:
			_profile_pic_frame.add_theme_stylebox_override("panel", _pic_frame_style(PIC_FRAME_BORDER))
		return
	_banner_panel.visible = true
	var border: Color = prof.get_banner_border(prof.get_banner())
	var fill: Color = _banner_color(prof).darkened(0.7)
	_banner_panel.add_theme_stylebox_override("panel", MenuStyle.banner_stylebox(fill, border))
	if _profile_pic_frame != null:
		_profile_pic_frame.add_theme_stylebox_override("panel", _pic_frame_style(border))


func _banner_color(prof: Node) -> Color:
	var active: StringName = prof.get_banner()
	for banner: Dictionary in prof.get_banners():
		if banner.get("id", &"") == active:
			return banner.get("color", Color("#CD7F32"))
	return Color("#CD7F32")


func _update_dev_visibility() -> void:
	if _dev_button != null:
		_dev_button.visible = show_dev_console_button and DevTools.is_button_visible()


# ---------------------------------------------------------------------------
# Overlays
# ---------------------------------------------------------------------------

## Forces an overlay this bar just parented to cover the WHOLE viewport. The bar is a plain Control
## inside each mini-game's menu, so a child overlay anchored PRESET_FULL_RECT only fills the bar's
## own rect — which is why the shop / deck / profile screens popped over too small in IconsTD and
## Empire Icon. Going top-level re-anchors the overlay to the viewport directly, so it always fills
## the screen regardless of the bar's size or position. Call right after add_child().
func _present_fullscreen(overlay: Control) -> void:
	overlay.top_level = true
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Opens the shared shop as a full-screen overlay (Icons-only by default).
func open_shop() -> void:
	if not shop_navigation_enabled or _shop_overlay != null:
		return
	var shop := UnifiedShop.new()
	shop.card_class = shop_card_class
	shop.seasons = shop_seasons
	add_child(shop)
	_shop_overlay = shop
	shop.back_requested.connect(_close_shop)


func _close_shop() -> void:
	if _shop_overlay != null:
		_shop_overlay.queue_free()
		_shop_overlay = null


## Opens the shared deck builder as a full-screen overlay, configured for this game's deck.
func open_deck_builder() -> void:
	if not shop_navigation_enabled or _deck_overlay != null:
		return
	var builder := UnifiedDeckBuilder.new()
	builder.deck_get = deck_get
	builder.deck_set = deck_set
	builder.deck_limit = deck_limit
	builder.card_class = deck_card_class
	builder.seasons = deck_seasons
	builder.builder_title = deck_title
	add_child(builder)
	_deck_overlay = builder
	builder.back_requested.connect(_close_deck_builder)


func _close_deck_builder() -> void:
	if _deck_overlay != null:
		_deck_overlay.queue_free()
		_deck_overlay = null


func _open_dev_console() -> void:
	if _dev_console_overlay != null:
		return
	var scene: PackedScene = load(DEV_CONSOLE_PATH)
	if scene == null:
		push_warning("UnifiedProfileBar: dev console scene unavailable")
		return
	var console: Control = scene.instantiate()
	add_child(console)
	_present_fullscreen(console)
	_dev_console_overlay = console
	if console.has_signal("back_requested"):
		console.back_requested.connect(_close_dev_console)


func _close_dev_console() -> void:
	if _dev_console_overlay != null:
		_dev_console_overlay.queue_free()
		_dev_console_overlay = null


func _on_profile_row_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_player_profile()


## Opens the shared Player Profile (picture / banner / colors) as a full-screen overlay. Only when a
## profile exists — profile creation stays the Icons & Minions main menu's job.
func _open_player_profile() -> void:
	if not navigation_enabled or _player_profile_overlay != null:
		return
	var prof: Node = _profile()
	if prof == null or not prof.has_profile():
		return
	var scene: PackedScene = load(PLAYER_PROFILE_PATH)
	if scene == null:
		push_warning("UnifiedProfileBar: player profile scene unavailable")
		return
	var screen: Control = scene.instantiate()
	add_child(screen)
	_present_fullscreen(screen)
	_player_profile_overlay = screen
	if screen.has_signal("back_requested"):
		screen.back_requested.connect(_close_player_profile)


func _close_player_profile() -> void:
	if _player_profile_overlay != null:
		_player_profile_overlay.queue_free()
		_player_profile_overlay = null


## Closes the topmost overlay this bar owns (profile prefs / dev console / deck builder / shop), so
## a host can route ESC here before falling back to its own back-navigation. Returns true if it
## closed one. Lets ESC dismiss the shop or deck builder instead of dropping the whole layer.
func handle_back() -> bool:
	if _player_profile_overlay != null:
		_close_player_profile()
		return true
	if _dev_console_overlay != null:
		_close_dev_console()
		return true
	if _deck_overlay != null:
		_close_deck_builder()
		return true
	if _shop_overlay != null:
		_close_shop()
		return true
	return false
