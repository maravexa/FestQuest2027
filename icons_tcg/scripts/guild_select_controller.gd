## Quick Play/Sandbox deck selection. Each seat owns an independent filtered catalogue.
## Selection keys and Random resolution remain separate from catalogue presentation.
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
const GUILD_COLUMN_COUNT: int = 4
var _pickers: Dictionary = {}
var _catalog_refresh_pending: bool = false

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
var _deck_portraits: Array[Dictionary] = []

var _start_btn: Button = null
var _warning_label: Label = null
var _match_rules: TCGMatchRules = null
var _rules_btn: Button = null
var _rules_dialog: TCGMatchSettingsDialog = null
var _player_selection_label: Label = null
var _ai_selection_label: Label = null

## Esc-to-back confirmation, driven from _unhandled_input.

var _prepared_entries: Array = []
var _catalog_revision := 0
var _snapshot_cards: Dictionary = {}

func _ready() -> void:
	var gate=preload("res://shared/ui/menu_readiness.gd").begin(self,back_requested.emit)
	await gate.painted()
	if not is_inside_tree() or is_queued_for_deletion():return
	MenuStyle.apply_black_background(self)
	_match_rules = TCGMatchRules.standard()
	await _prepare_picker_entries()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion(): return
	await _build_ui()
	if not is_inside_tree() or is_queued_for_deletion(): return
	DeckMgr.deck_profile_changed.connect(_on_deck_profile_changed)
	DeckMgr.deck_saved.connect(_on_deck_saved)
	for changed: Signal in [DevTools.button_visible_changed, DevTools.deck_editor_enabled_changed, DevTools.card_editor_enabled_changed]:
		changed.connect(func(_enabled: bool) -> void: _queue_catalog_refresh())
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
	gate.finish()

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
	frame.add_theme_constant_override("margin_left", 24)
	frame.add_theme_constant_override("margin_right", 24)
	frame.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	frame.add_theme_constant_override("margin_bottom", 24)
	add_child(frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var body_scroll := ScrollContainer.new()
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(body_scroll)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.add_child(column)

	# No screen heading here, deliberately: the two panels carry "YOUR DECK" / "OPPONENT DECK"
	# headings of their own, and a third title would only repeat them at the cost of the ~90px of
	# height the deck pictures want.

	# ── Two-panel split: player (left) / AI (right) ────────────────────────
	# Side by side rather than stacked, so each side owns a full-height half of the screen and its
	# guilds can stand in two columns instead of one squashed row.
	var pane_tabs := HBoxContainer.new()
	column.add_child(pane_tabs)
	var tab_buttons: Array[Button] = []
	for caption in ["Your deck", "Opponent"]:
		var tab := Button.new()
		tab.text = caption
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.custom_minimum_size.y = 56
		tab.add_theme_font_size_override("font_size", 18)
		pane_tabs.add_child(tab)
		tab_buttons.append(tab)
	var split_hbox := HBoxContainer.new()
	split_hbox.add_theme_constant_override("separation", 12)
	split_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(split_hbox)

	var player_panel := _build_selector_panel("YOUR DECK", true)
	player_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split_hbox.add_child(player_panel)

	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion(): return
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

	var btn_row := BoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(btn_row)

	_rules_btn = Button.new()
	_rules_btn.text = "MATCH RULES"
	_rules_btn.clip_text = true
	MenuStyle.style_menu_button(_rules_btn, 24, 150, 44)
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
	MenuStyle.style_menu_button(_start_btn, 28, 160, 44)
	MenuStyle.style_start_button(_start_btn)
	_start_btn.pressed.connect(_on_start_pressed)
	btn_row.add_child(_start_btn)

	# A responsive font size so the cap scales with the bar across resolutions instead of clipping.
	for action in [_start_btn, _rules_btn]:
		action.custom_minimum_size.y = 56
		action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action.add_theme_font_size_override("font_size", 18)
	var active_pane := [0]
	var adapt := func() -> void:
		if not is_instance_valid(frame):
			return
		var compact: bool = size.x < 840
		column.custom_minimum_size.y = 520 if compact else 400
		pane_tabs.visible = compact
		player_panel.visible = not compact or active_pane[0] == 0
		ai_panel.visible = not compact or active_pane[0] == 1
		for i in range(2):
			tab_buttons[i].set_pressed_no_signal(active_pane[0] == i)
		btn_row.vertical = size.x < 600
		selection_center.visible = not compact
		frame.add_theme_constant_override("margin_left", 16 if compact else 24)
		frame.add_theme_constant_override("margin_right", 16 if compact else 24)
	for i in range(2):
		tab_buttons[i].pressed.connect(func() -> void:
			active_pane[0] = i
			adapt.call())
	resized.connect(adapt)
	adapt.call_deferred()

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu, exactly
	# like the Campaign and Mods screens carry their own. Its red ✕ is this screen's back
	# control — see ExitButton.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.exit_action = func() -> void: back_requested.emit()
	profile_bar.editor_closed.connect(_queue_catalog_refresh)
	add_child(profile_bar)


func _make_selection_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.custom_minimum_size = Vector2(0, UITouch.button_height(44))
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

	var picker: VBoxContainer = preload("res://icons_tcg/ui/deck_picker_grid.gd").new()
	picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pickers[is_player] = picker
	_populate_picker(is_player, picker)
	picker.entry_picked.connect(func(entry: Dictionary) -> void:
		if is_player:
			_set_player_selection(str(entry["key"]))
		else:
			_set_ai_selection(str(entry["key"])))
	picker.tiles_rebuilt.connect(_register_picker_tiles.bind(is_player, picker))
	vbox.add_child(picker)
	var random_button: Button = _build_random_button(is_player, _random_key(Constants.Season.S25))
	picker.ready.connect(func() -> void: picker.footer.add_child(random_button))
	_register_button(_random_key(Constants.Season.S25), null, -1, random_button, is_player)

	return outer



# Both seats use one fresh catalogue snapshot. No player data survives a refresh.
var _authored_snapshot = preload("res://shared/ui/authored_deck_snapshot.gd").new()

func _prepare_picker_entries() -> void:
	_authored_snapshot.clear()
	_snapshot_cards.clear()
	for card: CardDefinition in CardDatabase.get_all_cards(): _snapshot_cards[card.id] = card
	var entries: Array = []
	for season: int in season_filter:
		if not BuildProfile.ships_season(season):
			continue
		var shipped: Array[Dictionary] = _shipped_decks_for_season(season)
		for i: int in shipped.size():
			var entry: Dictionary = shipped[i].duplicate()
			entry["key"] = "s%d:%d:%s" % [25 + season, i, entry["deck"].deck_name]
			entries.append(entry)
	var custom: Array[Dictionary] = _custom_deck_entries()
	for entry: Dictionary in custom:
		entry["key"] = "custom:%s:%s" % ["xl" if entry["deck"].card_ids.size() > 40 else "standard", entry["deck"].deck_name]
		entries.append(entry)
	var started := Time.get_ticks_usec()
	for entry: Dictionary in entries:
		var counts: Dictionary = {}
		var seasons: Array = []
		for id: StringName in entry["deck"].card_ids:
			var card: CardDefinition = _snapshot_cards.get(id)
			if card == null: continue
			counts[card.faction] = int(counts.get(card.faction, 0)) + 1
			if card.season not in seasons: seasons.append(card.season)
		# Match the picker's Imperial-first tie policy, distinct from seat identity.
		var group: int = Constants.GuildFaction.IMPERIAL_LEGION
		for guild: int in counts:
			if int(counts[guild]) > int(counts.get(group, 0)): group = guild
		entry["group_key"] = group
		entry["seasons"] = seasons
		if not await FrameWorkBudget.checkpoint(self, started): return
		started = Time.get_ticks_usec()
	_prepared_entries = entries
	_snapshot_cards.clear()

func _populate_picker(is_player: bool, picker: VBoxContainer) -> void:
	var decks: Dictionary = _player_decks if is_player else _ai_decks
	var guilds: Dictionary = _player_guilds if is_player else _ai_guilds
	decks.clear()
	guilds.clear()
	for entry: Dictionary in _prepared_entries:
		decks[str(entry["key"])] = entry["deck"]
		guilds[str(entry["key"])] = entry["guild"]
	picker.set_entries(_prepared_entries, true)

func _queue_catalog_refresh() -> void:
	_catalog_revision += 1
	if not _catalog_refresh_pending:
		_catalog_refresh_pending = true
		_refresh_picker_catalogs.call_deferred()

func _refresh_picker_catalogs() -> void:
	var gate = preload("res://shared/ui/menu_readiness.gd").begin(self, back_requested.emit)
	while true:
		var revision := _catalog_revision
		await _prepare_picker_entries()
		if not is_inside_tree() or is_queued_for_deletion(): return
		if revision == _catalog_revision: break
	_catalog_refresh_pending = false
	for is_player: bool in _pickers:
		_populate_picker(is_player, _pickers[is_player])
	if not _is_random_key(_player_selection) and not _player_decks.has(_player_selection):
		_set_player_selection(_first_available_deck_key(true))
	if not _is_random_key(_ai_selection) and not _ai_decks.has(_ai_selection):
		_set_ai_selection(_random_key(Constants.Season.S25))
	gate.finish()

func _register_picker_tiles(is_player: bool, picker: VBoxContainer) -> void:
	var buttons: Dictionary = _player_buttons if is_player else _ai_buttons
	for key: String in buttons.keys():
		if not _is_random_key(key):
			buttons.erase(key)
	_deck_portraits = _deck_portraits.filter(func(entry: Dictionary) -> bool:
		return bool(entry["player"]) != is_player and is_instance_valid(entry["picture"]))
	for tile: Button in picker._deck_tiles:
		var entry: Dictionary = tile.get_meta("entry")
		var deck: DeckDefinition = entry["deck"]
		var guild: int = entry["guild"]
		var key: String = str(entry["key"])
		_register_button(key, deck, guild, tile, is_player)
		var picture: TextureRect = tile.get_child(0)
		picker.set_picture_reference(picture,_picker_portrait_reference(deck,guild))
		_deck_portraits.append({"deck": deck, "guild": guild, "picture": picture, "key": key, "player": is_player})
	_refresh_button_states(buttons, _player_guilds if is_player else _ai_guilds,
		_player_selection if is_player else _ai_selection)


func _guilds_for_season(season: int) -> Array[int]:
	var guilds: Array[int] = []
	for guild: int in Constants.GuildFaction.values():
		if int(Constants.GUILD_SEASON_MAP.get(guild, -1)) == season:
			guilds.append(guild)
	return guilds


func _shipped_decks_for_season(season: int) -> Array[Dictionary]:
	var path: String = S25_EXOTIC_DECK_DIR if season == Constants.Season.S25 else S26_EXOTIC_DECK_DIR
	var entries: Array[Dictionary] = []
	for resource_path: String in ResourceLibrary.list_resource_paths(path, true):
		var deck: DeckDefinition = _authored_snapshot.get_deck(resource_path)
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
	var saved: Array[DeckDefinition] = SavedDeckPickerPopup.available_decks()
	saved.append_array(SavedDeckPickerPopup.available_decks(true))
	for deck: DeckDefinition in saved:
		if deck.card_ids.size() <= 40 and shipped_names.has(deck.deck_name):
			continue
		entries.append({"deck": deck, "guild": _deck_representative_guild(deck)})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String((a["deck"] as DeckDefinition).deck_name) < String((b["deck"] as DeckDefinition).deck_name))
	return entries


## Saved portrait choices take precedence on shipped and custom tiles. Without a preference,
## use the deck's derived profile, then the guild's established fallback for missing artwork.
func _deck_face_card_id(deck: DeckDefinition, guild: Constants.GuildFaction) -> StringName:
	if deck != null:
		var profile: StringName = DeckMgr.resolve_profile_card_id(deck)
		var saved: DeckDefinition = DeckMgr.get_deck(StringName(deck.deck_name))
		if profile != &"" and (profile == deck.profile_card_id or (saved != null and profile == saved.profile_card_id)):
			return profile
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
			var card: CardDefinition = _snapshot_cards.get(cid) if not _snapshot_cards.is_empty() else CardDatabase.get_card(cid)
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

	var picture: TextureRect = _build_deck_picture(_deck_face_card_id(deck, guild), dark)
	_deck_portraits.append({"deck": deck, "guild": guild, "picture": picture, "key": selection_key, "player": is_player})
	_dress_deck_button(btn, picture,
		_make_name_label(_deck_display_name(deck, guild), _deck_label_color(guild)))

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


## Random is a normal footer action, independent of the art grid's expanding layout.
func _build_random_button(is_player: bool, selection_key: String) -> Button:
	var btn := Button.new()
	btn.text = "RANDOM"
	btn.toggle_mode = true
	MenuStyle.style_menu_button(btn, 18, 110, 40)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.tooltip_text = "Choose a random deck when the match starts."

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
func _build_deck_picture(card_id: StringName, fallback_fill: Color) -> TextureRect:
	var art := TextureRect.new()
	art.texture = _portrait_texture(card_id, fallback_fill)
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return art

func _picker_portrait_reference(deck:DeckDefinition,guild:int)->Dictionary:
	var id:StringName=_deck_face_card_id(deck,guild)
	var reference:Dictionary=CardDatabase.get_card_artwork_reference(id) if id!=&"" else {}
	return reference if not reference.is_empty() else {"texture":DropdownBadgeFactory.color_swatch(Constants.GUILD_COLORS.get(guild,Color.GRAY))}

func _portrait_texture(card_id: StringName, fallback_fill: Color) -> Texture2D:
	var texture: Texture2D = CardDatabase.get_card_texture(card_id) if card_id != &"" else null
	return texture if texture != null else DropdownBadgeFactory.color_swatch(fallback_fill)

func _on_deck_profile_changed(deck_name: StringName, xl: bool) -> void:
	if xl:
		return
	_refresh_saved_portraits(deck_name)

func _on_deck_saved(deck: DeckDefinition) -> void:
	_queue_catalog_refresh()
	_refresh_saved_portraits(StringName(deck.deck_name))

func _refresh_saved_portraits(deck_name: StringName) -> void:
	for entry: Dictionary in _deck_portraits:
		var deck: DeckDefinition = entry.deck
		if StringName(deck.deck_name) != deck_name:
			continue
		if String(entry.key).begins_with("custom:"):
			var saved: DeckDefinition = DeckMgr.get_xl_deck(deck_name) if deck.card_ids.size() > 40 else DeckMgr.get_deck(deck_name)
			if saved != null:
				deck = saved
				entry.deck = saved
				var decks: Dictionary = _player_decks if entry.player else _ai_decks
				decks[entry.key] = saved
		var guild: int = entry.guild
		var picture: TextureRect = entry.picture
		if is_instance_valid(picture) and _pickers.has(bool(entry.player)):
			_pickers[bool(entry.player)].set_picture_reference(picture,_picker_portrait_reference(deck,guild))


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
static func _deck_label_color(guild: int) -> Color:
	return Color("#DC143C") if guild == Constants.GuildFaction.REDFANG_ARMADA else Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)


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
	if _pickers.has(true):
		_pickers[true].set_selection(value)
	_refresh_button_states(_player_buttons, _player_guilds, value)
	_update_selection_labels()


func _set_ai_selection(value: String) -> void:
	_ai_selection = value
	if _pickers.has(false):
		_pickers[false].set_selection(value)
	_refresh_button_states(_ai_buttons, _ai_guilds, value)
	_update_selection_labels()


func _refresh_button_states(buttons: Dictionary, guilds: Dictionary, selected: String) -> void:
	for key: String in buttons:
		var btn: Button = buttons[key]
		var is_selected: bool = key == selected
		if _is_random_key(key):
			btn.set_pressed_no_signal(is_selected)
			btn.modulate = Color.WHITE
			var wrapper: PanelContainer = btn.get_meta("selection_wrapper") as PanelContainer if btn.has_meta("selection_wrapper") else null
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
		_deck_label_color(guild))


## Selection brightens the portrait/frame while captions stay readable in both states.
func _apply_guild_selected(btn: Button, guild: Constants.GuildFaction) -> void:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	btn.add_theme_stylebox_override("normal", _guild_stylebox(fill.lerp(Color.BLACK, 0.3), Color.WHITE, 3))
	btn.modulate = Color.WHITE
	if btn.get_child_count() > 0 and btn.get_child(0) is CanvasItem:
		(btn.get_child(0) as CanvasItem).modulate = Color.WHITE


func _apply_guild_deselected(btn: Button, guild: Constants.GuildFaction) -> void:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color  = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	btn.add_theme_stylebox_override("normal", _guild_stylebox(dark, alt, 2))
	btn.modulate = Color.WHITE
	if btn.get_child_count() > 0 and btn.get_child(0) is CanvasItem:
		(btn.get_child(0) as CanvasItem).modulate = Color(0.65, 0.65, 0.65, 0.85)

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
	ai_personality.difficulty_tier = AIPersonality.tier_for_deck(opponent_deck)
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
		var card: CardDefinition = _snapshot_cards.get(cid) if not _snapshot_cards.is_empty() else CardDatabase.get_card(cid)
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
