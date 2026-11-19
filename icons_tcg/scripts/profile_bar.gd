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

var _currency_overlay: Control
signal editor_closed

## Emitted when either first-run creation or Profile Manager creation chooses the tutorial route.
## The owning Icons & Minions root performs navigation; the reusable bar never reaches sideways
## into its host's menu controller.
signal tutorial_requested

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier.
## ProfileMgr anchors an autoload cluster whose cyclic dependency makes its compile-time
## global identifier resolve non-deterministically as "Identifier not found" (see
## profile_manager.gd::_sibling for the full rationale). The /root/ lookup resolves at runtime.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## The deck builder scene the Shop button opens. It hosts three of the four EditorNavBar views as
## in-scene tabs — Shop, Deck Builder, and Deck Editor — so switching between them never reloads
## the card catalogue. The Card Editor is the only other view, and it lives in its own scene.
const DECK_BUILDER_PATH: String = "res://icons_tcg/scenes/deck_builder.tscn"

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
const DECK_PURPLE: Color = MenuStyle.DECK_PURPLE
## Profile picture frame border colour before a profile exists (gold on hover). Once a profile is
## active the frame border is inherited from the selected banner's colour (see _pic_border_color).
const PIC_FRAME_BORDER: Color = Color(0.5, 0.5, 0.6, 0.9)

## Grey used for the bar's bottom border, matching the other grey UI borders (menu
## buttons / modal panels).
const BAR_BORDER_COLOR: Color = Color(0.4, 0.4, 0.5, 0.9)

## Y extent of the bar (offset_top + custom height) — the bottom border rule is drawn
## across the full screen width at this height to underline the bar.
const BAR_BOTTOM: float = 112.0
const PORTRAIT_SIZE: float = 104.0

## Wide-header currency size. Action labels are bounded independently inside their buttons.
const SHOP_FONT_SIZE: int = 32

## Top-bar widgets (built in code).
var _profile_row: HBoxContainer = null
var _bar_row: HBoxContainer = null
var _compact_top: HBoxContainer = null
var _counter_panel: PanelContainer = null
var _counter_center: CenterContainer = null
var _counter_coin: Control = null
var _compact_header: bool = false
var _header_update_pending: bool = false
## The profile banner: a button-style frame (thick coloured border + tinted fill) that fills the
## left third of the wide bar, sitting behind the profile picture + username. Its colours come from the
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
var _dev_console_glyph: ConsoleGlyph = null
## The white SOUND button (between the ">_" console button and DECK). Opens the shared audio mixer
## popup; its glyph crosses out while the master channel is silenced. Always visible — unlike the
## console button it is a player control, not a dev tool.
var _sound_button: SoundButton = null
## The optional teal DECK button (left of the Shop button), shown only when show_deck_button is on.
var _deck_button: PanelContainer = null
## The red ✕ that leaves the screen — the bar's right-most chip, and THE unified back control (see
## ExitButton). Built only when `exit_action` is set, so a screen that has nowhere to go back to
## (the main menu) simply doesn't get one.
var _exit_button: ExitButton = null
## Host slot on the RIGHT of the bar, immediately left of the ">_" / SOUND / DECK / SHOP / ✕ chips —
## for a screen's own readout. Filled through add_right_widget(). Currently UNUSED: its one consumer
## was the Player Profile's achievement-progress line, which moved onto the Achievements tab's own
## filter row (ProfileAchievementsPanel). The slot is kept because it is the sanctioned way for a
## screen to put a readout on this bar — see add_right_widget() for why there is no left-hand twin.
var _right_slot: HBoxContainer = null
## Widgets handed to add_right_widget before _build_bar ran, flushed into the slot once it exists.
var _pending_right: Array[Control] = []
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

## What the red ✕ does. Set it BEFORE add_child() and the bar builds the button; leave it unset and
## no ✕ appears. This is the seam every screen's old bottom-bar BACK button now runs through — the
## action is unchanged (`back_requested.emit()` / `_on_back_pressed()`), only its home moved.
var exit_action: Callable = Callable()

## Whether the bar also wires Esc / pad-B to exit_action (ExitButton.attach_escape). On by
## default — this is what makes Esc work on every mini-game menu without each screen writing its
## own handler, hosted in the CyberGIRL or standalone alike (the CyberGIRL's own Esc hop then
## becomes a pure fallback: the closer consumes the press first). A screen whose OWN root handler
## does something richer than "leave" (the deck builder closes its floating preview first, the
## Player Profile offers Esc to the active tab) turns this off and keeps that handler.
var escape_enabled: bool = true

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
var roster_favorites: bool = false
var roster_seasons: Array = [Constants.Season.S25]
var roster_class_limits: Dictionary = {}
var roster_eligibility: Callable = Callable()
var roster_deck_library: Node = null

## Configures this bar for a mini-game's Icon roster: shows the DECK button and routes both SHOP and
## DECK through the shared deck builder in roster mode. Call before add_child() (the bar reads these
## in _ready()/_build_bar()).
func configure_roster(get_cb: Callable, set_cb: Callable, limit: int, title: String, seasons: Array,
		class_limits: Dictionary = {}, eligibility: Callable = Callable(), deck_library: Node = null) -> void:
	roster_mode = true
	roster_get = get_cb
	roster_set = set_cb
	roster_limit = limit
	roster_title = title
	roster_seasons = seasons
	roster_class_limits = class_limits.duplicate()
	roster_eligibility = eligibility
	roster_deck_library = deck_library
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
	add_to_group("menu_quit_owners")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A selected mod cosmetic must resolve on the core menu immediately after restart,
	# before the player has reopened the mod that originally registered its provider.
	if str(_profile().get_profile_picture()).begins_with("external:iconic_elements:") \
			or str(_profile().get_banner()).begins_with("iconic_element_"):
		# These persisted prefixes identify the optional owner even when this bar belongs to TD or
		# another host game. The compatibility facade resolves that provider independently of chrome.
		TCGModContext.ensure_elements_profile_cosmetics()
	_build_bar()

	CurrencyMgr.doubloons_changed.connect(_on_doubloons_changed)
	CurrencyMgr.currency_changed.connect(_on_custom_currency_changed)
	_profile().profile_created.connect(_on_profile_changed)
	_profile().profile_deleted.connect(_on_profile_deleted)
	_profile().profile_switched.connect(_on_profile_switched)
	_profile().profile_picture_changed.connect(_on_profile_picture_changed)
	_profile().banner_changed.connect(_on_banner_changed)
	_profile().banner_text_style_changed.connect(_on_banner_text_style_changed)

	# The dev-console button mirrors the global DevTools toggle (set from the Mods submenu),
	# so flipping it there shows/hides the button on every live ProfileBar at once.
	DevTools.button_visible_changed.connect(_on_dev_console_visible_changed)
	_update_dev_console_button_visibility()

	_refresh_top_bar()

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()
	resized.connect(_queue_header_layout)
	_queue_header_layout()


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
	_queue_header_layout()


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
		label.add_theme_constant_override("outline_size", mini(style.outline_width, 3))
		label.add_theme_font_size_override("font_size", mini(style.font_size, 32) if style.font_size > 0 else 32)


## A branded-button stylebox from a themed UITextStyle: the style's fill, border width and corner
## radius with the supplied border colour (so the rest and hover states share one builder). Content
## margins leave room for the title inside the wider labelled action.
func _branded_button_style(style: UITextStyle, border: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = style.fill_color
	s.border_color = border
	s.set_border_width_all(style.border_width)
	s.set_corner_radius_all(style.corner_radius)
	s.content_margin_left = 2
	s.content_margin_right = 2
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	return s


## Shows the first-run profile prompt if no profile exists yet. Call this from the host
## screen's _ready() (only the main menu should drive first-run).
func check_first_run() -> void:
	if not _profile().has_profile():
		_show_first_run()

# ---------------------------------------------------------------------------
# Bar construction (profile left, currency center, actions right)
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
	_banner_panel.offset_left = 0.0
	_banner_panel.offset_right = 0.0
	_banner_panel.offset_top = 0.0
	_banner_panel.offset_bottom = BAR_BOTTOM
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_banner_panel)

	var bar: HBoxContainer = HBoxContainer.new()
	_bar_row = bar
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 0.0
	bar.offset_right = -16.0
	bar.offset_top = 0.0
	bar.custom_minimum_size = Vector2(0, BAR_BOTTOM)
	bar.add_theme_constant_override("separation", 24)
	add_child(bar)

	# --- Left: profile picture + username (a clickable row → profile dropdown) ---
	_profile_row = HBoxContainer.new()
	_profile_row.add_theme_constant_override("separation", 20)
	_profile_row.mouse_filter = Control.MOUSE_FILTER_STOP
	_profile_row.tooltip_text = "Profile options"
	_profile_row.gui_input.connect(_on_profile_row_input)
	# Keyboard/controller reachability for a PanelContainer-based button — see PanelButtonFocus.
	PanelButtonFocus.attach(_profile_row, _open_player_profile)
	# Hovering the row highlights the username and the avatar frame border in gold.
	_profile_row.mouse_entered.connect(_on_profile_row_hover.bind(true))
	_profile_row.mouse_exited.connect(_on_profile_row_hover.bind(false))
	bar.add_child(_profile_row)

	# Square avatar.
	_profile_pic_frame = PanelContainer.new()
	_profile_pic_frame.add_theme_stylebox_override("panel", _pic_frame_style(PIC_FRAME_BORDER))
	_profile_pic_frame.custom_minimum_size = Vector2.ONE * PORTRAIT_SIZE
	_profile_pic_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_profile_pic_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_row.add_child(_profile_pic_frame)

	_profile_pic = TextureRect.new()
	_profile_pic.custom_minimum_size = Vector2(96, 96)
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
	_profile_name_label.clip_text = true
	_profile_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_profile_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_row.add_child(_profile_name_label)

	# --- Spacer pushes the Shop button to the right edge ---
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)

	# Host widgets on the right, ahead of the chip cluster — a screen's own readout sits here rather
	# than in a bottom bar of its own. Empty on most screens.
	_right_slot = HBoxContainer.new()
	_right_slot.add_theme_constant_override("separation", 12)
	_right_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(_right_slot)

	# --- Right edge, left of the Shop button: the ">_" Dev Console button (black fill,
	# green border + text). Hidden unless the Mods submenu has toggled the dev console on. ---
	_dev_console_button = PanelContainer.new()
	_dev_console_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dev_console_button.tooltip_text = "Open the Dev Console"
	_dev_console_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_dev_console_button.add_theme_stylebox_override("panel", _dev_console_button_style(DEV_CONSOLE_GREEN))
	# A click opens the Dev Console; hovering lifts the border to the brighter green.
	_dev_console_button.gui_input.connect(_on_dev_console_button_input)
	PanelButtonFocus.attach(_dev_console_button, _open_dev_console)
	_dev_console_button.mouse_entered.connect(_on_dev_console_hover.bind(true))
	_dev_console_button.mouse_exited.connect(_on_dev_console_hover.bind(false))
	bar.add_child(_dev_console_button)

	# Draw the prompt across the chip instead of inheriting a font’s side bearings.
	_dev_console_glyph = ConsoleGlyph.new()
	_dev_console_button.add_child(_dev_console_glyph)

	# SOUND button (white), between the ">_" console button and DECK. It opens the same global mixer
	# every other audio entry point opens (AudioSettingsPopup over AudioMgr) and shows at a glance
	# whether the game is silenced. Unlike ">_" it is ALWAYS visible — audio is a player setting, not
	# a dev tool. Its size is unified with the whole chip cluster in _unify_chip_sizes().
	_sound_button = SoundButton.new()
	_sound_button.glyph_size = SHOP_FONT_SIZE
	# The mixer popup goes to the tree root (SoundButton's default) rather than to this bar, unlike
	# the bar's other overlays. Those are full-screen because the bar is; the popup is a modal that
	# must cover the window whatever the bar happens to be sized to, and the root is the one parent
	# that guarantees it.
	# Narrow side margins deliberately: the button's NATURAL width has to stay under the console
	# button's, or the minimum size set in _unify_chip_sizes() would be the smaller of the two
	# and lose. The matched size supplies the width; these only keep the glyph off the border.
	_sound_button.margin_h = 8
	bar.add_child(_sound_button)
	_unify_chip_sizes.call_deferred()

	# DECK button (exotic-rarity purple), left of SHOP — present on every bar. It opens the shared
	# deck builder on its Deck Builder tab (a roster, in the mini-games' roster mode). Hidden only
	# where it would be a no-op: the bars inside a card-tooling screen set shop_navigation_enabled
	# false (open_editor early-returns there), so we don't paint a dead button on them.
	_deck_button = PanelContainer.new()
	_deck_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_deck_button.tooltip_text = "Edit favorite fighters" if roster_favorites else "Open the Deck Builder"
	_deck_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_deck_button.visible = show_deck_button and (shop_navigation_enabled or deck_button_action.is_valid())
	_deck_button.add_theme_stylebox_override("panel", _shop_button_style(DECK_PURPLE))
	_deck_button.gui_input.connect(_on_deck_button_input)
	PanelButtonFocus.attach(_deck_button, activate_deck_button)
	_deck_button.mouse_entered.connect(_on_deck_hover.bind(true))
	_deck_button.mouse_exited.connect(_on_deck_hover.bind(false))
	bar.add_child(_deck_button)
	_deck_label = _make_shop_text("FAVORITES" if roster_favorites else "DECK", SHOP_FONT_SIZE, DECK_PURPLE, Color.BLACK, 12)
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
	PanelButtonFocus.attach(_shop_button, activate_shop_button)
	_shop_button.mouse_entered.connect(_on_shop_hover.bind(true))
	_shop_button.mouse_exited.connect(_on_shop_hover.bind(false))
	bar.add_child(_shop_button)

	# The SHOP title reads in gold with a black text border twice the normal thickness, at
	# the full label size.
	_shop_label = _make_shop_text("SHOP", SHOP_FONT_SIZE, HIGHLIGHT_GOLD, Color.BLACK, 12)
	_shop_button.add_child(_shop_label)

	# --- Right-most: the red ✕. It is the last child of the bar, so it lands flush against the
	# bar's 16 px right inset — the top-right corner of the screen. See ExitButton. ---
	if exit_action.is_valid():
		_exit_button = ExitButton.new()
		_exit_button.glyph_size = 48
		_exit_button.fill = Color.BLACK
		_exit_button.accent = ExitButton.EXIT_RED
		_exit_button.accent_hover = ExitButton.EXIT_RED_BRIGHT
		_exit_button.pressed.connect(func() -> void:
			if exit_action.is_valid():
				exit_action.call())
		bar.add_child(_exit_button)
		# The keyboard/pad half of the exit standard: Esc fires the same action as the ✕. The
		# closer sits in this bar's subtree, so anything opened later — a pushed sub-screen, a
		# popup, the bar's own overlays — is a later sibling of the bar and is offered the press
		# first; the closer only acts when nothing deeper consumed it.
		if escape_enabled:
			ExitButton.attach_escape(self, func() -> void:
				if exit_action.is_valid():
					exit_action.call())

	_flush_pending_widgets()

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
	_banner_click.offset_left = 0.0
	_banner_click.offset_right = 0.0
	_banner_click.offset_top = 0.0
	_banner_click.offset_bottom = BAR_BOTTOM
	_banner_click.mouse_filter = Control.MOUSE_FILTER_STOP
	_banner_click.tooltip_text = "Profile options"
	_banner_click.gui_input.connect(_on_profile_row_input)
	PanelButtonFocus.attach(_banner_click, _open_player_profile)
	_banner_click.mouse_entered.connect(_on_profile_row_hover.bind(true))
	_banner_click.mouse_exited.connect(_on_profile_row_hover.bind(false))
	add_child(_banner_click)

	# --- Center: the doubloon counter in its own gold-bordered grey panel, centered across the
	# bar independent of the profile-row / Shop-button widths. ---
	_build_doubloon_counter()
	_compact_top = HBoxContainer.new()
	_compact_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_compact_top.offset_left = 0
	_compact_top.offset_right = -16
	_compact_top.offset_top = 0
	_compact_top.offset_bottom = 56
	_compact_top.add_theme_constant_override("separation", 16)
	_compact_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compact_top.visible = false
	add_child(_compact_top)
	bar.sort_children.connect(_sync_banner_bounds)
	_compact_top.sort_children.connect(_sync_banner_bounds)

## Compact headers use two rows within the reserved height, retaining every action and
## its focusable control. Name clipping prevents long profile names from pushing actions away.
func _queue_header_layout() -> void:
	if _header_update_pending:
		return
	_header_update_pending = true
	_layout_header.call_deferred()


func _layout_header() -> void:
	_header_update_pending = false
	# A deferred resize may arrive after a host removes this overlay.
	if not is_inside_tree() or _compact_top == null:
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	var compact: bool = size.x < 1400.0
	_compact_header = compact
	var profile_parent: Node = _compact_top if compact else _bar_row
	if _profile_row.get_parent() != profile_parent:
		_profile_row.reparent(profile_parent, false)
		profile_parent.move_child(_profile_row, 0)
	var counter_parent: Node = _compact_top if compact else _counter_center
	if _counter_panel.get_parent() != counter_parent:
		_counter_panel.reparent(counter_parent, false)
	_compact_top.visible = compact
	_profile_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL if compact else Control.SIZE_FILL
	_profile_row.custom_minimum_size.x = 0.0 if compact else maxf(140.0, size.x * 0.33 - 16.0)
	_profile_row.add_theme_constant_override("separation", 12 if compact else 20)
	_profile_pic_frame.custom_minimum_size = Vector2.ONE * (48.0 if compact else PORTRAIT_SIZE)
	_profile_pic.custom_minimum_size = Vector2.ONE * (40.0 if compact else 96.0)
	ProfileBannerTextFormatter.apply_to(_profile_name_label, _profile().get_banner_text_style())
	_profile_name_label.add_theme_font_size_override("font_size", mini(28 if compact else 44, _profile_name_label.get_theme_font_size("font_size")))
	_profile_name_label.add_theme_constant_override("outline_size", 4)
	_profile_row.tooltip_text = _profile_name_label.text + " · Profile options"
	_bar_row.offset_top = 56.0 if compact else 0.0
	_bar_row.offset_bottom = BAR_BOTTOM
	_bar_row.custom_minimum_size.y = 56.0 if compact else BAR_BOTTOM
	_bar_row.add_theme_constant_override("separation", 8 if compact else 16)
	for pair: Array in [[_shop_button, _shop_label, _shop_style], [_deck_button, _deck_label, _deck_style]]:
		var button: PanelContainer = pair[0]
		var label: Label = pair[1]
		var style: UITextStyle = pair[2]
		_apply_branded_button(button, label, style)
		if compact:
			label.add_theme_font_size_override("font_size", mini(26, label.get_theme_font_size("font_size")))
			label.add_theme_constant_override("outline_size", 4)
		button.custom_minimum_size = Vector2.ZERO
	_dev_console_button.add_theme_stylebox_override("panel", _dev_console_button_style(DEV_CONSOLE_GREEN))
	_doubloon_count_label.add_theme_font_size_override("font_size", 28 if compact else 36)
	_doubloon_count_label.add_theme_constant_override("outline_size", 4)
	_counter_coin.custom_minimum_size = Vector2.ONE * (28.0 if compact else 36.0)
	_counter_panel.add_theme_stylebox_override("panel", _currency_style())
	_counter_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_unify_chip_sizes()
	_sync_banner_bounds.call_deferred()
	if is_instance_valid(focused) and is_ancestor_of(focused):
		focused.grab_focus()


func _sync_banner_bounds() -> void:
	if _banner_click == null or _profile_row == null:
		return
	var local_origin: Vector2 = get_global_transform().affine_inverse() * _profile_row.global_position
	var rect := Rect2(Vector2.ZERO, Vector2(local_origin.x + _profile_row.size.x, 56.0 if _compact_header else BAR_BOTTOM))
	for control: Control in [_banner_panel, _banner_click]:
		control.set_anchors_preset(Control.PRESET_TOP_LEFT)
		control.position = rect.position
		control.size = rect.size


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
	center_layer.offset_top = 0.0
	center_layer.offset_bottom = BAR_BOTTOM
	center_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center_layer)

	var center: CenterContainer = CenterContainer.new()
	_counter_center = center
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_layer.add_child(center)

	# The counter panel reuses the Shop button's black-fill / gold-border styling, so the doubloon
	# count reads against the same solid background as every other chip on the bar.
	var panel: PanelContainer = PanelContainer.new()
	_counter_panel = panel
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.gui_input.connect(_currency_input)
	panel.add_theme_stylebox_override("panel", _currency_style())
	center.add_child(panel)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	# A gold coin with a black border twice the normal thickness, sized to the full SHOP text
	# height and placed to the LEFT of the count.
	var coin: Control = preload("res://shared/ui/currency_symbol.gd").new()
	coin.custom_minimum_size = Vector2.ONE * SHOP_FONT_SIZE
	coin.configure({})
	_counter_coin = coin
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(coin)

	# Doubloon count: gold fill with a black outline twice the normal thickness, at the full
	# SHOP text size so it matches the Shop button's title weight.
	_doubloon_count_label = _make_shop_text("0", SHOP_FONT_SIZE, HIGHLIGHT_GOLD, Color.BLACK, 4)
	_doubloon_count_label.clip_text = false
	row.add_child(_doubloon_count_label)

func _refresh_top_bar() -> void:
	_refresh_doubloon_display()
	_refresh_profile_display()
	_refresh_banner()

func _on_doubloons_changed(_new_amount: int) -> void:
	_refresh_doubloon_display()

func _on_custom_currency_changed(_currency_id: String, _new_amount: int) -> void:
	_refresh_doubloon_display()

func _refresh_doubloon_display() -> void:
	if _doubloon_count_label != null:
		var info := preload("res://shared/util/game_currency.gd").for_context(game_context)
		_doubloon_count_label.text = str(CurrencyMgr.get_currency(info.currency_id))
		_counter_coin.configure({"name": info.currency_label, "icon_path": info.currency_icon, "symbol_overlay": info.get("symbol_overlay", "")})
		_counter_panel.tooltip_text = "%s — %s • Account history" % [info.currency_label, info.currency_id]
		_queue_header_layout()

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
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

## Currency and actions share one height; labelled actions have room for their full words.
func _unify_chip_sizes() -> void:
	var side: float = UITouch.min_target(56.0 if _compact_header else 76.0)
	for chip: Control in [_dev_console_button, _sound_button, _exit_button]:
		if chip != null:
			chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			chip.custom_minimum_size = Vector2.ONE * side
	for button: Control in [_shop_button, _deck_button]:
		var width_ratio := 2.4 if button == _deck_button and roster_favorites else 1.6
		button.custom_minimum_size = Vector2(roundf(side * width_ratio), side)
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_counter_panel.custom_minimum_size.y = side
	if _sound_button != null and _sound_button._icon != null:
		_sound_button._icon.custom_minimum_size = Vector2.ONE * (32.0 if _compact_header else 40.0)



## Black-filled, coloured-border stylebox for the SHOP / DECK buttons (border colour varies by
## state). Black rather than grey so the pair matches the SOUND and ">_" buttons beside them — every
## branded button on the bar now reads as the same black chip with its own accent border.
func _shop_button_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color.BLACK
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12 if _compact_header else 22
	style.content_margin_right = 12 if _compact_header else 22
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
	style.set_content_margin_all(10)
	return style

## Currency uses the Shop palette with tighter margins so the larger count still breathes inside
## the same-height chip without drifting away from its border.
func _currency_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = _shop_button_style(HIGHLIGHT_GOLD)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 4
	style.content_margin_bottom = 4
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
			"font_color", HIGHLIGHT_GOLD if hovering else _profile().get_banner_text_style()["font_color"])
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
	activate_deck_button()

## The DECK button's action, independent of what triggered it. Split out from the mouse handler so
## the keyboard path (PanelButtonFocus, on ui_accept) runs the same code rather than a copy of it.
func activate_deck_button() -> void:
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
func open_editors() -> void:
	if not DevTools.is_dev_tools_enabled(): return
	_open_dev_console()
	if is_instance_valid(_dev_console_overlay):
		_dev_console_overlay._change_page(DevConsoleController.PAGE_EDITORS)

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
		(console as DevConsoleController).game_context = TCGRulesetHost.active_provider(game_context).console_game(game_context)
		(console as DevConsoleController).editor_requested.connect(_on_dev_editor_requested)
	console.z_index = 100
	add_child(console)
	preload("res://shared/ui/overlay_host.gd").own(console)
	_dev_console_overlay = console
	console.back_requested.connect(_close_dev_console)

func _close_dev_console() -> void:
	if _dev_console_overlay != null:
		_dev_console_overlay.queue_free()
		_dev_console_overlay = null

## The Dev Console discovers editors, while this original bar remains their navigation owner. That
## preserves roster callbacks and the active mod context when the console hands off to card tooling.
func _on_dev_editor_requested(entry: Dictionary) -> void:
	if not DevTools.is_dev_tools_enabled(): return
	if not DevEditorRegistry.open(entry, self, self, game_context):
		push_warning("ProfileBar: could not open editor '%s'" % str(entry.get("id", "unknown")))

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
	activate_shop_button()

## Parks a host widget on the RIGHT of the bar, immediately left of the ">_" / SOUND / DECK / SHOP /
## ✕ chips — for a screen's own READOUT. Safe before the bar enters the tree: the slot is built in
## _build_bar, so anything handed over early is queued and re-parented once it exists.
##
## No screen calls this today (the Player Profile's progress line, which used to, now lives on the
## Achievements tab's filter row). It stays as the sanctioned place for a per-screen readout,
## because the alternative — a host reaching into the chip row itself — would break the bar's
## right-to-left chip ordering.
##
## There is deliberately no left-hand equivalent. The bar's left is IDENTITY — avatar, username,
## banner — and the whole width of it is the profile's click target; a host button parked there
## reads as part of the banner rather than as part of the screen. Screen-specific controls belong
## in that screen's own action row (the card-tooling screens' DECK EDITOR / CARD EDITOR chips lead
## the deck controls row and the card editor's top bar for exactly this reason).
func add_right_widget(widget: Control) -> void:
	if widget == null:
		return
	if _right_slot == null:
		_pending_right.append(widget)
		return
	if widget.get_parent() != null:
		widget.get_parent().remove_child(widget)
	_right_slot.add_child(widget)

## Moves anything handed to add_right_widget before the bar was built into the slot that now exists.
func _flush_pending_widgets() -> void:
	for widget: Control in _pending_right:
		add_right_widget(widget)
	_pending_right.clear()

## The SHOP button's action, independent of what triggered it — see activate_deck_button().
func activate_shop_button() -> void:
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
var _editor_warmup: RefCounted

## Called only by the core main menu after it is visible. One bounded likely-next resource.
func prewarm_editor() -> void:
	if ThreadedLoads.is_quitting(): return
	if not is_inside_tree() or roster_mode or not shop_navigation_enabled: return
	if TCGRulesetHost.active_provider(game_context) != TCGRulesetHost.core_provider(): return
	if DisplayServer.get_name() == "headless": await get_tree().process_frame
	else: await RenderingServer.frame_post_draw
	if not is_inside_tree() or is_queued_for_deletion(): return
	_editor_warmup = preload("res://shared/ui/menu_scene_warmup.gd").new()
	_editor_warmup.start(get_tree(), DECK_BUILDER_PATH)

func open_editor(view: int, preselect_card_id: StringName = &"") -> void:
	if ThreadedLoads.is_quitting(): return
	if not shop_navigation_enabled:
		return
	if not _profile().has_profile():
		_show_first_run()
		return
	_close_editor()
	var loading:=Control.new()
	loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);loading.z_index=100
	_editor_overlay=loading;add_child(loading)
	var gate=preload("res://shared/ui/menu_readiness.gd").begin(loading,_close_editor)
	await gate.painted()
	if not is_inside_tree() or not is_instance_valid(loading) or loading.is_queued_for_deletion() or _editor_overlay!=loading:return
	var provider := TCGRulesetHost.active_provider(game_context)
	if provider != TCGRulesetHost.core_provider() and not roster_mode:
		if not provider.ensure_entry(self, open_editor.bind(view, preselect_card_id)):
			_close_editor();return
		var elements: Control = provider.create_editor(view, preselect_card_id)
		if elements == null:_close_editor();return
		var contract_error := TCGRulesetProvider.screen_contract_error(elements)
		if not contract_error.is_empty():
			push_warning("Ruleset '%s' editor '%s' %s." % [provider.ruleset_id(), view, contract_error])
			TCGRulesetProvider.release_rejected_screen(elements)
			_close_editor()
			return
		loading.queue_free()
		elements.z_index = 100
		_editor_overlay = elements
		elements.closed.connect(_close_provider_editor.bind(elements.get_instance_id()), CONNECT_DEFERRED)
		add_child(elements)
		preload("res://shared/ui/overlay_host.gd").own(elements)
		return

	var path: String = _editor_scene_path(view)
	var scene: PackedScene
	if _editor_warmup != null and _editor_warmup.path == path:
		scene = await _editor_warmup.fetch()
	else:
		scene = await ThreadedLoads.load_async(get_tree(),path,"PackedScene")
	if not is_inside_tree() or not is_instance_valid(loading) or loading.is_queued_for_deletion() or _editor_overlay!=loading:return
	if scene == null:
		push_warning("ProfileBar: could not load %s" % path)
		_close_editor();return
	var screen: Control = scene.instantiate()
	# A hand-off may ask the card editor to open already focused on a specific card (set before
	# add_child() so the editor's _ready() consumes it).
	if "preselect_card_id" in screen and preselect_card_id != &"":
		screen.set("preselect_card_id", preselect_card_id)
	# The deck builder hosts the Shop, Deck Builder, and Deck Editor tabs — pick the tab to open on
	# (set before add_child() so the builder's _ready() opens on the right tab).
	if "start_tab" in screen:
		var builder: Variant = screen
		builder.start_tab = _view_to_builder_tab(view)
		builder.start_card_editor = view == EditorNavBar.View.CARD_EDITOR
		builder.preselect_editor_card_id = preselect_card_id
		builder.game_context = game_context
		# On a mini-game bar, run the builder in roster mode against this game's saved Icon roster.
		if roster_mode:
			builder.roster_mode = true
			builder.roster_get = roster_get
			builder.roster_set = roster_set
			builder.roster_limit = roster_limit
			builder.roster_title = roster_title
			builder.roster_favorites = roster_favorites
			builder.roster_seasons = roster_seasons
			builder.roster_class_limits = roster_class_limits.duplicate()
			builder.roster_eligibility = roster_eligibility
			builder.roster_deck_library = roster_deck_library
	screen.z_index = 100
	loading.queue_free()
	add_child(screen)
	preload("res://shared/ui/overlay_host.gd").own(screen)
	_editor_overlay = screen
	# The view's nav bar bubbles navigation up through the controller; BACK closes the whole flow.
	screen.nav_requested.connect(open_editor)
	screen.back_requested.connect(_close_editor)

## All editor shortcuts share the Shop/Deck host, including its embedded Card Editor.
func _editor_scene_path(_view: int) -> String:
	return DECK_BUILDER_PATH

## Maps an EditorNavBar view to the DeckBuilderController tab it opens on (Shop / Deck Builder /
## Deck Editor all live in that one scene).
func _view_to_builder_tab(view: int) -> int:
	# Resolve the authoring contract only after the user opens it, not while parsing every menu.
	var script: GDScript = load("res://icons_tcg/scripts/deck_builder_controller.gd")
	var tabs: Dictionary = script.get_script_constant_map()["Tab"]
	match view:
		EditorNavBar.View.SHOP, EditorNavBar.View.CARD_EDITOR:
			return int(tabs.SHOP)
		EditorNavBar.View.DECK_EDITOR:
			return int(tabs.DECK_EDITOR)
		_:
			return int(tabs.DECK_BUILDER)

func _cancel_navigation_for_quit() -> void:
	_close_editor()

func _close_provider_editor(screen_id: int) -> void:
	if is_instance_valid(_editor_overlay) and _editor_overlay.get_instance_id() == screen_id:
		_close_editor()

func _close_editor() -> void:
	if _editor_overlay != null:
		_editor_overlay.queue_free()
		_editor_overlay = null
		editor_closed.emit()

func _refresh_profile_display() -> void:
	if _profile_name_label == null:
		return
	_profile_name_label.text = _profile().get_username() if _profile().has_profile() else "—"
	_apply_banner_text_style()
	var pic_id: StringName = _profile().get_profile_picture()
	if pic_id != &"":
		# Resolve through ProfileMgr so both card pictures and achievement-photo pictures render.
		_profile_pic.texture = ArtFocus.make_atlas(_profile().get_picture_source_texture(pic_id), _profile().get_picture_focus(pic_id))
	else:
		_profile_pic.texture = null

func _on_profile_changed(_username: String) -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_close_first_run()
	_refresh_top_bar()

## A different profile is now active (Profile Manager → Switch, or an import). Everything on the bar
## is profile-derived — name, picture, banner, doubloons — so the whole thing repaints.
func _on_profile_switched(_profile_id: String, _username: String) -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_close_first_run()
	_refresh_top_bar()

func _on_profile_deleted() -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_refresh_top_bar()
	# The last profile is gone, so the game is back at first-run: prompt for a fresh account.
	# (Deleting a profile while others remain hands play to one of them and never reaches here.)
	_show_first_run()

func _on_profile_picture_changed(_card_id: StringName) -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_refresh_profile_display()

func _on_banner_changed(_banner_id: StringName) -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_refresh_banner()

func _on_banner_text_style_changed(_style: Dictionary) -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_apply_banner_text_style()

## Uses the same formatter as the Banner Text tab's live sample, so what the player edits is exactly
## what every profile bar renders.
func _apply_banner_text_style() -> void:
	if _profile_name_label != null:
		ProfileBannerTextFormatter.apply_to(_profile_name_label, _profile().get_banner_text_style())
		_queue_header_layout()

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
	var banner_style := MenuStyle.banner_stylebox(fill, border)
	banner_style.set_corner_radius_all(0)
	_banner_panel.add_theme_stylebox_override("panel", banner_style)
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
	# The shared creation prompt (also behind the Profile Manager's "New Profile"). Not cancellable
	# here: at first run there is no profile to fall back to.
	var overlay: Control = load("res://icons_tcg/ui/profile_creator_overlay.gd").new()
	overlay.allow_cancel = false
	overlay.created.connect(_on_first_run_created)
	overlay.z_index = 100
	add_child(overlay)
	preload("res://shared/ui/overlay_host.gd").own(overlay)
	_first_run_overlay = overlay

func _on_first_run_created(username: String, starter_deck_path: String, start_tutorial: bool) -> void:
	_profile().create_profile(username, starter_deck_path)
	_close_first_run()
	if start_tutorial:
		_route_tutorial_request()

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
	# The profile scene's initial page is deliberately lightweight. Swap it in during this input
	# turn instead of flashing an intermediate loading shell; catalogues and board rendering begin
	# only after the corresponding control is pressed.
	TCGModContext.ensure_elements_profile_cosmetics()
	var scene: PackedScene = load(PLAYER_PROFILE_PATH)
	if scene == null:
		push_warning("ProfileBar: could not load player_profile.tscn")
		return
	var screen: Control = scene.instantiate()
	# Hand the profile screen this bar's layer identity, so its Settings → About overlay names the
	# mini-game the player is actually in rather than always the card game.
	screen.game_context = game_context
	screen.z_index = 100
	add_child(screen)
	preload("res://shared/ui/overlay_host.gd").own(screen)
	_player_profile_overlay = screen
	screen.back_requested.connect(_close_player_profile)
	screen.tutorial_requested.connect(_on_profile_tutorial_requested)


func _on_profile_tutorial_requested() -> void:
	_close_player_profile()
	_route_tutorial_request()


## Every submenu owns its own ProfileBar, so a signal connection on only the title bar would miss a
## profile created from Campaign, Quickplay, or Multiplayer. Bubble the request for reusable hosts,
## then ask the nearest Icons & Minions root to perform the actual menu transition.
func _route_tutorial_request() -> void:
	tutorial_requested.emit()
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.has_method("show_tutorial_onboarding"):
			ancestor.call_deferred("show_tutorial_onboarding")
			return
		ancestor = ancestor.get_parent()

func _close_player_profile() -> void:
	if _player_profile_overlay != null:
		_player_profile_overlay.queue_free()
		_player_profile_overlay = null

## Closes the topmost overlay this bar owns (player profile / dev console / shop+deck builder), so a
## host can route ESC here before its own back-navigation. Returns true if it closed one. Lets ESC
## dismiss the shop or deck builder in the mini-games instead of dropping the whole layer.
func handle_back() -> bool:
	if is_instance_valid(_currency_overlay):
		_currency_overlay.queue_free(); _currency_overlay = null
		return true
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


## Lets host gestures defer to the bar's modal surfaces without dismissing them.
func has_open_overlay() -> bool:
	return is_instance_valid(_currency_overlay) or _first_run_overlay != null or _player_profile_overlay != null or _editor_overlay != null or _dev_console_overlay != null or (_sound_button != null and is_instance_valid(_sound_button._popup))


## A full-width terminal prompt, independent of font spacing or baseline metrics.
class ConsoleGlyph:
	extends Control

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var stroke: float = maxf(2.0, size.y * 0.065)
		draw_polyline(PackedVector2Array([size * Vector2(0.04, 0.18), size * Vector2(0.40, 0.45), size * Vector2(0.04, 0.72)]), ProfileBar.DEV_CONSOLE_GREEN, stroke, true)
		draw_line(size * Vector2(0.48, 0.78), size * Vector2(0.96, 0.78), ProfileBar.DEV_CONSOLE_GREEN, stroke, true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED: queue_redraw()

func _currency_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_currency_tracker(); accept_event()
func _open_currency_tracker() -> void:
	if is_instance_valid(_currency_overlay) or not _profile().has_profile(): return
	var screen: Control = preload("res://shared/ui/currency_accounts.gd").new()
	screen.configure(preload("res://shared/util/game_currency.gd").for_context(game_context))
	_currency_overlay = screen; screen.z_index = 130
	add_child(screen)
	preload("res://shared/ui/overlay_host.gd").own(screen)
	screen.closed.connect(func() -> void:
		if is_instance_valid(_currency_overlay): _currency_overlay.queue_free()
		_currency_overlay = null)
