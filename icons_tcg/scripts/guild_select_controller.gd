## DeckSelectController — pre-match deck selection screen for Quickplay and Sandbox.
## Shows one deck button per faction, organized by season, in two side-by-side panels: YOUR DECK on
## the left, OPPONENT DECK on the right. Inside a panel each season's guilds fill TWO columns (the
## six S25 guilds read as 3 + 3), and the last row keeps that grid: Random in the left column,
## the custom-deck dropdown in the right.
## Season visibility is driven by season_filter — set it BEFORE add_child() for correct results.
##
## Shares the Campaign/Mods design language: PanelContainer root with the black background,
## the 48/150/48/48 outer margin frame (top clears the ProfileBar), campaign-board-bordered content
## panels, a green START centred + red BACK bottom-right, and its own ProfileBar overlay. It carries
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
## Defaults to Season 25 alone — the only season a fresh profile has. Whatever a host sets here is
## still narrowed to the seasons the profile has actually unlocked (see _visible_seasons), so a
## broader filter can never surface a locked season's guilds.
var season_filter: Array = [Constants.Season.S25]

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

## Sentinel value meaning "pick a random guild at match start".
const RANDOM_GUILD: int = -1

## Sentinel value meaning "use the custom deck chosen from the dropdown".
const CUSTOM_DECK: int = -2

## Floor size of one deck button. The height is what matters: the picture fills the whole button, so
## a squat button is a hard letterbox crop of the 756×512 art. Both panels sit in a ScrollContainer,
## so a Sandbox filter showing all three seasons scrolls rather than crushing the buttons.
const DECK_BUTTON_MIN_SIZE: Vector2 = Vector2(56, 92)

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
const DECK_NAME_PREFIXES: Array[String] = ["S25 ", "S26 ", "S27 "]
const DECK_NAME_SUFFIX: String = " Starter"

## Currently selected guild (or RANDOM_GUILD / CUSTOM_DECK) for each side.
var _player_selection: int = RANDOM_GUILD
var _ai_selection: int = RANDOM_GUILD

## Custom deck chosen from the dropdown for each side (null when no custom deck is active).
var _player_custom_deck: DeckDefinition = null
var _ai_custom_deck: DeckDefinition = null

## Custom-deck dropdowns and the deck names backing them (parallel to dropdown items,
## index 0 being the "None" placeholder, so item N maps to names[N - 1]).
var _player_custom_dropdown: OptionButton = null
var _ai_custom_dropdown: OptionButton = null
var _player_custom_deck_names: Array[StringName] = []
var _ai_custom_deck_names: Array[StringName] = []

## All clickable buttons indexed by guild int value or RANDOM_GUILD.
var _player_buttons: Dictionary = {}
var _ai_buttons: Dictionary = {}

## Wrapper PanelContainers around the random buttons (used to draw selection border).
var _player_random_wrapper: PanelContainer = null
var _ai_random_wrapper: PanelContainer = null

## Every deck-button name strip on the screen, normalized in _ready() to one shared font size so
## "Imperial Legion" and "Random" read at the same scale instead of each fitting on its own.
var _name_labels: Array[Label] = []

## guild -> its starter DeckDefinition (or null when the guild has none), so building both panels
## resolves each guild's deck once instead of loading it per button and again per random roll.
var _starter_deck_cache: Dictionary = {}

## guild -> the card id whose art fronts its buttons when the deck itself runs no Exotic Icon (see
## _guild_exotic_icon). Resolved by a walk of the whole catalogue, so it is done once per guild
## rather than once per button — the player and AI panels each build a button for every guild.
var _guild_exotic_cache: Dictionary = {}

var _start_btn: Button = null
var _back_btn: Button = null
var _warning_label: Label = null

## Esc-to-back confirmation, driven from _unhandled_input.
var _back_prompt: BackPrompt = null

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	var first := _first_available_guild()
	_set_player_selection(first)
	_set_ai_selection(RANDOM_GUILD)

	# Seed keyboard/controller focus on the default-selected guild button so arrows / the D-pad
	# walk the selection grid (container layout supplies the focus neighbours) and Enter / pad-A
	# presses. START / BACK are reachable by arrowing down.
	if _player_buttons.has(first):
		(_player_buttons[first] as Button).grab_focus.call_deferred()

	# Normalize every deck button's name strip (both sides) to one responsive font size so the names
	# scale with the expanding buttons and stay uniform across the two panels. The names live in
	# child labels rather than Button.text now, so this is normalize_label_fonts, not the button
	# variant — the buttons themselves carry no text.
	MenuStyle.normalize_label_fonts(_name_labels, 20, 8)

## Esc / pad-B leaves deck select, behind a double-tap confirmation. Driven from this root node so
## any overlay opened above (the ProfileBar's profile / shop) gets the press first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Consumed before request(): confirming frees this screen, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	_back_prompt.request()

## Called by TCGMainController. season_filter must be set before add_child() for the UI
## to reflect the filter correctly; this method is kept for API compatibility but is
## a no-op once the node is in the tree.
func setup(p_season_filter: Array) -> void:
	season_filter = p_season_filter

## season_filter narrowed to the seasons the profile has unlocked — the list every guild row, the
## default selection, the random pick and the emitted match config all read. A host's filter is a
## CEILING, never a grant: a season the player hasn't reached stays out of Quickplay whatever the
## caller asks for. Never empty (StatsMgr falls back to S25).
func _visible_seasons() -> Array:
	return StatsMgr.filter_unlocked_seasons(season_filter)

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

	# ── Bottom row: warning + Start (green, centered) / Back (red, bottom-right) ──
	_warning_label = Label.new()
	_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning_label.add_theme_font_size_override("font_size", 14)
	_warning_label.add_theme_color_override("font_color", Color("#CCCC22"))
	_warning_label.visible = false
	column.add_child(_warning_label)

	# Action row: a left spacer and a right region of equal stretch keep START centered,
	# while BACK is packed to the far right of that right region (the Campaign back position).
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(btn_row)

	var left_spacer := Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(left_spacer)

	_start_btn = Button.new()
	_start_btn.text = "START MATCH"
	_start_btn.clip_text = true
	MenuStyle.style_menu_button(_start_btn, 28, 240, 52)
	MenuStyle.style_start_button(_start_btn)
	_start_btn.pressed.connect(_on_start_pressed)
	btn_row.add_child(_start_btn)

	var right_box := HBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_box.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_child(right_box)

	_back_btn = Button.new()
	_back_btn.text = "BACK"
	_back_btn.clip_text = true
	MenuStyle.style_menu_button(_back_btn, 22, 220, 50)
	MenuStyle.style_back_button(_back_btn)
	_back_btn.pressed.connect(func() -> void: back_requested.emit())
	right_box.add_child(_back_btn)

	# One responsive, shared font size for the two action buttons so their caps scale with the
	# bar across resolutions instead of clipping at a fixed size.
	MenuStyle.normalize_button_fonts([_start_btn, _back_btn], 30, 12)

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu, exactly
	# like the Campaign and Mods screens carry their own.
	add_child(ProfileBar.new())

	_back_prompt = BackPrompt.attach(self, "Leave deck select?",
		"Press Esc again to return to the main menu.",
		func() -> void: back_requested.emit())


## Builds one half of the screen (player deck or AI deck selector).
func _build_selector_panel(heading: String, is_player: bool) -> Control:
	var bg_color := Color(0.055, 0.055, 0.075) if is_player else Color(0.075, 0.055, 0.055)
	var outer := PanelContainer.new()
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Campaign-board framing (same dark border, width and radius as the bounty board panel),
	# over the side-tinted fill (bluish = you, reddish = opponent).
	var outer_style := StyleBoxFlat.new()
	outer_style.bg_color = bg_color
	outer_style.border_color = Color(0.35, 0.35, 0.4)
	outer_style.set_border_width_all(3)
	outer_style.set_corner_radius_all(10)
	outer.add_theme_stylebox_override("panel", outer_style)

	# The scroll guards against overflow when many seasons are shown at once (Sandbox); the
	# resized hook below keeps the content at least as tall as the viewport so — when it fits —
	# its rows stretch to fill the panel instead of clustering at the top, but it still grows
	# past the viewport and scrolls when the content genuinely doesn't fit.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)

	# A margin holds the content off the panel edges; the inner VBox fills it so its selection
	# rows can expand to span the panel rather than clustering at fixed sizes.
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(margin)
	scroll.resized.connect(func() -> void:
		margin.custom_minimum_size.y = scroll.size.y)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(vbox)

	# Section heading
	var heading_lbl := Label.new()
	heading_lbl.text = heading
	heading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading_lbl.add_theme_font_size_override("font_size", 18)
	heading_lbl.add_theme_constant_override("outline_size", 3)
	heading_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	var heading_color := Color(0.55, 0.75, 1.0) if is_player else Color(1.0, 0.65, 0.55)
	heading_lbl.add_theme_color_override("font_color", heading_color)
	heading_lbl.custom_minimum_size.y = 28
	vbox.add_child(heading_lbl)

	# Season rows (only seasons present in season_filter)
	var season_defs: Array = [
		[Constants.Season.S25, "Season 25"],
		[Constants.Season.S26, "Season 26"],
		[Constants.Season.S27, "Season 27"],
	]

	var visible_seasons: Array = _visible_seasons()
	for sd in season_defs:
		var season: int = sd[0]
		var season_label_text: String = sd[1]
		if season not in visible_seasons:
			continue

		var guilds_in_season: Array = []
		for guild in Constants.GuildFaction.values():
			if Constants.GUILD_SEASON_MAP.get(guild, -1) == season:
				guilds_in_season.append(guild)
		if guilds_in_season.is_empty():
			continue

		# Season divider
		var season_lbl := Label.new()
		season_lbl.text = "— %s —" % season_label_text
		season_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		season_lbl.add_theme_font_size_override("font_size", 10)
		season_lbl.add_theme_color_override("font_color", Color(0.45, 0.45, 0.45))
		vbox.add_child(season_lbl)

		# Guild buttons in GUILD_COLUMN_COUNT columns that split the panel evenly. The season's
		# guilds fill the columns left to right, each one top-to-bottom (six S25 guilds read as
		# 2 + 2 + 2, seven S26 as 3 + 2 + 2), so a column is a list in guild order rather than the
		# leftovers of a row. Every column expands on both axes, so the buttons grow with the panel
		# at any resolution.
		var columns := HBoxContainer.new()
		columns.add_theme_constant_override("separation", 8)
		columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vbox.add_child(columns)

		var cols: Array[VBoxContainer] = []
		for _c in GUILD_COLUMN_COUNT:
			cols.append(_make_guild_column(columns))

		var col_sizes: Array[int] = _column_sizes(guilds_in_season.size())
		# The columns stack col_sizes[0] buttons (the tallest column, since any remainder goes left)
		# but share the panel's spare height with the single-row Random below them, so they take that
		# many shares of it — otherwise one Random button would stretch as tall as a whole column.
		columns.size_flags_stretch_ratio = float(maxi(col_sizes[0], 1))

		var col_index: int = 0
		var placed_in_col: int = 0
		for guild_val: int in guilds_in_season:
			# Skips past any column the split left empty (a season with fewer guilds than columns).
			while col_index < GUILD_COLUMN_COUNT - 1 and placed_in_col >= col_sizes[col_index]:
				col_index += 1
				placed_in_col = 0

			var guild := guild_val as Constants.GuildFaction
			var btn := _build_guild_button(guild, is_player)
			cols[col_index].add_child(btn)
			placed_in_col += 1
			if is_player:
				_player_buttons[guild_val] = btn
			else:
				_ai_buttons[guild_val] = btn

	# Final row on the same column grid: Random in the first column, the custom-deck dropdown across
	# the remaining two. The dropdown takes the wider slot because it carries saved decks' full names
	# — Random only ever says "Random". (Give the dropdown stretch ratio 1.0 to make them equal and
	# leave the last column empty.)
	var last_row := HBoxContainer.new()
	last_row.add_theme_constant_override("separation", 8)
	last_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	last_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(last_row)

	var random_wrapper := PanelContainer.new()
	random_wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	random_wrapper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_wrapper_border(random_wrapper, false)
	last_row.add_child(random_wrapper)

	var random_btn := _build_random_button(is_player)
	random_wrapper.add_child(random_btn)

	if is_player:
		_player_buttons[RANDOM_GUILD] = random_btn
		_player_random_wrapper = random_wrapper
	else:
		_ai_buttons[RANDOM_GUILD] = random_btn
		_ai_random_wrapper = random_wrapper

	# ── Custom slot: load a player-built deck for this side ─────────────────
	_build_custom_section(last_row, is_player)

	return outer


## How many guilds each column takes for a season of `count` guilds: as even a split as divides,
## with any remainder handed to the leftmost columns (seven S26 guilds → 3 + 2 + 2).
func _column_sizes(count: int) -> Array[int]:
	var base: int = count / GUILD_COLUMN_COUNT
	var extra: int = count % GUILD_COLUMN_COUNT
	var sizes: Array[int] = []
	for c in GUILD_COLUMN_COUNT:
		sizes.append(base + (1 if c < extra else 0))
	return sizes


## One of a season's guild columns: an expanding VBox that takes an equal share of the panel's width
## and stacks its buttons down the panel.
func _make_guild_column(parent: HBoxContainer) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(col)
	return col


## Adds the saved-deck dropdown that occupies the right-hand column of a side's last row, beside
## Random. It carries no "— Custom —" divider of its own: the row is a grid slot like every button
## above it, and its own placeholder item says what it is.
func _build_custom_section(row: HBoxContainer, is_player: bool) -> void:
	var dropdown := ThemedDropdown.make(&"tcg_menu")
	# Fills its column on both axes, so it stands exactly as wide and as tall as the Random button
	# it sits next to rather than as a thin strip under the grid.
	dropdown.custom_minimum_size = Vector2(0, 40)
	dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dropdown.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dropdown.size_flags_stretch_ratio = float(maxi(GUILD_COLUMN_COUNT - 1, 1))
	dropdown.add_theme_font_size_override("font_size", 16)
	dropdown.alignment = HORIZONTAL_ALIGNMENT_CENTER

	var saved_decks: Array[DeckDefinition] = DeckMgr.get_all_decks()
	var names: Array[StringName] = []
	if saved_decks.is_empty():
		dropdown.add_item("(no saved decks)")
		dropdown.disabled = true
	else:
		# Item 0 is the "no custom deck" placeholder — worded as the slot's own label now that the
		# divider above it is gone. _on_custom_deck_selected still treats index 0 as None.
		dropdown.add_item("Custom Deck...")
		for deck: DeckDefinition in saved_decks:
			dropdown.add_item(deck.deck_name)
			names.append(StringName(deck.deck_name))

	var cap_player := is_player
	dropdown.item_selected.connect(func(index: int) -> void:
		_on_custom_deck_selected(index, cap_player))
	row.add_child(dropdown)

	if is_player:
		_player_custom_dropdown = dropdown
		_player_custom_deck_names = names
	else:
		_ai_custom_dropdown = dropdown
		_ai_custom_deck_names = names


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
func _build_guild_button(guild: Constants.GuildFaction, is_player: bool) -> Button:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color  = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))

	var btn := _make_deck_button()
	btn.add_theme_stylebox_override("normal",  _guild_stylebox(dark, alt, 2))
	btn.add_theme_stylebox_override("hover",   _guild_stylebox(fill.lerp(Color.BLACK, 0.5), alt, 2))
	btn.add_theme_stylebox_override("pressed", _guild_stylebox(fill.lerp(Color.BLACK, 0.3), alt, 2))

	var deck: DeckDefinition = _starter_deck_for(guild)

	_dress_deck_button(btn,
		_build_deck_picture(_deck_face_card_id(deck, guild), dark),
		_make_name_label(_deck_display_name(deck, guild), alt))

	var cap_guild := guild
	var cap_player := is_player
	btn.pressed.connect(func() -> void:
		if cap_player:
			_set_player_selection(cap_guild)
		else:
			_set_ai_selection(cap_guild)
	)
	return btn


## Returns the rainbow-gradient Random button — the same slim poster shape as a guild's, with two
## giant question marks standing in for the picture (there is no one deck to show a face for).
func _build_random_button(is_player: bool) -> Button:
	var btn := _make_deck_button()
	var style := _rainbow_stylebox()
	btn.add_theme_stylebox_override("normal",  style)
	btn.add_theme_stylebox_override("hover",   style)
	btn.add_theme_stylebox_override("pressed", style)

	# White over the band: the name no longer lands on the raw gradient — it sits on the same
	# translucent black strip every other button wears — so it takes the same ink they do.
	_dress_deck_button(btn, _build_question_marks(), _make_name_label("Random", Color.WHITE))

	var cap_player := is_player
	btn.pressed.connect(func() -> void:
		if cap_player:
			_set_player_selection(RANDOM_GUILD)
		else:
			_set_ai_selection(RANDOM_GUILD)
	)
	return btn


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
	label.add_theme_font_size_override("font_size", 13)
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

func _first_available_guild() -> int:
	var visible_seasons: Array = _visible_seasons()
	for guild in Constants.GuildFaction.values():
		if Constants.GUILD_SEASON_MAP.get(guild, -1) in visible_seasons:
			return guild
	return RANDOM_GUILD


func _set_player_selection(value: int) -> void:
	_player_selection = value
	# Selecting a guild/random clears any active custom deck and resets its dropdown.
	if value != CUSTOM_DECK:
		_player_custom_deck = null
		if _player_custom_dropdown and not _player_custom_dropdown.disabled \
				and _player_custom_dropdown.selected != 0:
			_player_custom_dropdown.select(0)
	_refresh_button_states(_player_buttons, _player_random_wrapper, value)


func _set_ai_selection(value: int) -> void:
	_ai_selection = value
	if value != CUSTOM_DECK:
		_ai_custom_deck = null
		if _ai_custom_dropdown and not _ai_custom_dropdown.disabled \
				and _ai_custom_dropdown.selected != 0:
			_ai_custom_dropdown.select(0)
	_refresh_button_states(_ai_buttons, _ai_random_wrapper, value)


## Handles a pick from a side's custom-deck dropdown. Index 0 ("None") reverts to the
## side's default guild selection; any other index activates that saved deck.
func _on_custom_deck_selected(index: int, is_player: bool) -> void:
	var names: Array[StringName] = _player_custom_deck_names if is_player else _ai_custom_deck_names
	if index <= 0 or index > names.size():
		if is_player:
			_set_player_selection(_first_available_guild())
		else:
			_set_ai_selection(RANDOM_GUILD)
		return

	var deck: DeckDefinition = DeckMgr.get_deck(names[index - 1])
	if deck == null:
		return
	if is_player:
		_player_custom_deck = deck
		_set_player_selection(CUSTOM_DECK)
	else:
		_ai_custom_deck = deck
		_set_ai_selection(CUSTOM_DECK)


func _refresh_button_states(
		buttons: Dictionary,
		random_wrapper: PanelContainer,
		selected: int) -> void:
	for key in buttons:
		var btn: Button = buttons[key]
		var is_selected: bool = (key == selected)

		if key == RANDOM_GUILD:
			btn.modulate = Color.WHITE if is_selected else Color(0.65, 0.65, 0.65, 0.75)
			if random_wrapper:
				_apply_wrapper_border(random_wrapper, is_selected)
		elif is_selected:
			_apply_guild_selected(btn, key as Constants.GuildFaction)
		else:
			_apply_guild_deselected(btn, key as Constants.GuildFaction)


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

	var player_guild: Constants.GuildFaction
	var player_deck: DeckDefinition
	if _player_selection == CUSTOM_DECK and _player_custom_deck != null:
		player_deck = _player_custom_deck
		player_guild = _deck_representative_guild(_player_custom_deck)
	else:
		if _player_selection == RANDOM_GUILD:
			player_guild = _pick_random_guild(null)
		else:
			player_guild = _player_selection as Constants.GuildFaction
		player_deck = _starter_deck_for(player_guild)

	var opponent_guild: Constants.GuildFaction
	var opponent_deck: DeckDefinition
	if _ai_selection == CUSTOM_DECK and _ai_custom_deck != null:
		opponent_deck = _ai_custom_deck
		opponent_guild = _deck_representative_guild(_ai_custom_deck)
	else:
		if _ai_selection == RANDOM_GUILD:
			opponent_guild = _pick_random_guild(player_guild)
		else:
			opponent_guild = _ai_selection as Constants.GuildFaction
		opponent_deck = _starter_deck_for(opponent_guild)

	if player_deck == null or opponent_deck == null:
		push_error("Missing starter deck — cannot start match")
		_warning_label.text = "Starter deck not found. Run convert_decks.gd to generate decks."
		_warning_label.visible = true
		return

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
	}
	start_match_requested.emit(config)


## Picks a random guild from those present in the visible seasons that have a starter deck.
## Excludes the guild passed as `exclude` (pass null to skip exclusion).
func _pick_random_guild(exclude: Variant) -> Constants.GuildFaction:
	var available: Array = []
	var visible_seasons: Array = _visible_seasons()
	for guild in Constants.GuildFaction.values():
		if Constants.GUILD_SEASON_MAP.get(guild, -1) not in visible_seasons:
			continue
		if guild == exclude:
			continue
		if _starter_deck_for(guild) != null:
			available.append(guild)
	if available.is_empty():
		return Constants.GuildFaction.IMPERIAL_LEGION
	return available[randi() % available.size()]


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


## A guild's starter deck, resolved once and remembered — including a null result, so a guild with
## no deck is not re-probed (and does not re-warn) on every button build and random roll. Building
## both panels now asks for every visible guild's deck to draw its name and picture, so the raw
## loader would otherwise run several times per guild per screen.
func _starter_deck_for(guild: Constants.GuildFaction) -> DeckDefinition:
	if not _starter_deck_cache.has(guild):
		_starter_deck_cache[guild] = _get_starter_deck(guild)
	return _starter_deck_cache[guild] as DeckDefinition


func _get_starter_deck(guild: Constants.GuildFaction) -> DeckDefinition:
	var guild_name: String = Constants.GuildFaction.keys()[guild].to_lower()
	# S25 guilds carry a faction-named deck in s25_starter_decks/ (e.g. bards_college.tres); S26
	# guilds keep their "<guild>_starter.tres" deck in s26_starter_decks/. Probe both layouts.
	var candidates: Array[String] = [
		"res://shared/data/decks/s25_starter_decks/%s.tres" % guild_name,
		"res://shared/data/decks/s26_starter_decks/%s_starter.tres" % guild_name,
	]
	for path: String in candidates:
		if ResourceLoader.exists(path):
			return load(path) as DeckDefinition

	# Fallback: scan both starter directories for any file matching the guild name. Routed through
	# ResourceLibrary so the scan also matches the `.tres.remap` names an exported build lists; the
	# guild-name test runs on the file name so a guild never matches a directory above it.
	for dir_path: String in ["res://shared/data/decks/s25_starter_decks/", "res://shared/data/decks/s26_starter_decks/"]:
		for path: String in ResourceLibrary.list_resource_paths(dir_path):
			if guild_name in path.get_file():
				return load(path) as DeckDefinition

	push_warning("No starter deck found for guild: %s" % guild_name)
	return null
