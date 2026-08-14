## ProfileBar — the Icons & Minions title-screen top bar, shared by every splash-style
## screen (the main menu and the Campaign menu). It floats the username + profile picture
## on the left, the doubloon counter centered across the bar, the Shop button on the right, and owns all of
## the bar's modal flows: first-run profile creation, the profile dropdown, the (unlocked-
## card-gated) picture picker, account deletion, and the dev doubloon editor.
##
## Instance it in code (`add_child(ProfileBar.new())`) on top of a full-rect screen; it is a
## full-rect overlay that ignores mouse input except on the bar widgets and its own modals,
## so the menu underneath stays clickable.
class_name ProfileBar
extends Control

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier.
## ProfileMgr anchors an autoload cluster whose cyclic dependency makes its compile-time
## global identifier resolve non-deterministically as "Identifier not found" (see
## profile_manager.gd::_sibling for the full rationale). The /root/ lookup resolves at runtime.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## First-run faction choices map each S25 guild to its starter deck. The guild list is
## derived from GUILD_SEASON_MAP (Season.S25 entries) and each deck path is resolved by
## convention, so there is no hand-maintained name/path table to drift.
##
## This reads `s25_starter_decks/` — the same folder GuildSelectController uses — rather
## than `common/`. `common/` used to hold a byte-identical twin of it (one faction-named
## deck each), but it is now the Campaign's Common-tier bounty pool: three archetype decks
## per guild, named `<guild>_<archetype>.tres`, with no faction-named file to resolve by
## convention. The starter folder is the deck a new profile should be granted anyway.
const STARTER_DECK_DIR: String = "res://shared/data/decks/s25_starter_decks/"

## The deck builder scene the Shop button opens. It hosts three of the four EditorNavBar views as
## in-scene tabs — Shop, Deck Builder, and Deck Editor — so switching between them never reloads
## the card catalogue. The Card Editor is the only other view, and it lives in its own scene.
const DECK_BUILDER_PATH: String = "res://icons_tcg/scenes/deck_builder.tscn"
const CARD_EDITOR_PATH: String = "res://icons_tcg/scenes/card_editor.tscn"

## The Dev Console scene the ">_" dev button opens (a full-screen overlay above the menu).
const DEV_CONSOLE_PATH: String = "res://icons_tcg/scenes/dev_console.tscn"

## The Player Profile scene the profile row (username + picture) opens as a full-screen
## overlay — a tabbed Profile / Stats / Settings menu.
const PLAYER_PROFILE_PATH: String = "res://icons_tcg/scenes/player_profile.tscn"

## Username text colour: light grey at rest, gold while the profile row is hovered.
const USERNAME_COLOR: Color = Color(0.8, 0.8, 0.82)
## Gold used for the Shop button's default look and the profile-row hover highlight. The Shop
## button's border + its lit hover tint are now theme tokens (UITheme *_profile → shop_button); this
## constant remains the profile-row hover colour and the initial pre-theme Shop fill.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")
## Green used for the ">_" Dev Console button (border + text), brighter on hover.
const DEV_CONSOLE_GREEN: Color = Color("#5CE65C")
const DEV_CONSOLE_GREEN_BRIGHT: Color = Color("#9CFF9C")
## Exotic-rarity purple used for the DECK button's default look. The DECK button sits beside SHOP on
## EVERY top bar (Icons & Minions and both mini-games), painted in the exotic rarity colour
## (Constants.RARITY_COLORS[Rarity.EXOTIC] = #631EA3). Its border + lit hover tint are now theme
## tokens (UITheme *_profile → deck_button); this constant is the initial pre-theme DECK fill.
const DECK_PURPLE: Color = Color("#631EA3")
## Profile picture frame border colour before a profile exists (gold on hover). Once a profile is
## active the frame border is inherited from the selected banner's colour (see _pic_border_color).
const PIC_FRAME_BORDER: Color = Color(0.5, 0.5, 0.6, 0.9)

## Grey used for the bar's bottom border, matching the other grey UI borders (menu
## buttons / modal panels).
const BAR_BORDER_COLOR: Color = Color(0.4, 0.4, 0.5, 0.9)

## Y extent of the bar (offset_top + custom height) — the bottom border rule is drawn
## across the full screen width at this height to underline the bar.
const BAR_BOTTOM: float = 134.0

## Font size of the Shop button's "SHOP" title. The centered doubloon coin and count read at
## this same size so the counter matches the Shop button's title weight.
const SHOP_FONT_SIZE: int = 48

## Top-bar widgets (built in code).
var _profile_row: HBoxContainer = null
## The profile banner: a button-style frame (thick coloured border + tinted fill) that fills the
## left 40% of the bar, sitting behind the profile picture + username. Its colours come from the
## active profile's selected banner (ProfileMgr.get_banner).
var _banner_panel: Panel = null
## A transparent click-catcher sized to the banner, sitting ON TOP of the bar's left region so a
## click anywhere across the banner (not just on the picture/username) opens the Player Profile.
## Drawn nothing — the banner fill and the picture/username render beneath it.
var _banner_click: Control = null
var _profile_pic: TextureRect = null
var _profile_pic_frame: PanelContainer = null
var _profile_name_label: Label = null
## The Shop button (right side). It is a clickable PanelContainer (rather than a Button) so it
## carries the same grey-fill / gold-border styling as the doubloon counter and manages its own
## hover. It now holds only the "SHOP" title — the doubloon counter is its own centered panel.
var _shop_button: PanelContainer = null
var _shop_label: Label = null
## The doubloon count, shown in its own gold-bordered panel centered across the bar.
var _doubloon_count_label: Label = null
## The ">_" Dev Console button (left of the Shop button). Black fill, green border + text.
## Shown only when the Mods submenu has toggled the dev console on (via DevTools) AND this bar
## allows it (show_dev_console_button) — hidden by default.
var _dev_console_button: PanelContainer = null
var _dev_console_label: Label = null
## The white SOUND button (between the ">_" console button and DECK). Opens the shared audio mixer
## popup; its glyph crosses out while the master channel is silenced. Always visible — unlike the
## console button it is a player control, not a dev tool.
var _sound_button: SoundButton = null
## The optional teal DECK button (left of the Shop button), shown only when show_deck_button is on.
var _deck_button: PanelContainer = null
var _deck_label: Label = null

## When false, clicking the profile row does NOT open the Player Profile screen. Set false on
## the ProfileBar that lives INSIDE the Player Profile screen so it can't reopen itself.
var navigation_enabled: bool = true

## When false, the Shop button and open_editor() do NOTHING. Set false on the ProfileBar that
## lives INSIDE one of the card-tooling screens (deck builder / deck editor / card editor) so the
## bar's own Shop button is a no-op there — those screens navigate through their EditorNavBar, and
## opening a fresh overlay from a nested bar would stack duplicates (and reload the ~10s catalogue).
var shop_navigation_enabled: bool = true

## When false, the ">_" Dev Console button is never shown on this bar, regardless of the
## DevTools toggle. Set false on the ProfileBar that lives INSIDE the Dev Console so it
## can't recursively reopen itself.
var show_dev_console_button: bool = true

## When true the bar shows a purple DECK button (left of SHOP) that opens the deck builder straight
## on its Deck Builder tab. On by default so the DECK button sits beside SHOP on EVERY top bar —
## Icons & Minions and both mini-games alike. On a bar INSIDE a card-tooling screen (where
## shop_navigation_enabled is false) it is suppressed unless that screen supplies a
## deck_button_action — see the visibility rule in _build_bar.
var show_deck_button: bool = true

## Optional in-scene handler for the DECK button, set by a host that can serve the request ITSELF
## rather than by opening a second copy of the deck builder over the top of itself.
##
## The deck builder sets this so its own top bar keeps a working DECK button on every tab: pressing
## it switches to the Deck Builder tab in place. Without it the button vanished the moment you
## entered the Shop — SHOP stayed on screen (a no-op) while DECK disappeared, so the pair read as
## inconsistent and there was no way back to the deck from the shop except the bottom nav bar.
##
## When valid it REPLACES open_editor() for this button and also un-suppresses it on a bar whose
## shop_navigation_enabled is false, since the action is no longer a no-op there.
var deck_button_action: Callable = Callable()

## The same override for the SHOP button. A host that already contains the shop (the deck builder's
## Shop tab) serves the request by switching to it in place; a host that does not (the card editor)
## routes it the way its bottom nav bar used to, so SHOP still goes somewhere from every screen.
##
## SHOP is always VISIBLE — unlike DECK it was never suppressed — so without this it simply did
## nothing on a bar whose shop_navigation_enabled is false, which is how it came to disagree with
## the DECK button beside it.
var shop_button_action: Callable = Callable()

## Which mini-game this bar (and the Dev Console it opens) is running under — drives the Dev Console's
## per-game cheat filtering (see DevCheats). Defaults to Icons & Minions; the mini-game hosts set it
## to ICONS_TD / EMPIRE_ICON before add_child().
var game_context: int = DevCheats.Game.ICONS_MINIONS

## The bar's bottom rule stylebox, recoloured from the active profile-context UITheme.
var _bar_border_style: StyleBoxFlat = null

## Resolved SHOP / DECK button styles from the active profile-context UITheme (its &"shop_button" /
## &"deck_button" UITextStyle). Cached so the hover handlers can rebuild the panel stylebox with the
## style's lit border. Refreshed in _apply_theme().
var _shop_style: UITextStyle = null
var _deck_style: UITextStyle = null

## Roster mode — set on the mini-game bars (IconsTD / Empire Icon) so the SHOP and DECK buttons open
## the SAME Icons & Minions deck builder, but configured to edit that game's flat Icon roster (its
## save manager) instead of a TCG DeckMgr deck. Wired by configure_roster(); forwarded to the
## DeckBuilderController in open_editor(). Defaults keep the plain Icons & Minions behaviour.
var roster_mode: bool = false
var roster_get: Callable = Callable()
var roster_set: Callable = Callable()
var roster_limit: int = 4
var roster_title: String = "ROSTER"
var roster_seasons: Array = [Constants.Season.S25]

## Configures this bar for a mini-game's Icon roster: shows the DECK button and routes both SHOP and
## DECK through the shared deck builder in roster mode. Call before add_child() (the bar reads these
## in _ready()/_build_bar()).
func configure_roster(get_cb: Callable, set_cb: Callable, limit: int, title: String, seasons: Array) -> void:
	roster_mode = true
	roster_get = get_cb
	roster_set = set_cb
	roster_limit = limit
	roster_title = title
	roster_seasons = seasons
	show_deck_button = true

## Modal overlays (built on demand).
var _first_run_overlay: Control = null
## The Player Profile screen opened by the profile row (full-screen overlay above the menu).
var _player_profile_overlay: Control = null
## The card-tooling screen opened by the Shop button / EditorNavBar (full-screen overlay above the
## menu). One of the four views — Shop, Deck Builder, Deck Editor, Card Editor — swapped in place
## as the nav bar requests another. This ProfileBar is the host that owns and swaps it.
var _editor_overlay: Control = null
## The Dev Console opened by the ">_" dev button (full-screen overlay above the menu).
var _dev_console_overlay: Control = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_bar()

	CurrencyMgr.doubloons_changed.connect(_on_doubloons_changed)
	_profile().profile_created.connect(_on_profile_changed)
	_profile().profile_deleted.connect(_on_profile_deleted)
	_profile().profile_picture_changed.connect(_on_profile_picture_changed)
	_profile().banner_changed.connect(_on_banner_changed)

	# The dev-console button mirrors the global DevTools toggle (set from the Mods submenu),
	# so flipping it there shows/hides the button on every live ProfileBar at once.
	DevTools.button_visible_changed.connect(_on_dev_console_visible_changed)
	_update_dev_console_button_visibility()

	_refresh_top_bar()

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()


## Maps the bar's game_context to its Theme Editor context. The profile bar has no direct Theme
## button — it's reached via the editor's context dropdown.
func _profile_context() -> StringName:
	match game_context:
		DevCheats.Game.ICONS_TD: return &"td_profile"
		DevCheats.Game.EMPIRE_ICON: return &"empire_profile"
		DevCheats.Game.ICON_ARENA: return &"arena_profile"
		DevCheats.Game.ICON_BRAWL: return &"brawl_profile"
		_: return &"tcg_profile"


func _on_theme_changed(context_id: StringName) -> void:
	if context_id == _profile_context():
		_apply_theme()


## Theming: recolours the bar's bottom rule, the SHOP button, and the DECK button from the
## profile-context UITheme. The remaining widgets (Console green, doubloon gold, avatar frame) keep
## their semantic, function-coded colours and hover treatments.
func _apply_theme() -> void:
	var ctx: StringName = _profile_context()
	if _bar_border_style != null:
		_bar_border_style.border_color = UIThemeMgr.get_theme(ctx).border_normal
	_shop_style = UIThemeMgr.get_text_style(ctx, &"shop_button")
	_deck_style = UIThemeMgr.get_text_style(ctx, &"deck_button")
	_apply_branded_button(_shop_button, _shop_label, _shop_style)
	_apply_branded_button(_deck_button, _deck_label, _deck_style)


## Restyles a branded PanelContainer "button" (SHOP / DECK) and its outlined title label from a
## themed UITextStyle: the rest-state border + fill on the box, and glyph colour / outline / size on
## the label. The hover handlers re-derive the lit border from the same cached style.
func _apply_branded_button(button: PanelContainer, label: Label, style: UITextStyle) -> void:
	if button == null or style == null:
		return
	button.add_theme_stylebox_override("panel", _branded_button_style(style, style.border_color))
	if label != null:
		label.add_theme_color_override("font_color", style.text_color)
		label.add_theme_color_override("font_outline_color", style.outline_color)
		label.add_theme_constant_override("outline_size", style.outline_width)
		label.add_theme_font_size_override("font_size", style.font_size if style.font_size > 0 else SHOP_FONT_SIZE)


## A branded-button stylebox from a themed UITextStyle: the style's fill, border width and corner
## radius with the supplied border colour (so the rest and hover states share one builder). Content
## margins match the original _shop_button_style so the bar's layout is unchanged.
func _branded_button_style(style: UITextStyle, border: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = style.fill_color
	s.border_color = border
	s.set_border_width_all(style.border_width)
	s.set_corner_radius_all(style.corner_radius)
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


## Shows the first-run profile prompt if no profile exists yet. Call this from the host
## screen's _ready() (only the main menu should drive first-run).
func check_first_run() -> void:
	if not _profile().has_profile():
		_show_first_run()

# ---------------------------------------------------------------------------
# Bar construction (profile left, doubloon counter right) — sized 3× tall
# ---------------------------------------------------------------------------

func _build_bar() -> void:
	# A full-width rule under the bar: a transparent panel that draws only a bottom border
	# in the shared grey. Added first (and mouse-transparent) so it sits behind the bar
	# widgets and never intercepts clicks.
	var border_line: Panel = Panel.new()
	border_line.anchor_left = 0.0
	border_line.anchor_right = 1.0
	border_line.anchor_top = 0.0
	border_line.anchor_bottom = 0.0
	border_line.offset_top = 0.0
	border_line.offset_bottom = BAR_BOTTOM
	border_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border_style: StyleBoxFlat = StyleBoxFlat.new()
	border_style.bg_color = Color(0, 0, 0, 0)
	border_style.border_color = BAR_BORDER_COLOR
	border_style.border_width_bottom = 2
	border_line.add_theme_stylebox_override("panel", border_style)
	add_child(border_line)
	_bar_border_style = border_style

	# The profile banner sits behind the bar widgets, filling the left 33% of the bar so the
	# profile picture + username read on top of it. Mouse-transparent so clicks pass through to
	# the profile row. Added before the bar HBox so it draws underneath.
	_banner_panel = Panel.new()
	_banner_panel.anchor_left = 0.0
	_banner_panel.anchor_right = 0.33
	_banner_panel.anchor_top = 0.0
	_banner_panel.anchor_bottom = 0.0
	_banner_panel.offset_left = 16.0
	_banner_panel.offset_right = 0.0
	_banner_panel.offset_top = 14.0
	_banner_panel.offset_bottom = BAR_BOTTOM
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_banner_panel)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 16.0
	bar.offset_right = -16.0
	bar.offset_top = 14.0
	bar.custom_minimum_size = Vector2(0, 120)
	bar.add_theme_constant_override("separation", 24)
	add_child(bar)

	# --- Left: profile picture + username (a clickable row → profile dropdown) ---
	_profile_row = HBoxContainer.new()
	_profile_row.add_theme_constant_override("separation", 20)
	_profile_row.mouse_filter = Control.MOUSE_FILTER_STOP
	_profile_row.tooltip_text = "Profile options"
	_profile_row.gui_input.connect(_on_profile_row_input)
	# Hovering the row highlights the username and the avatar frame border in gold.
	_profile_row.mouse_entered.connect(_on_profile_row_hover.bind(true))
	_profile_row.mouse_exited.connect(_on_profile_row_hover.bind(false))
	bar.add_child(_profile_row)

	# Square avatar.
	_profile_pic_frame = PanelContainer.new()
	_profile_pic_frame.add_theme_stylebox_override("panel", _pic_frame_style(PIC_FRAME_BORDER))
	_profile_pic_frame.custom_minimum_size = Vector2(120, 120)
	_profile_pic_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_profile_pic_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_row.add_child(_profile_pic_frame)

	_profile_pic = TextureRect.new()
	_profile_pic.custom_minimum_size = Vector2(108, 108)
	# Square atlas (built by the shared resolver) into a square rect — STRETCH_SCALE, no distortion.
	_profile_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_pic_frame.add_child(_profile_pic)

	_profile_name_label = Label.new()
	_profile_name_label.add_theme_font_size_override("font_size", 60)
	_profile_name_label.add_theme_color_override("font_color", USERNAME_COLOR)
	# Thick black text border, matching the Shop button title's outline (see _make_shop_text, 12px).
	_profile_name_label.add_theme_constant_override("outline_size", 12)
	_profile_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_profile_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_profile_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_row.add_child(_profile_name_label)

	# --- Spacer pushes the Shop button to the right edge ---
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)

	# --- Right edge, left of the Shop button: the ">_" Dev Console button (black fill,
	# green border + text). Hidden unless the Mods submenu has toggled the dev console on. ---
	_dev_console_button = PanelContainer.new()
	_dev_console_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dev_console_button.tooltip_text = "Open the Dev Console"
	_dev_console_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_dev_console_button.add_theme_stylebox_override("panel", _dev_console_button_style(DEV_CONSOLE_GREEN))
	# A click opens the Dev Console; hovering lifts the border to the brighter green.
	_dev_console_button.gui_input.connect(_on_dev_console_button_input)
	_dev_console_button.mouse_entered.connect(_on_dev_console_hover.bind(true))
	_dev_console_button.mouse_exited.connect(_on_dev_console_hover.bind(false))
	bar.add_child(_dev_console_button)

	# The ">_" glyph reads in green with a black text border, at the full Shop title size.
	_dev_console_label = _make_shop_text(">_", SHOP_FONT_SIZE, DEV_CONSOLE_GREEN, Color.BLACK, 12)
	_dev_console_button.add_child(_dev_console_label)

	# SOUND button (white), between the ">_" console button and DECK. It opens the same global mixer
	# every other audio entry point opens (AudioSettingsPopup over AudioMgr) and shows at a glance
	# whether the game is silenced. Unlike ">_" it is ALWAYS visible — audio is a player setting, not
	# a dev tool. Its size is matched to the console button's in _match_sound_button_size().
	_sound_button = SoundButton.new()
	_sound_button.glyph_size = SHOP_FONT_SIZE
	# The mixer popup goes to the tree root (SoundButton's default) rather than to this bar, unlike
	# the bar's other overlays. Those are full-screen because the bar is; the popup is a modal that
	# must cover the window whatever the bar happens to be sized to, and the root is the one parent
	# that guarantees it.
	# Narrow side margins deliberately: the button's NATURAL width has to stay under the console
	# button's, or the minimum size set in _match_sound_button_size() would be the smaller of the two
	# and lose. The matched size supplies the width; these only keep the glyph off the border.
	_sound_button.margin_h = 8
	bar.add_child(_sound_button)
	_match_sound_button_size.call_deferred()

	# DECK button (exotic-rarity purple), left of SHOP — present on every bar. It opens the shared
	# deck builder on its Deck Builder tab (a roster, in the mini-games' roster mode). Hidden only
	# where it would be a no-op: the bars inside a card-tooling screen set shop_navigation_enabled
	# false (open_editor early-returns there), so we don't paint a dead button on them.
	_deck_button = PanelContainer.new()
	_deck_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_deck_button.tooltip_text = "Open the Deck Builder"
	_deck_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_deck_button.visible = show_deck_button and (shop_navigation_enabled or deck_button_action.is_valid())
	_deck_button.add_theme_stylebox_override("panel", _shop_button_style(DECK_PURPLE))
	_deck_button.gui_input.connect(_on_deck_button_input)
	_deck_button.mouse_entered.connect(_on_deck_hover.bind(true))
	_deck_button.mouse_exited.connect(_on_deck_hover.bind(false))
	bar.add_child(_deck_button)
	_deck_label = _make_shop_text("DECK", SHOP_FONT_SIZE, DECK_PURPLE, Color.BLACK, 12)
	_deck_button.add_child(_deck_label)

	# --- Right: the Shop button (black fill, gold border) — just the "SHOP" title now.
	# Opens the deck builder on its Shop tab. ---
	_shop_button = PanelContainer.new()
	_shop_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_shop_button.tooltip_text = "Open the Shop"
	_shop_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_shop_button.add_theme_stylebox_override("panel", _shop_button_style(HIGHLIGHT_GOLD))
	# A click opens the Shop; hovering lifts the border to the brighter gold.
	_shop_button.gui_input.connect(_on_shop_button_input)
	_shop_button.mouse_entered.connect(_on_shop_hover.bind(true))
	_shop_button.mouse_exited.connect(_on_shop_hover.bind(false))
	bar.add_child(_shop_button)

	# The SHOP title reads in gold with a black text border twice the normal thickness, at
	# the full label size.
	_shop_label = _make_shop_text("SHOP", SHOP_FONT_SIZE, HIGHLIGHT_GOLD, Color.BLACK, 12)
	_shop_button.add_child(_shop_label)

	# --- Transparent click-catcher over the banner's left region. Added after the bar HBox so it
	# sits ON TOP of the profile row, the picture, and the username: a click anywhere across the
	# banner (the tinted left 33%) opens the Player Profile, not just the picture/username. It draws
	# nothing, so the banner fill and the row underneath stay visible, and it forwards hover to the
	# row so the username/avatar still light up gold. ---
	_banner_click = Control.new()
	_banner_click.anchor_left = 0.0
	_banner_click.anchor_right = 0.33
	_banner_click.anchor_top = 0.0
	_banner_click.anchor_bottom = 0.0
	_banner_click.offset_left = 16.0
	_banner_click.offset_right = 0.0
	_banner_click.offset_top = 14.0
	_banner_click.offset_bottom = BAR_BOTTOM
	_banner_click.mouse_filter = Control.MOUSE_FILTER_STOP
	_banner_click.tooltip_text = "Profile options"
	_banner_click.gui_input.connect(_on_profile_row_input)
	_banner_click.mouse_entered.connect(_on_profile_row_hover.bind(true))
	_banner_click.mouse_exited.connect(_on_profile_row_hover.bind(false))
	add_child(_banner_click)

	# --- Center: the doubloon counter in its own gold-bordered grey panel, centered across the
	# bar independent of the profile-row / Shop-button widths. ---
	_build_doubloon_counter()

## Builds the doubloon counter: a gold coin to the LEFT of the count, both at the full SHOP text
## size, inside a grey-fill / gold-border panel matching the Shop button. The panel is centered
## across the whole bar via a mouse-transparent centering layer that sits above the bar but never
## intercepts clicks, so the menu underneath stays reachable on either side of the counter.
func _build_doubloon_counter() -> void:
	var center_layer: Control = Control.new()
	center_layer.anchor_left = 0.0
	center_layer.anchor_right = 1.0
	center_layer.anchor_top = 0.0
	center_layer.anchor_bottom = 0.0
	center_layer.offset_top = 14.0
	center_layer.offset_bottom = BAR_BOTTOM
	center_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center_layer)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_layer.add_child(center)

	# The counter panel reuses the Shop button's black-fill / gold-border styling, so the doubloon
	# count reads against the same solid background as every other chip on the bar.
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _shop_button_style(HIGHLIGHT_GOLD))
	center.add_child(panel)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	# A gold coin with a black border twice the normal thickness, sized to the full SHOP text
	# height and placed to the LEFT of the count.
	var coin: Panel = MenuStyle.make_coin(SHOP_FONT_SIZE, Color.BLACK, 2.0)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(coin)

	# Doubloon count: gold fill with a black outline twice the normal thickness, at the full
	# SHOP text size so it matches the Shop button's title weight.
	_doubloon_count_label = _make_shop_text("0", SHOP_FONT_SIZE, HIGHLIGHT_GOLD, Color.BLACK, 12)
	row.add_child(_doubloon_count_label)

func _refresh_top_bar() -> void:
	_refresh_doubloon_display()
	_refresh_profile_display()
	_refresh_banner()

func _on_doubloons_changed(_new_amount: int) -> void:
	_refresh_doubloon_display()

func _refresh_doubloon_display() -> void:
	if _doubloon_count_label != null:
		_doubloon_count_label.text = str(CurrencyMgr.get_doubloons_raw())

## An outlined label used for the Shop button's "SHOP" text and doubloon count. The fill
## and outline colours, font size, and outline thickness are passed in so the title (gold
## fill, white outline) and the doubloon count (gold fill, thicker black outline, smaller,
## bottom-anchored) can share one builder.
func _make_shop_text(text: String, font_size: int, font_color: Color, outline_color: Color, outline_size: int = 6) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", font_color)
	label.add_theme_constant_override("outline_size", outline_size)
	label.add_theme_color_override("font_outline_color", outline_color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

## Sizes the SOUND button to the ">_" Dev Console button, as asked for: the two are the bar's
## square-ish glyph buttons and reading as a matched pair is the point. Height is matched as well as
## width, or the pair would sit at two different heights whenever the console button's font metrics
## differ from a 48 px glyph plus margins.
##
## The size is TAKEN from the console button rather than hard-coded, so the pair stays matched if its
## glyph or font size changes. It is measured deferred because a Label reports no width until its
## font has resolved. Measuring works while the console button is hidden — visibility affects the
## parent container's layout, not a control's own minimum size.
func _match_sound_button_size() -> void:
	if _sound_button == null or _dev_console_button == null:
		return
	_sound_button.custom_minimum_size = _dev_console_button.get_combined_minimum_size()


## Black-filled, coloured-border stylebox for the SHOP / DECK buttons (border colour varies by
## state). Black rather than grey so the pair matches the SOUND and ">_" buttons beside them — every
## branded button on the bar now reads as the same black chip with its own accent border.
func _shop_button_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color.BLACK
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

## Black-filled, green-bordered stylebox for the ">_" Dev Console button (border colour
## varies by state). Matches the Shop button's shape, but black fill and a green border.
func _dev_console_button_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color.BLACK
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

## The avatar frame's stylebox, parameterised by border colour (grey at rest, gold on hover).
func _pic_frame_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.18, 1.0)
	style.border_color = border
	style.set_border_width_all(4)
	style.set_corner_radius_all(8)
	return style

## Highlights the username + avatar frame border in gold while the profile row is hovered.
func _on_profile_row_hover(hovering: bool) -> void:
	if _profile_name_label != null:
		_profile_name_label.add_theme_color_override(
			"font_color", HIGHLIGHT_GOLD if hovering else USERNAME_COLOR)
	if _profile_pic_frame != null:
		_profile_pic_frame.add_theme_stylebox_override(
			"panel", _pic_frame_style(HIGHLIGHT_GOLD if hovering else _pic_border_color()))

## Lifts the Shop button's panel border to its themed hover colour. The SHOP title keeps its
## themed fill in every state.
func _on_shop_hover(hovering: bool) -> void:
	if _shop_button == null or _shop_style == null:
		return
	var border: Color = _shop_style.border_hover_color if hovering else _shop_style.border_color
	_shop_button.add_theme_stylebox_override("panel", _branded_button_style(_shop_style, border))

## Lifts the dev-console button's panel border to the brighter green on hover. The ">_" stays
## green in every state.
func _on_dev_console_hover(hovering: bool) -> void:
	var color: Color = DEV_CONSOLE_GREEN_BRIGHT if hovering else DEV_CONSOLE_GREEN
	if _dev_console_button != null:
		_dev_console_button.add_theme_stylebox_override("panel", _dev_console_button_style(color))

## Lifts the DECK button's panel border to its themed hover colour. The "DECK" title keeps its
## themed fill in every state.
func _on_deck_hover(hovering: bool) -> void:
	if _deck_button == null or _deck_style == null:
		return
	var border: Color = _deck_style.border_hover_color if hovering else _deck_style.border_color
	_deck_button.add_theme_stylebox_override("panel", _branded_button_style(_deck_style, border))

## Opens the deck builder on its Deck Builder tab on a left click of the DECK button.
##
## The click sound is played by hand here. AudioMgr's global hook wires `pressed` on every
## BaseButton in the game, and this "button" is a branded PanelContainer + gui_input (so it can
## carry the outlined SHOP/DECK title and a themed border), which that hook never sees. Same in
## _on_shop_button_input — the two must stay in step or the pair sounds lopsided.
func _on_deck_button_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	AudioMgr.play_sfx(&"ui_click")
	# A host that can switch to its own deck view handles it in place; everyone else opens the
	# deck builder as a fresh overlay.
	if deck_button_action.is_valid():
		deck_button_action.call()
		return
	open_editor(EditorNavBar.View.DECK_BUILDER)

# ---------------------------------------------------------------------------
# Dev Console (">_" button — visibility gated by the Mods submenu toggle)
# ---------------------------------------------------------------------------

func _on_dev_console_visible_changed(_button_visible: bool) -> void:
	_update_dev_console_button_visibility()

## Shows the ">_" button only when this bar allows it AND the global DevTools toggle is on.
func _update_dev_console_button_visibility() -> void:
	if _dev_console_button != null:
		_dev_console_button.visible = show_dev_console_button and DevTools.is_button_visible()

## Opens the Dev Console on a left click of the ">_" button.
func _on_dev_console_button_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_dev_console()

## Opens the Dev Console as a full-screen overlay above the current menu (the same pattern
## the Shop button uses for the deck builder). Closing it returns to whatever screen was showing.
func _open_dev_console() -> void:
	if _dev_console_overlay != null:
		return
	var scene: PackedScene = load(DEV_CONSOLE_PATH)
	if scene == null:
		push_warning("ProfileBar: could not load dev_console.tscn")
		return
	var console: Control = scene.instantiate()
	# Tell the console which mini-game it is running under so it filters its cheats accordingly
	# (set before add_child so the console reads it in _ready).
	if console is DevConsoleController:
		(console as DevConsoleController).game_context = game_context
	add_child(console)
	_dev_console_overlay = console
	console.back_requested.connect(_close_dev_console)

func _close_dev_console() -> void:
	if _dev_console_overlay != null:
		_dev_console_overlay.queue_free()
		_dev_console_overlay = null

# ---------------------------------------------------------------------------
# Card tooling overlay (Shop / Deck Builder / Deck Editor / Card Editor)
#
# The Shop button opens the deck builder on its Shop tab; from there the shared EditorNavBar can
# request any of the four views. This ProfileBar is the host: it owns a single overlay and swaps
# it in place whenever a view's controller re-emits nav_requested. Shop, Deck Builder, and Deck
# Editor are three tabs of the one deck builder scene, so switching between them is an in-place tab
# swap that never reloads the ~10s card catalogue; only the Card Editor (its own scene) frees the
# current overlay and loads a new one.
# ---------------------------------------------------------------------------

## Opens the Shop on a left click of the Shop button. Clicks audibly for the reason spelled out
## on _on_deck_button_input: a PanelContainer is invisible to AudioMgr's global Button hook.
func _on_shop_button_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	AudioMgr.play_sfx(&"ui_click")
	# A host that can serve the shop itself handles it in place; everyone else opens the deck
	# builder on its Shop tab as a fresh overlay. Mirrors _on_deck_button_input exactly.
	if shop_button_action.is_valid():
		shop_button_action.call()
		return
	open_editor(EditorNavBar.View.SHOP)

## Opens one of the four card-tooling views as a full-screen overlay above the current menu,
## freeing whichever view is currently open first. Suppressed on the ProfileBar that lives inside
## one of these screens (shop_navigation_enabled = false) so the bar's own Shop button can't
## reopen the flow — navigation from within a view goes through the EditorNavBar, whose
## nav_requested reaches this host ProfileBar instead.
func open_editor(view: int, preselect_card_id: StringName = &"") -> void:
	if not shop_navigation_enabled:
		return
	if not _profile().has_profile():
		_show_first_run()
		return
	_close_editor()

	var path: String = _editor_scene_path(view)
	var scene: PackedScene = load(path)
	if scene == null:
		push_warning("ProfileBar: could not load %s" % path)
		return
	var screen: Control = scene.instantiate()
	# A hand-off may ask the card editor to open already focused on a specific card (set before
	# add_child() so the editor's _ready() consumes it).
	if screen is CardEditorController and preselect_card_id != &"":
		(screen as CardEditorController).preselect_card_id = preselect_card_id
	# The deck builder hosts the Shop, Deck Builder, and Deck Editor tabs — pick the tab to open on
	# (set before add_child() so the builder's _ready() opens on the right tab).
	if screen is DeckBuilderController:
		var builder: DeckBuilderController = screen as DeckBuilderController
		builder.start_tab = _view_to_builder_tab(view)
		# On a mini-game bar, run the builder in roster mode against this game's saved Icon roster.
		if roster_mode:
			builder.roster_mode = true
			builder.roster_get = roster_get
			builder.roster_set = roster_set
			builder.roster_limit = roster_limit
			builder.roster_title = roster_title
			builder.roster_seasons = roster_seasons
	add_child(screen)
	_editor_overlay = screen
	# The view's nav bar bubbles navigation up through the controller; BACK closes the whole flow.
	screen.nav_requested.connect(open_editor)
	screen.back_requested.connect(_close_editor)

## Maps an EditorNavBar view to the scene that hosts it. Shop, Deck Builder, and Deck Editor are
## all tabs of the one deck builder scene; only the Card Editor is a scene of its own.
func _editor_scene_path(view: int) -> String:
	match view:
		EditorNavBar.View.CARD_EDITOR:
			return CARD_EDITOR_PATH
		_:
			return DECK_BUILDER_PATH

## Maps an EditorNavBar view to the DeckBuilderController tab it opens on (Shop / Deck Builder /
## Deck Editor all live in that one scene).
func _view_to_builder_tab(view: int) -> int:
	match view:
		EditorNavBar.View.SHOP:
			return DeckBuilderController.Tab.SHOP
		EditorNavBar.View.DECK_EDITOR:
			return DeckBuilderController.Tab.DECK_EDITOR
		_:
			return DeckBuilderController.Tab.DECK_BUILDER

func _close_editor() -> void:
	if _editor_overlay != null:
		_editor_overlay.queue_free()
		_editor_overlay = null

func _refresh_profile_display() -> void:
	if _profile_name_label == null:
		return
	_profile_name_label.text = _profile().get_username() if _profile().has_profile() else "—"
	var pic_id: StringName = _profile().get_profile_picture()
	if pic_id != &"":
		# Resolve through ProfileMgr so both card pictures and achievement-photo pictures render.
		_profile_pic.texture = ArtFocus.make_atlas(_profile().get_picture_source_texture(pic_id), _profile().get_picture_focus(pic_id))
	else:
		_profile_pic.texture = null

func _on_profile_changed(_username: String) -> void:
	_refresh_top_bar()

func _on_profile_deleted() -> void:
	_refresh_top_bar()
	# Back to first-run so a fresh account can be created.
	_show_first_run()

func _on_profile_picture_changed(_card_id: StringName) -> void:
	_refresh_profile_display()

func _on_banner_changed(_banner_id: StringName) -> void:
	_refresh_banner()

## Repaints the banner panel from the active profile's selected banner, mirroring the Campaign
## bounty poster (tinted fill + thick tier-coloured border). Hidden until a profile exists.
func _refresh_banner() -> void:
	if _banner_panel == null:
		return
	if not _profile().has_profile():
		_banner_panel.visible = false
		return
	_banner_panel.visible = true
	# Fill is tinted from the banner's "color"; the frame uses its border colour (gold for the
	# premium Exotic/Tournament banners, otherwise the same colour) so the fill keeps its rarity tint.
	var fill: Color = _banner_color(_profile().get_banner()).darkened(0.7)
	var border: Color = _pic_border_color()
	_banner_panel.add_theme_stylebox_override("panel", MenuStyle.banner_stylebox(fill, border))
	# The avatar frame border inherits the banner's border colour, so the picture frame always matches
	# the banner frame. Hover still lifts it to gold (see _on_profile_row_hover).
	if _profile_pic_frame != null:
		_profile_pic_frame.add_theme_stylebox_override("panel", _pic_frame_style(border))

## The display colour for a banner id, looked up in ProfileMgr's banner roster (falls back to the
## bronze "common" colour if the id is somehow unknown).
func _banner_color(banner_id: StringName) -> Color:
	for banner: Dictionary in _profile().get_banners():
		if banner["id"] == banner_id:
			return banner["color"]
	return Color("#CD7F32")

## The avatar frame's rest-state border colour: the active banner's frame colour once a profile
## exists (gold for the premium banners), else the neutral grey used before first run. Hover
## overrides this with gold.
func _pic_border_color() -> Color:
	if not _profile().has_profile():
		return PIC_FRAME_BORDER
	return _profile().get_banner_border(_profile().get_banner())

# ---------------------------------------------------------------------------
# First-run prompt: username + starter deck
# ---------------------------------------------------------------------------

func _show_first_run() -> void:
	if _first_run_overlay != null:
		return

	# Full-screen overlay (not the small centered modal): the first-run prompt owns
	# the whole screen and its content scales to fill it.
	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_first_run_overlay = overlay

	# Opaque backdrop so nothing behind the prompt shows through.
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	# Margin frame insets the content from the screen edges at any resolution.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 56)
	overlay.add_child(margin)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	margin.add_child(content)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Welcome, Challenger", 56)
	content.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Create your profile. Your username saves your unlocked cards, " \
		+ "custom decks, custom cards, and doubloons."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 24)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	content.add_child(subtitle)

	var name_label: Label = Label.new()
	name_label.text = "Username"
	name_label.add_theme_font_size_override("font_size", 28)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	content.add_child(name_label)

	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Enter a username"
	name_edit.max_length = 24
	name_edit.add_theme_font_size_override("font_size", 28)
	content.add_child(name_edit)

	var deck_label: Label = Label.new()
	deck_label.text = "Choose your faction"
	deck_label.add_theme_font_size_override("font_size", 28)
	deck_label.add_theme_color_override("font_color", Color.WHITE)
	content.add_child(deck_label)

	# The faction grid takes all remaining vertical space; the buttons expand to fill it.
	var deck_grid: GridContainer = GridContainer.new()
	deck_grid.columns = 3
	deck_grid.add_theme_constant_override("h_separation", 16)
	deck_grid.add_theme_constant_override("v_separation", 16)
	deck_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(deck_grid)

	var status: Label = Label.new()
	status.add_theme_font_size_override("font_size", 22)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_color_override("font_color", Color("#CCAA33"))

	var confirm: Button = Button.new()
	confirm.text = "Start Playing"
	MenuStyle.style_menu_button(confirm, 30, 360, 64)
	confirm.disabled = true

	# One colored button per S25 guild; picking one seeds that guild's starter deck.
	var starter_guilds: Array[int] = _s25_guilds()
	var selected: Array[int] = [-1]
	var deck_buttons: Array[Button] = []
	for i: int in starter_guilds.size():
		var btn: Button = _build_faction_button(starter_guilds[i])
		var idx: int = i
		btn.pressed.connect(func() -> void:
			selected[0] = idx
			for j: int in deck_buttons.size():
				deck_buttons[j].button_pressed = (j == idx)
			confirm.disabled = name_edit.text.strip_edges().is_empty() or selected[0] < 0
		)
		deck_buttons.append(btn)
		deck_grid.add_child(btn)

	name_edit.text_changed.connect(func(_t: String) -> void:
		confirm.disabled = name_edit.text.strip_edges().is_empty() or selected[0] < 0
	)

	confirm.pressed.connect(func() -> void:
		var uname: String = name_edit.text.strip_edges()
		if uname.is_empty():
			status.text = "Enter a username first."
			return
		if selected[0] < 0:
			status.text = "Pick a faction."
			return
		_profile().create_profile(uname, _starter_deck_path(starter_guilds[selected[0]]))
		_close_first_run()
	)

	content.add_child(confirm)
	content.add_child(status)
	name_edit.grab_focus()

## Returns the six S25 guilds, in enum order, for the first-run faction picker.
func _s25_guilds() -> Array[int]:
	var guilds: Array[int] = []
	for guild: int in Constants.GUILD_SEASON_MAP:
		if Constants.GUILD_SEASON_MAP[guild] == Constants.Season.S25:
			guilds.append(guild)
	return guilds

## Resolves a guild enum to its starter deck path by naming convention
## (e.g. IMPERIAL_LEGION → s25_starter_decks/imperial_legion.tres).
func _starter_deck_path(guild: int) -> String:
	var key: String = Constants.GuildFaction.keys()[guild].to_lower()
	return "%s%s.tres" % [STARTER_DECK_DIR, key]

## Builds a toggle button for one guild — faction name only, painted in the guild's
## own palette. The selected (pressed) state shows the bright faction fill color.
func _build_faction_button(guild: int) -> Button:
	var btn: Button = Button.new()
	btn.toggle_mode = true
	btn.text = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
	btn.add_theme_font_size_override("font_size", 34)
	btn.clip_text = false
	btn.custom_minimum_size = Vector2(220, 96)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))

	btn.add_theme_stylebox_override("normal", _faction_stylebox(dark, alt))
	btn.add_theme_stylebox_override("hover", _faction_stylebox(fill.lerp(Color.BLACK, 0.4), alt))
	btn.add_theme_stylebox_override("pressed", _faction_stylebox(fill, Color.WHITE))
	btn.add_theme_stylebox_override("focus", _faction_stylebox(fill.lerp(Color.BLACK, 0.4), alt))
	btn.add_theme_color_override("font_color", alt)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	return btn

## A rounded faction-button stylebox: solid background, contrasting border.
func _faction_stylebox(bg: Color, border: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(8)
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	s.content_margin_left = 16
	s.content_margin_right = 16
	return s

func _close_first_run() -> void:
	if _first_run_overlay != null:
		_first_run_overlay.queue_free()
		_first_run_overlay = null


# ---------------------------------------------------------------------------
# Profile row → Player Profile screen
# ---------------------------------------------------------------------------

## Clicking the profile row (username + picture) opens the Player Profile screen. On first
## run (no profile yet) it shows the username/starter-deck prompt instead.
func _on_profile_row_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_player_profile()

## Opens the Player Profile screen as a full-screen overlay above the current menu (the same
## pattern the Shop button uses for the deck builder). Closing it returns to whatever screen
## was showing before. Suppressed on the ProfileBar that lives inside the Player Profile
## screen itself (navigation_enabled = false) so it can't recursively reopen.
func _open_player_profile() -> void:
	if not navigation_enabled:
		return
	if not _profile().has_profile():
		_show_first_run()
		return
	if _player_profile_overlay != null:
		return
	var scene: PackedScene = load(PLAYER_PROFILE_PATH)
	if scene == null:
		push_warning("ProfileBar: could not load player_profile.tscn")
		return
	var screen: Control = scene.instantiate()
	add_child(screen)
	_player_profile_overlay = screen
	screen.back_requested.connect(_close_player_profile)

func _close_player_profile() -> void:
	if _player_profile_overlay != null:
		_player_profile_overlay.queue_free()
		_player_profile_overlay = null

## Closes the topmost overlay this bar owns (player profile / dev console / shop+deck builder), so a
## host can route ESC here before its own back-navigation. Returns true if it closed one. Lets ESC
## dismiss the shop or deck builder in the mini-games instead of dropping the whole layer.
func handle_back() -> bool:
	if _player_profile_overlay != null:
		_close_player_profile()
		return true
	if _dev_console_overlay != null:
		_close_dev_console()
		return true
	if _editor_overlay != null:
		_close_editor()
		return true
	return false
