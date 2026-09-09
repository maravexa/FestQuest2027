## DeckSelectController — pre-match deck selection screen for Quickplay and Sandbox.
## Shows shipped and profile decks in two side-by-side, independently scrollable panels. Each
## panel has S25/S26 tabs; switching tabs slides between their three-column deck grids.
## Season visibility is driven by season_filter — set it BEFORE add_child() for correct results.
##
## Shares the Campaign/Mods design language: PanelContainer root with the black background,
## the 48/150/48/48 outer margin frame (top clears the ProfileBar), campaign-board-bordered content
## panels, orange MATCH RULES at bottom-left + green START MATCH at bottom-right, and its own
## ProfileBar overlay. It carries
## NO screen heading of its own — the two panels are titled, and the height goes to the art instead.
##
## The deck buttons themselves are a SLIMMED campaign bounty poster: the deck's picture (the art of
## its profile card, the same face the campaign board previews) IS the button, edge to edge, with
## the deck's name on a translucent black band over the bottom of it — and nothing else. The
## poster's title band, reward lines and status bar are dropped: this screen shows a dozen-plus
## decks across two side-by-side panels, so every row of chrome would cost the art the height that
## makes a deck recognisable.
## Random keeps its rainbow gradient and puts two giant question marks where the picture goes.
class_name GuildSelectController
extends PanelContainer

signal start_match_requested(config: Dictionary)
signal back_requested

## Seasons to display. Set this property BEFORE add_child() so _build_ui() sees the correct value.
## Can also be set via setup(), but that is a no-op after _ready() has already run.
##
## Quickplay defaults to both shipped seasons as a playtest surface; Campaign owns progression gates.
var season_filter: Array = [Constants.Season.S25, Constants.Season.S26]

const S25_EXOTIC_DECK_DIR := "res://shared/data/decks/exotic/"
const S26_EXOTIC_DECK_DIR := "res://shared/data/decks/s26/exotic/"
const RANDOM_KEY := "__random__"

## The Icon whose art fronts each guild's deck button — hand-picked per guild rather than derived,
## so the face a guild is recognised by is a decision and not whatever the catalogue happens to list
## first. Every entry is one of that guild's Exotic Icons.
##
## A guild absent from this table (all seven S26 guilds, today) falls back to the derivation in
## _deck_face_card_id: the deck's own first Exotic Icon, then the guild's.
var GUILD_FACE_CARDS: Dictionary = {
	Constants.GuildFaction.IMPERIAL_LEGION:  &"il_empress_rachel",
	Constants.GuildFaction.MAGES_GUILD:      &"mg_arch_mage_mara",
	Constants.GuildFaction.TRASHFIGHTERS:    &"tf_recycler_julia",
	Constants.GuildFaction.BARDS_COLLEGE:    &"bc_dj_trebor",
	Constants.GuildFaction.GOURMET_GUILD:    &"gg_baker_julie",
	Constants.GuildFaction.SHADOW_LEGION:    &"sl_assassin_elite_jenna",
}

## Floor size of one square deck tile. Rows resize this upward from the panel's available width.
const DECK_BUTTON_MIN_SIZE: Vector2 = Vector2(120, 120)

## Columns of guild buttons inside one side's panel. Three, not two, because a button's shape is the
## panel's width divided by this and its height divided by the rows: at two columns a button was a
## ~2.5:1 letterbox that cropped most of the 3:2 card art away, and at three it lands near enough to
## the art's own shape that the crop is slight.
const GUILD_COLUMN_COUNT: int = 3

## Fixed height of the name band floating over the bottom of every picture, so the names on a row
## all sit on the same line however long the deck names are.
const NAME_BAND_HEIGHT: float = 20.0

## Fill of that band. Dark enough to carry light text over the brightest card art, sheer enough that
## the picture still reads through it.
const NAME_BAND_COLOR: Color = Color(0, 0, 0, 0.62)

## Inset between the button's edge and the picture filling it — just enough to leave the button's own
## guild border (and the white selection frame) visible around the art.
const CONTENT_INSET: int = 3

## Resource-name scaffolding the shipped starter decks carry, stripped for DISPLAY only (the .tres
## keeps its name). S25's decks are named for their guild alone ("Bards College") while S26's follow
## a "S26 <guild> Starter" pattern, so showing both verbatim would read inconsistently — and, because
## every name strip on the screen normalizes to ONE font size, the longest of them sets the size for
## all 40-odd buttons: unstripped, "S26 Crescent Academy Starter" pins the whole screen to 13px.
const DECK_NAME_PREFIXES: Array[String] = [
	"EXOTIC - ", "EXOTIC -- ", "S25 ", "S26 ", "S27 ",
]
const DECK_NAME_SUFFIX: String = " Starter"

## Selection is a unique tile key; the deck/guild live in parallel maps. Random is the one sentinel.
var _player_selection: String = RANDOM_KEY
var _ai_selection: String = RANDOM_KEY
var _player_decks: Dictionary = {}
var _ai_decks: Dictionary = {}
var _player_guilds: Dictionary = {}
var _ai_guilds: Dictionary = {}

## All clickable buttons indexed by their unique selection key or RANDOM_KEY.
var _player_buttons: Dictionary = {}
var _ai_buttons: Dictionary = {}

## Every deck-button name strip on the screen, normalized in _ready() to one shared font size so
## "Imperial Legion" and "Random" read at the same scale instead of each fitting on its own.
var _name_labels: Array[Label] = []

## guild -> the card id whose art fronts its buttons when the deck itself runs no Exotic Icon (see
## _guild_exotic_icon). Resolved by a walk of the whole catalogue, so it is done once per guild
## rather than once per button — the player and AI panels each build a button for every guild.
var _guild_exotic_cache: Dictionary = {}

var _start_btn: Button = null
var _warning_label: Label = null
var _match_rules: TCGMatchRules = null
var _rules_btn: Button = null
var _rules_dialog: TCGMatchSettingsDialog = null
var _player_selection_label: Label = null
var _ai_selection_label: Label = null
var _season_pages: Dictionary = {true: {}, false: {}}
var _season_tabs: Dictionary = {true: {}, false: {}}
var _active_panel_season: Dictionary = {
	true: Constants.Season.S25,
	false: Constants.Season.S25,
}

## Esc-to-back confirmation, driven from _unhandled_input.

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_match_rules = TCGMatchRules.standard()
	_build_ui()
	var first: String = _first_available_deck_key(true)
	_set_player_selection(first)
	_set_ai_selection(_random_key(Constants.Season.S25))

	# Seed keyboard/controller focus on the default-selected guild button so arrows / the D-pad
	# walk the selection grid (container layout supplies the focus neighbours) and Enter / pad-A
	# presses. START / BACK are reachable by arrowing down.
	if _player_buttons.has(first):
		(_player_buttons[first] as Button).grab_focus.call_deferred()

	# Normalize every deck button's name strip (both sides) to one responsive font size so the names
	# scale with the expanding buttons and stay uniform across the two panels. The names live in
	# child labels rather than Button.text now, so this is normalize_label_fonts, not the button
	# variant — the buttons themselves carry no text.
	MenuStyle.normalize_label_fonts(_name_labels, 20, 12)

## Esc / pad-B leaves deck select immediately. Driven from this root node so
## any overlay opened above (the ProfileBar's profile / shop) gets the press first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Consumed before leaving: backing out frees this screen, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	back_requested.emit()

## Called by TCGMainController. season_filter must be set before add_child() for the UI
## to reflect the filter correctly; this method is kept for API compatibility but is
## a no-op once the node is in the tree.
func setup(p_season_filter: Array) -> void:
	season_filter = p_season_filter

## Quickplay is the playtest surface for the shipped deck catalogue, so its tabs expose the seasons
## the host requested directly. Campaign progression remains gated elsewhere.
func _visible_seasons() -> Array:
	return season_filter.duplicate() if not season_filter.is_empty() \
		else [Constants.Season.S25, Constants.Season.S26]

# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	# Outer margins frame the screen; the top margin clears the ProfileBar overlay.
	# (Same 48/150/48/48 frame as the Campaign and Mods menus.)
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	frame.add_child(column)

	# No screen heading here, deliberately: the two panels carry "YOUR DECK" / "OPPONENT DECK"
	# headings of their own, and a third title would only repeat them at the cost of the ~90px of
	# height the deck pictures want.

	# ── Two-panel split: player (left) / AI (right) ────────────────────────
	# Side by side rather than stacked, so each side owns a full-height half of the screen and its
	# guilds can stand in two columns instead of one squashed row.
	var split_hbox := HBoxContainer.new()
	split_hbox.add_theme_constant_override("separation", 12)
	split_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(split_hbox)

	var player_panel := _build_selector_panel("YOUR DECK", true)
	player_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split_hbox.add_child(player_panel)

	var ai_panel := _build_selector_panel("OPPONENT DECK", false)
	ai_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ai_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split_hbox.add_child(ai_panel)

	# ── Bottom bar: orange rules left, both live selections centered, Start right. ──
	_warning_label = Label.new()
	_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning_label.add_theme_font_size_override("font_size", UITouch.font_px(14))
	_warning_label.add_theme_color_override("font_color", Color("#CCCC22"))
	_warning_label.visible = false
	column.add_child(_warning_label)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(btn_row)

	_rules_btn = Button.new()
	_rules_btn.text = "MATCH RULES"
	_rules_btn.clip_text = true
	MenuStyle.style_menu_button(_rules_btn, 24, 220, 52)
	MenuStyle.style_mod_button(_rules_btn)
	_rules_btn.pressed.connect(_open_match_rules)
	btn_row.add_child(_rules_btn)

	var selection_center := HBoxContainer.new()
	selection_center.alignment = BoxContainer.ALIGNMENT_CENTER
	selection_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection_center.add_theme_constant_override("separation", 24)
	btn_row.add_child(selection_center)
	_player_selection_label = _make_selection_label("YOU: —")
	_ai_selection_label = _make_selection_label("AI: RANDOM")
	selection_center.add_child(_player_selection_label)
	selection_center.add_child(_ai_selection_label)

	_start_btn = Button.new()
	_start_btn.text = "START MATCH"
	_start_btn.clip_text = true
	MenuStyle.style_menu_button(_start_btn, 28, 240, 52)
	MenuStyle.style_start_button(_start_btn)
	_start_btn.pressed.connect(_on_start_pressed)
	btn_row.add_child(_start_btn)

	# A responsive font size so the cap scales with the bar across resolutions instead of clipping.
	MenuStyle.normalize_button_fonts([_start_btn, _rules_btn], 30, 12)

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu, exactly
	# like the Campaign and Mods screens carry their own. Its red ✕ is this screen's back
	# control — see ExitButton.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.exit_action = func() -> void: back_requested.emit()
	add_child(profile_bar)


func _make_selection_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.custom_minimum_size = Vector2(150, UITouch.button_height(52))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	UITextStandard.attach(label, UITextStandard.Role.SUBTITLE,
		{"base_size": 20, "color": UITextStandard.COLOR_PRIMARY})
	return label



## Builds one half of the screen (player deck or AI deck selector).
func _build_selector_panel(heading: String, is_player: bool) -> Control:
	var bg_color := Color(0.055, 0.055, 0.075) if is_player else Color(0.075, 0.055, 0.055)
	var outer := PanelContainer.new()
	outer.clip_contents = true
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Campaign-board framing (same dark border, width and radius as the bounty board panel),
	# over the side-tinted fill (bluish = you, reddish = opponent).
	var outer_style := StyleBoxFlat.new()
	outer_style.bg_color = bg_color
	outer_style.border_color = Color(0.35, 0.35, 0.4)
	outer_style.set_border_width_all(3)
	outer_style.set_corner_radius_all(10)
	outer.add_theme_stylebox_override("panel", outer_style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(vbox)

	# Section heading
	var heading_lbl := Label.new()
	heading_lbl.text = heading
	heading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading_lbl.add_theme_font_size_override("font_size", UITouch.font_px(18))
	heading_lbl.add_theme_constant_override("outline_size", 3)
	heading_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	var heading_color := Color(0.55, 0.75, 1.0) if is_player else Color(1.0, 0.65, 0.55)
	heading_lbl.add_theme_color_override("font_color", heading_color)
	heading_lbl.custom_minimum_size.y = 28
	vbox.add_child(heading_lbl)

	# One shared subtitle bar becomes the two season tabs. Both remain visible so each panel can
	# slide independently between S25 and S26 without changing its footprint.
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(tabs)
	for season: int in [Constants.Season.S25, Constants.Season.S26]:
		var tab := Button.new()
		tab.text = "SEASON 25" if season == Constants.Season.S25 else "SEASON 26"
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.size_flags_stretch_ratio = 1.0
		MenuStyle.style_menu_button(tab, 18, 0, 44)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITextStandard.attach(tab, UITextStandard.Role.HEADER,
			{"base_size": 18, "keep_color": true})
		var cap_season: int = season
		var cap_player: bool = is_player
		tab.pressed.connect(func() -> void: _switch_panel_season(cap_player, cap_season, true))
		tabs.add_child(tab)
		(_season_tabs[is_player] as Dictionary)[season] = tab

	var page_view := Control.new()
	page_view.clip_contents = true
	page_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(page_view)
	for season: int in [Constants.Season.S25, Constants.Season.S26]:
		var page: ScrollContainer = _build_season_page(is_player, season)
		page_view.add_child(page)
		(_season_pages[is_player] as Dictionary)[season] = page
	page_view.resized.connect(func() -> void: _layout_season_pages(is_player, false))
	_switch_panel_season.call_deferred(is_player, Constants.Season.S25, false)

	return outer


func _build_season_page(is_player: bool, season: int) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)

	var shipped: Array[Dictionary] = _shipped_decks_for_season(season)
	if season == Constants.Season.S25:
		# Exactly one faction per row and three square Exotic decks per row, in enum faction order.
		for guild: int in _guilds_for_season(season):
			var faction_decks: Array[Dictionary] = []
			for entry: Dictionary in shipped:
				if int(entry["guild"]) == guild:
					faction_decks.append(entry)
			if not faction_decks.is_empty():
				content.add_child(_build_deck_grid(faction_decks, is_player, "s25"))
	else:
		# S26 currently ships one Exotic deck per faction; keep them in faction order in the same
		# three-column square grid so adding more decks does not require a layout change.
		content.add_child(_build_deck_grid(shipped, is_player, "s26"))

	# Random separates the 18-card S25 authored pool above from actual profile-created decks below.
	# S26 is its authored season grid only; profile decks are season-neutral and appear once.
	if season == Constants.Season.S25:
		var random_grid := GridContainer.new()
		random_grid.columns = GUILD_COLUMN_COUNT
		random_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		random_grid.add_theme_constant_override("h_separation", 8)
		content.add_child(random_grid)
		var random_wrapper := PanelContainer.new()
		_apply_wrapper_border(random_wrapper, false)
		var random_key: String = _random_key(season)
		var random_btn := _build_random_button(is_player, random_key)
		random_wrapper.add_child(random_btn)
		random_grid.add_child(random_wrapper)
		random_btn.set_meta("selection_wrapper", random_wrapper)
		_register_button(random_key, null, -1, random_btn, is_player)
		_square_grid_tiles(random_grid, [random_wrapper])

		var custom: Array[Dictionary] = _custom_deck_entries()
		if not custom.is_empty():
			var custom_label := Label.new()
			custom_label.text = "CUSTOM DECKS"
			UITextStandard.attach(custom_label, UITextStandard.Role.SECTION)
			content.add_child(custom_label)
			content.add_child(_build_deck_grid(custom, is_player, "custom"))
	return scroll


func _build_deck_grid(entries: Array[Dictionary], is_player: bool, key_namespace: String) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = GUILD_COLUMN_COUNT
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	var tiles: Array[Control] = []
	for i: int in range(entries.size()):
		var entry: Dictionary = entries[i]
		var deck: DeckDefinition = entry["deck"]
		var guild: int = int(entry["guild"])
		var key := "%s:%d:%s" % [key_namespace, i, deck.deck_name]
		var btn: Button = _build_deck_button(deck, guild as Constants.GuildFaction, is_player, key)
		grid.add_child(btn)
		tiles.append(btn)
	_square_grid_tiles(grid, tiles)
	return grid


func _square_grid_tiles(grid: GridContainer, tiles: Array[Control]) -> void:
	var resize: Callable = func() -> void:
		if not is_instance_valid(grid):
			return
		var side: float = maxf(DECK_BUTTON_MIN_SIZE.x,
			floorf((grid.size.x - 8.0 * float(GUILD_COLUMN_COUNT - 1)) / GUILD_COLUMN_COUNT))
		for tile: Control in tiles:
			if is_instance_valid(tile):
				tile.custom_minimum_size = Vector2(side, side)
	grid.resized.connect(resize)
	resize.call_deferred()


func _switch_panel_season(is_player: bool, season: int, animate: bool) -> void:
	_active_panel_season[is_player] = season
	var selection: String = _player_selection if is_player else _ai_selection
	var season_prefix: String = "s25:" if season == Constants.Season.S25 else "s26:"
	var is_shipped_from_other_tab: bool = (selection.begins_with("s25:") \
		or selection.begins_with("s26:")) and not selection.begins_with(season_prefix)
	if animate and (_is_random_key(selection) or is_shipped_from_other_tab):
		var first_on_tab: String = _first_deck_key_for_season(is_player, season)
		if is_player:
			_player_selection = first_on_tab
		else:
			_ai_selection = first_on_tab
	for key: int in (_season_tabs[is_player] as Dictionary):
		var tab: Button = (_season_tabs[is_player] as Dictionary)[key] as Button
		tab.button_pressed = key == season
		MenuStyle.style_tab_state(tab, key == season)
	_layout_season_pages(is_player, animate)
	_refresh_button_states(_player_buttons if is_player else _ai_buttons,
		_player_guilds if is_player else _ai_guilds,
		_player_selection if is_player else _ai_selection)
	_update_selection_labels()


func _layout_season_pages(is_player: bool, animate: bool) -> void:
	var pages: Dictionary = _season_pages[is_player]
	if pages.is_empty():
		return
	var active: int = int(_active_panel_season[is_player])
	var active_page: Control = pages.get(active)
	if active_page == null or active_page.get_parent() == null:
		return
	var width: float = active_page.get_parent().size.x
	for season: int in pages:
		var page: Control = pages[season]
		page.size = active_page.get_parent().size
		var target_x: float = 0.0 if season == active else (-width if season < active else width)
		if animate and is_inside_tree():
			create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT).tween_property(
				page, "position:x", target_x, 0.22)
		else:
			page.position.x = target_x


func _guilds_for_season(season: int) -> Array[int]:
	var guilds: Array[int] = []
	for guild: int in Constants.GuildFaction.values():
		if int(Constants.GUILD_SEASON_MAP.get(guild, -1)) == season:
			guilds.append(guild)
	return guilds


func _shipped_decks_for_season(season: int) -> Array[Dictionary]:
	var path: String = S25_EXOTIC_DECK_DIR if season == Constants.Season.S25 else S26_EXOTIC_DECK_DIR
	var entries: Array[Dictionary] = []
	for resource_path: String in ResourceLibrary.list_resource_paths(path):
		var deck: DeckDefinition = load(resource_path) as DeckDefinition
		if deck == null:
			continue
		entries.append({"deck": deck, "guild": _deck_representative_guild(deck)})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ag: int = int(a["guild"])
		var bg: int = int(b["guild"])
		return ag < bg if ag != bg else String((a["deck"] as DeckDefinition).deck_name) \
			< String((b["deck"] as DeckDefinition).deck_name))
	return entries


func _custom_deck_entries() -> Array[Dictionary]:
	var shipped_names: Dictionary = {}
	for season: int in [Constants.Season.S25, Constants.Season.S26]:
		for entry: Dictionary in _shipped_decks_for_season(season):
			shipped_names[String((entry["deck"] as DeckDefinition).deck_name)] = true
	var entries: Array[Dictionary] = []
	for deck: DeckDefinition in DeckMgr.get_all_decks():
		if shipped_names.has(deck.deck_name):
			continue
		entries.append({"deck": deck, "guild": _deck_representative_guild(deck)})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String((a["deck"] as DeckDefinition).deck_name) < String((b["deck"] as DeckDefinition).deck_name))
	return entries


## The card whose art fronts a deck's button. The guild's hand-picked face (GUILD_FACE_CARDS) wins;
## everything below it is the derivation for a guild that has no entry.
##
## That derivation is the deck's first EXOTIC Icon — a guild's headline face, rather than whichever
## lesser Icon happens to sit earliest in the list. The shipped starter decks are built out of
## commons through rares, though: not one of the six S25 starter decks runs an Exotic Icon, and only
## four of the seven S26 decks do — so a deck-only rule would leave most buttons showing the Rare
## Icon they always did. When the deck holds no exotic, this falls back to the GUILD's first Exotic
## Icon from the catalogue: a guild's exotics are its recognisable faces whether or not its starter
## list happens to include one. Only a guild with no exotic Icon at all falls through to the deck's
## own profile-card pick (first Icon, then first minion) — the campaign bounty poster's rule.
func _deck_face_card_id(deck: DeckDefinition, guild: Constants.GuildFaction) -> StringName:
	if deck != null:
		var profile: StringName = deck.get_profile_card_id(CardDatabase)
		if profile != &"" and CardDatabase.has_card_art(profile):
			return profile
	var pinned: StringName = GUILD_FACE_CARDS.get(guild, &"")
	if pinned != &"":
		# A pinned id that no longer resolves (a renamed or removed card) falls through to the
		# derivation rather than blanking the button, and says so once.
		if CardDatabase.get_card(pinned) != null:
			return pinned
		push_warning("GuildSelectController: pinned face card '%s' not in CardDatabase" % pinned)

	if deck != null:
		for cid: StringName in deck.card_ids:
			var card: CardDefinition = CardDatabase.get_card(cid)
			if card == null:
				continue
			if card.rarity == Constants.Rarity.EXOTIC and card.card_class == Constants.CardClass.ICON:
				return cid

	var guild_exotic: StringName = _guild_exotic_icon(guild)
	if guild_exotic != &"":
		return guild_exotic

	return deck.get_profile_card_id(CardDatabase) if deck != null else &""


## The guild's alphabetically-first Exotic Icon that has art, resolved once per guild. Sorting is
## what makes the pick reproducible: the catalogue's own order depends on whether the build scanned
## the card directory or read the export manifest, so "the first one the database lists" is not the
## same card twice.
##
## The ids are sorted AS STRINGS, deliberately. Godot compares two StringNames by their internal
## pointer, not their text, so sorting an Array[StringName] orders by allocation — this function
## returned mg_arch_mage_mara ahead of mg_alchemist_cadence before the conversion.
##
## Art-less exotics are skipped: one would paint the button a flat guild colour while an art-bearing
## exotic sat unused. has_card_art answers from the path memo without loading (or caching) an image.
func _guild_exotic_icon(guild: Constants.GuildFaction) -> StringName:
	if _guild_exotic_cache.has(guild):
		return _guild_exotic_cache[guild] as StringName

	var ids: Array[String] = []
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.faction != guild:
			continue
		if card.rarity != Constants.Rarity.EXOTIC or card.card_class != Constants.CardClass.ICON:
			continue
		if not CardDatabase.has_card_art(card.id):
			continue
		ids.append(String(card.id))
	ids.sort()

	var pick: StringName = StringName(ids[0]) if not ids.is_empty() else &""
	_guild_exotic_cache[guild] = pick
	return pick


## Returns a guild's deck button: that guild's starter deck picture filling a guild-bordered button,
## its name on the band across the bottom. The picture is the art of the deck's profile card — the
## same card the campaign board's bounty poster would show for it — so a deck is recognised by its
## face here and in the campaign alike. A guild with no starter deck (or a deck whose face has no
## art) falls back to a flat guild-coloured fill under the same name band, matching the board's
## graceful art fallback.
func _build_deck_button(deck: DeckDefinition, guild: Constants.GuildFaction,
		is_player: bool, selection_key: String) -> Button:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color  = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))

	var btn := _make_deck_button()
	btn.add_theme_stylebox_override("normal",  _guild_stylebox(dark, alt, 2))
	btn.add_theme_stylebox_override("hover",   _guild_stylebox(fill.lerp(Color.BLACK, 0.5), alt, 2))
	btn.add_theme_stylebox_override("pressed", _guild_stylebox(fill.lerp(Color.BLACK, 0.3), alt, 2))

	_dress_deck_button(btn,
		_build_deck_picture(_deck_face_card_id(deck, guild), dark),
		_make_name_label(_deck_display_name(deck, guild), alt))

	var cap_key: String = selection_key
	var cap_player: bool = is_player
	btn.pressed.connect(func() -> void:
		if cap_player:
			_set_player_selection(cap_key)
		else:
			_set_ai_selection(cap_key)
	)
	_register_button(selection_key, deck, guild, btn, is_player)
	return btn


func _register_button(key: String, deck: DeckDefinition, guild: int,
		button: Button, is_player: bool) -> void:
	var buttons: Dictionary = _player_buttons if is_player else _ai_buttons
	var decks: Dictionary = _player_decks if is_player else _ai_decks
	var guilds: Dictionary = _player_guilds if is_player else _ai_guilds
	buttons[key] = button
	if deck != null:
		decks[key] = deck
		guilds[key] = guild


## Returns the rainbow-gradient Random button — the same slim poster shape as a guild's, with two
## giant question marks standing in for the picture (there is no one deck to show a face for).
func _build_random_button(is_player: bool, selection_key: String) -> Button:
	var btn := _make_deck_button()
	var style := _rainbow_stylebox()
	btn.add_theme_stylebox_override("normal",  style)
	btn.add_theme_stylebox_override("hover",   style)
	btn.add_theme_stylebox_override("pressed", style)

	# White over the band: the name no longer lands on the raw gradient — it sits on the same
	# translucent black strip every other button wears — so it takes the same ink they do.
	_dress_deck_button(btn, _build_question_marks(), _make_name_label("Random", Color.WHITE))

	var cap_player := is_player
	var cap_key: String = selection_key
	btn.pressed.connect(func() -> void:
		if cap_player:
			_set_player_selection(cap_key)
		else:
			_set_ai_selection(cap_key)
	)
	return btn


func _random_key(season: int) -> String:
	return "%s:%d" % [RANDOM_KEY, season]


func _is_random_key(key: String) -> bool:
	return key.begins_with(RANDOM_KEY + ":")


## The bare deck button every selection button is built on: textless (its name is drawn by a child
## label so it can sit under the picture), elastic on both axes, and floored at a height that
## leaves the picture a usable band.
func _make_deck_button() -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.clip_text = true
	btn.custom_minimum_size = DECK_BUTTON_MIN_SIZE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return btn


## Dresses a deck button: the picture becomes the button's BACKGROUND and the name rides a
## translucent black band along its bottom edge.
##
## The picture spans the entire button — inset only enough to leave the guild border (and the white
## selection frame) showing — so KEEP_ASPECT_COVERED has the button's full height to work with and
## crops the 756×512 art as little as the button's shape allows. The old arrangement gave the
## picture only what a solid name strip left over, which on a wide button was a letterbox slot that
## threw away most of the card. The band takes that strip's job without taking its height: it floats
## over the bottom of the art, so the name stays readable across any card while the picture keeps
## every pixel.
##
## Both layers ignore the mouse, so the whole button remains one click target, and everything is
## clipped so neither a wide crop nor a long name can spill onto a neighbouring button.
func _dress_deck_button(btn: Button, picture: Control, name_label: Label) -> void:
	btn.clip_contents = true
	btn.add_child(_make_button_overlay(picture))

	# The band is bottom-aligned by a column whose only other child is a spacer that eats the
	# leftover height above it.
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 0)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(spacer)

	var band := PanelContainer.new()
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_style := StyleBoxFlat.new()
	band_style.bg_color = NAME_BAND_COLOR
	band_style.set_corner_radius_all(3)
	band_style.content_margin_left = 4
	band_style.content_margin_right = 4
	band_style.content_margin_top = 1
	band_style.content_margin_bottom = 1
	band.add_theme_stylebox_override("panel", band_style)
	band.add_child(name_label)
	stack.add_child(band)

	btn.add_child(_make_button_overlay(stack))


## One full-button layer holding `content`, inset by CONTENT_INSET, clipped, and transparent to the
## mouse. Both the picture and the name column ride one of these, so they share the same edges.
func _make_button_overlay(content: Control) -> MarginContainer:
	var overlay := MarginContainer.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		overlay.add_theme_constant_override(side, CONTENT_INSET)
	overlay.clip_contents = true
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(content)
	return overlay


## The deck's picture: the profile card's art, centre-cropped to the button it fills.
## KEEP_ASPECT_COVERED does the cropping, so the same 756×512 art reads as a portrait on a tall
## button and a banner on a wide one with no region math.
func _build_deck_picture(card_id: StringName, fallback_fill: Color) -> Control:
	var tex: Texture2D = CardDatabase.get_card_texture(card_id) if card_id != &"" else null
	if tex != null:
		var art := TextureRect.new()
		art.texture = tex
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.clip_contents = true
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return art

	var fallback := ColorRect.new()
	fallback.color = fallback_fill
	fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return fallback


## The Random button's picture stand-in: two question marks sized to the button they fill. The font
## is re-fitted on resize against BOTH axes — MenuStyle.autoscale_label fits width only, which on a
## short, wide button would pick a size taller than the button and clip.
func _build_question_marks() -> Control:
	var holder := Control.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var marks := Label.new()
	marks.text = "??"
	marks.set_anchors_preset(Control.PRESET_FULL_RECT)
	marks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marks.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	marks.clip_text = true
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marks.add_theme_color_override("font_color", Color.BLACK)
	marks.add_theme_constant_override("outline_size", 3)
	marks.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.35))
	marks.add_theme_font_size_override("font_size", 24)
	holder.add_child(marks)

	var fit: Callable = func() -> void:
		# Runs from `resized` and deferred, so the nodes may already be freed (GDScript hands a
		# freed capture back as null) — bail rather than touch them.
		if not is_instance_valid(holder) or not is_instance_valid(marks):
			return
		# The marks now fill the whole button, so the height they may use is what is left once the
		# name band has taken the bottom: 0.86 of that keeps the glyphs off the frame, and 0.44 of
		# the width is the per-glyph budget for the two of them side by side.
		var usable_height: float = holder.size.y - NAME_BAND_HEIGHT
		var target: int = maxi(10, int(minf(usable_height * 0.86, holder.size.x * 0.44)))
		if marks.get_theme_font_size("font_size") != target:
			marks.add_theme_font_size_override("font_size", target)
	holder.resized.connect(fit)
	fit.call_deferred()
	return holder


## The name a deck button wears: the deck's own name with the season/role scaffolding stripped (see
## DECK_NAME_PREFIXES), falling back to the guild's display name when the guild has no starter deck
## or the trim leaves nothing behind.
func _deck_display_name(deck: DeckDefinition, guild: Constants.GuildFaction) -> String:
	var fallback: String = String(Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown"))
	if deck == null:
		return fallback
	var deck_name: String = deck.deck_name.strip_edges()
	for prefix: String in DECK_NAME_PREFIXES:
		if deck_name.begins_with(prefix):
			deck_name = deck_name.substr(prefix.length())
			break
	if deck_name.ends_with(DECK_NAME_SUFFIX):
		deck_name = deck_name.left(deck_name.length() - DECK_NAME_SUFFIX.length())
	deck_name = deck_name.strip_edges()
	return deck_name if not deck_name.is_empty() else fallback


## One deck button's name: a fixed-height label filling the translucent band over the bottom of the
## picture. Registered in _name_labels so every button on the screen ends up at one shared font size
## (see _ready).
func _make_name_label(text: String, color: Color, outline: Color = Color(0, 0, 0, 0.85)) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.custom_minimum_size = Vector2(0, NAME_BAND_HEIGHT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 3)
	label.add_theme_color_override("font_outline_color", outline)
	label.add_theme_font_size_override("font_size", UITouch.font_px(13))
	_name_labels.append(label)
	return label

# ---------------------------------------------------------------------------
# Style helpers
# ---------------------------------------------------------------------------

func _guild_stylebox(bg: Color, border: Color, border_px: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_px)
	s.set_corner_radius_all(5)
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	s.content_margin_left = 10
	s.content_margin_right = 10
	return s


func _rainbow_stylebox() -> StyleBoxTexture:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.15, 0.30, 0.45, 0.60, 0.75, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 0.0, 0.0),      # Red
		Color(1.0, 0.5, 0.0),      # Orange
		Color(1.0, 1.0, 0.0),      # Yellow
		Color(0.0, 0.85, 0.0),     # Green
		Color(0.0, 0.8, 1.0),      # Cyan
		Color(0.1, 0.1, 1.0),      # Blue
		Color(0.6, 0.0, 1.0),      # Purple
	])

	var tex := GradientTexture1D.new()
	tex.gradient = gradient
	tex.width = 256

	var s := StyleBoxTexture.new()
	s.texture = tex
	return s


## Sets the wrapper PanelContainer to show or hide a white selection border.
func _apply_wrapper_border(wrapper: PanelContainer, selected: bool) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color.TRANSPARENT
	s.set_border_width_all(3)
	s.set_corner_radius_all(7)
	s.border_color = Color.WHITE if selected else Color.TRANSPARENT
	wrapper.add_theme_stylebox_override("panel", s)


# ---------------------------------------------------------------------------
# Selection state
# ---------------------------------------------------------------------------

func _first_available_deck_key(is_player: bool) -> String:
	return _first_deck_key_for_season(is_player, Constants.Season.S25)


func _first_deck_key_for_season(is_player: bool, season: int) -> String:
	var decks: Dictionary = _player_decks if is_player else _ai_decks
	var prefix: String = "s25:" if season == Constants.Season.S25 else "s26:"
	for key: String in decks:
		if key.begins_with(prefix):
			return key
	return _random_key(season)


func _set_player_selection(value: String) -> void:
	_player_selection = value
	_refresh_button_states(_player_buttons, _player_guilds, value)
	_update_selection_labels()


func _set_ai_selection(value: String) -> void:
	_ai_selection = value
	_refresh_button_states(_ai_buttons, _ai_guilds, value)
	_update_selection_labels()


func _refresh_button_states(buttons: Dictionary, guilds: Dictionary, selected: String) -> void:
	for key: String in buttons:
		var btn: Button = buttons[key]
		var is_selected: bool = key == selected
		if _is_random_key(key):
			btn.modulate = Color.WHITE if is_selected else Color(0.65, 0.65, 0.65, 0.75)
			var wrapper: PanelContainer = btn.get_meta("selection_wrapper", null) as PanelContainer
			if wrapper != null:
				_apply_wrapper_border(wrapper, is_selected)
		elif is_selected:
			_apply_guild_selected(btn, int(guilds.get(key, 0)) as Constants.GuildFaction)
		else:
			_apply_guild_deselected(btn, int(guilds.get(key, 0)) as Constants.GuildFaction)


func _update_selection_labels() -> void:
	_paint_selection_label(_player_selection_label, "YOU", _player_selection, true)
	_paint_selection_label(_ai_selection_label, "AI", _ai_selection, false)


func _paint_selection_label(label: Label, prefix: String, key: String, is_player: bool) -> void:
	if label == null:
		return
	if _is_random_key(key):
		label.text = "%s: RANDOM" % prefix
		label.add_theme_color_override("font_color", Color.WHITE)
		return
	var decks: Dictionary = _player_decks if is_player else _ai_decks
	var guilds: Dictionary = _player_guilds if is_player else _ai_guilds
	var deck: DeckDefinition = decks.get(key) as DeckDefinition
	label.text = "%s: %s" % [prefix, _deck_display_name(deck,
		int(guilds.get(key, 0)) as Constants.GuildFaction)]
	var guild: int = int(guilds.get(key, 0))
	label.add_theme_color_override("font_color",
		Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE))


## The selected guild lifts to a brighter fill inside a white frame at full opacity. The button's
## picture and name strip ride its `modulate`, so dimming the button dims its whole poster — which
## is why neither needs re-colouring per selection.
func _apply_guild_selected(btn: Button, guild: Constants.GuildFaction) -> void:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	btn.add_theme_stylebox_override("normal", _guild_stylebox(fill.lerp(Color.BLACK, 0.3), Color.WHITE, 3))
	btn.modulate = Color.WHITE


func _apply_guild_deselected(btn: Button, guild: Constants.GuildFaction) -> void:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color  = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	btn.add_theme_stylebox_override("normal", _guild_stylebox(dark, alt, 2))
	btn.modulate = Color(0.65, 0.65, 0.65, 0.75)

# ---------------------------------------------------------------------------
# Start match
# ---------------------------------------------------------------------------

func _on_start_pressed() -> void:
	_warning_label.visible = false

	var player_deck: DeckDefinition = _resolve_selection(_player_selection, true, null)
	var opponent_deck: DeckDefinition = _resolve_selection(_ai_selection, false, player_deck)

	if player_deck == null or opponent_deck == null:
		push_error("Missing starter deck — cannot start match")
		_warning_label.text = "Starter deck not found. Run convert_decks.gd to generate decks."
		_warning_label.visible = true
		return
	var player_guild: Constants.GuildFaction = _deck_representative_guild(player_deck)
	var opponent_guild: Constants.GuildFaction = _deck_representative_guild(opponent_deck)

	var ai_personality: AIPersonality = AIPersonality.new()
	var modes: Array = Constants.AIPersonalityMode.values()
	ai_personality.mode = modes[randi() % modes.size()]
	ai_personality.difficulty_tier = 2
	ai_personality.personality_id = &"quickplay_ai"

	var config: Dictionary = {
		"player_deck": player_deck,
		"opponent_deck": opponent_deck,
		"ai_personality": ai_personality,
		"player_guild": player_guild,
		"opponent_guild": opponent_guild,
		"season_filter": _visible_seasons(),
		"match_rules": _match_rules.to_dict(),
	}
	start_match_requested.emit(config)


func _open_match_rules() -> void:
	if _rules_dialog != null and is_instance_valid(_rules_dialog):
		return
	_rules_dialog = TCGMatchSettingsDialog.new()
	add_child(_rules_dialog)
	_rules_dialog.rules_applied.connect(func(edited: TCGMatchRules) -> void:
		_match_rules = edited
		_rules_dialog = null)
	_rules_dialog.canceled.connect(func() -> void:
		if _rules_dialog != null:
			_rules_dialog.queue_free()
		_rules_dialog = null)
	_rules_dialog.close_requested.connect(func() -> void:
		if _rules_dialog != null:
			_rules_dialog.queue_free()
		_rules_dialog = null)
	_rules_dialog.setup(_match_rules, DevTools.is_dev_tools_enabled() and BuildProfile.allow_save_to_core())


func _resolve_selection(key: String, is_player: bool,
		exclude: DeckDefinition) -> DeckDefinition:
	var decks: Dictionary = _player_decks if is_player else _ai_decks
	if not _is_random_key(key):
		return decks.get(key) as DeckDefinition
	var season: int = int(key.get_slice(":", 1))
	var available: Array[Dictionary] = _shipped_decks_for_season(season)
	if exclude != null and available.size() > 1:
		available = available.filter(func(entry: Dictionary) -> bool:
			return (entry["deck"] as DeckDefinition).deck_name != exclude.deck_name)
	return available.pick_random()["deck"] as DeckDefinition if not available.is_empty() else null


## Picks the guild that best represents a custom deck (its most common faction).
## Used to drive board theme and identity styling when a custom deck is selected.
func _deck_representative_guild(deck: DeckDefinition) -> Constants.GuildFaction:
	var counts: Dictionary = {}
	for cid: StringName in deck.card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card == null:
			continue
		counts[card.faction] = counts.get(card.faction, 0) + 1
	var best: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
	var best_count: int = -1
	for guild: int in counts:
		if counts[guild] > best_count:
			best_count = counts[guild]
			best = guild as Constants.GuildFaction
	return best
