## DeckSelectController — pre-match deck selection screen for Quickplay and Sandbox.
## Shows colored faction boxes organized by season row for both player and AI halves.
## Season visibility is driven by season_filter — set it BEFORE add_child() for correct results.
##
## Shares the Campaign/Mods design language: PanelContainer root with the black background,
## the 48/150/48/48 outer margin frame (top clears the ProfileBar), a large centred
## MenuStyle.style_heading title, campaign-board-bordered content panels, a green START
## centred + red BACK bottom-right, and its own ProfileBar overlay.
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

## Sentinel value meaning "pick a random guild at match start".
const RANDOM_GUILD: int = -1

## Sentinel value meaning "use the custom deck chosen from the dropdown".
const CUSTOM_DECK: int = -2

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

	# Normalize every guild/random button (both sides) to one responsive font size so the labels
	# scale up with the now-expanding buttons and stay uniform across the two panels.
	var deck_buttons: Array = []
	deck_buttons.append_array(_player_buttons.values())
	deck_buttons.append_array(_ai_buttons.values())
	MenuStyle.normalize_button_fonts(deck_buttons, 36, 10)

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

	# Large centred heading, matching the Campaign board's title treatment.
	var title_lbl := Label.new()
	MenuStyle.style_heading(title_lbl, "SELECT DECKS", 72)
	column.add_child(title_lbl)

	# ── Two-panel split: player (top) / AI (bottom) ────────────────────────
	var split_vbox := VBoxContainer.new()
	split_vbox.add_theme_constant_override("separation", 12)
	split_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(split_vbox)

	var player_panel := _build_selector_panel("YOUR DECK", true)
	player_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split_vbox.add_child(player_panel)

	var ai_panel := _build_selector_panel("OPPONENT DECK", false)
	ai_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split_vbox.add_child(ai_panel)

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

		# Guild buttons in a row that expands to span the panel; each button shares the width
		# evenly and grows with the panel so they fill the space at any resolution.
		var flow := HBoxContainer.new()
		flow.add_theme_constant_override("separation", 8)
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vbox.add_child(flow)

		for guild_val in guilds_in_season:
			var guild := guild_val as Constants.GuildFaction
			var btn := _build_guild_button(guild, is_player)
			flow.add_child(btn)
			if is_player:
				_player_buttons[guild_val] = btn
			else:
				_ai_buttons[guild_val] = btn

	# Random option — a full-width button row that expands like the guild rows.
	var random_row := HBoxContainer.new()
	random_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	random_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(random_row)

	var random_wrapper := PanelContainer.new()
	random_wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	random_wrapper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_wrapper_border(random_wrapper, false)
	random_row.add_child(random_wrapper)

	var random_btn := _build_random_button(is_player)
	random_wrapper.add_child(random_btn)

	if is_player:
		_player_buttons[RANDOM_GUILD] = random_btn
		_player_random_wrapper = random_wrapper
	else:
		_ai_buttons[RANDOM_GUILD] = random_btn
		_ai_random_wrapper = random_wrapper

	# ── Custom section: load a player-built deck for this side ──────────────
	_build_custom_section(vbox, is_player)

	return outer


## Adds the "Custom" season-style section with a saved-deck dropdown for one side.
func _build_custom_section(vbox: VBoxContainer, is_player: bool) -> void:
	var custom_lbl := Label.new()
	custom_lbl.text = "— Custom —"
	custom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	custom_lbl.add_theme_font_size_override("font_size", 10)
	custom_lbl.add_theme_color_override("font_color", Color(0.45, 0.45, 0.45))
	vbox.add_child(custom_lbl)

	var dropdown := ThemedDropdown.make(&"tcg_menu")
	# Span the panel width and use a comfortable fixed height so the dropdown matches the
	# responsive selection buttons above it instead of sitting small and centered.
	dropdown.custom_minimum_size = Vector2(0, 40)
	dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dropdown.add_theme_font_size_override("font_size", 14)
	dropdown.alignment = HORIZONTAL_ALIGNMENT_CENTER

	var saved_decks: Array[DeckDefinition] = DeckMgr.get_all_decks()
	var names: Array[StringName] = []
	if saved_decks.is_empty():
		dropdown.add_item("(no saved decks)")
		dropdown.disabled = true
	else:
		dropdown.add_item("None")
		for deck: DeckDefinition in saved_decks:
			dropdown.add_item(deck.deck_name)
			names.append(StringName(deck.deck_name))

	var cap_player := is_player
	dropdown.item_selected.connect(func(index: int) -> void:
		_on_custom_deck_selected(index, cap_player))
	vbox.add_child(dropdown)

	if is_player:
		_player_custom_dropdown = dropdown
		_player_custom_deck_names = names
	else:
		_ai_custom_dropdown = dropdown
		_ai_custom_deck_names = names


## Returns a styled guild faction button.
func _build_guild_button(guild: Constants.GuildFaction, is_player: bool) -> Button:
	var btn := Button.new()
	btn.text = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
	btn.add_theme_font_size_override("font_size", 13)
	btn.clip_text = true
	btn.custom_minimum_size = Vector2(48, 44)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color  = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))

	btn.add_theme_stylebox_override("normal",  _guild_stylebox(dark, alt, 2))
	btn.add_theme_stylebox_override("hover",   _guild_stylebox(fill.lerp(Color.BLACK, 0.5), alt, 2))
	btn.add_theme_stylebox_override("pressed", _guild_stylebox(fill.lerp(Color.BLACK, 0.3), alt, 2))
	btn.add_theme_color_override("font_color", alt)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)

	var cap_guild := guild
	var cap_player := is_player
	btn.pressed.connect(func() -> void:
		if cap_player:
			_set_player_selection(cap_guild)
		else:
			_set_ai_selection(cap_guild)
	)
	return btn


## Returns the rainbow-gradient Random button.
func _build_random_button(is_player: bool) -> Button:
	var btn := Button.new()
	btn.text = "Random"
	btn.add_theme_font_size_override("font_size", 13)
	btn.clip_text = true
	btn.custom_minimum_size = Vector2(48, 44)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var style := _rainbow_stylebox()
	btn.add_theme_stylebox_override("normal",  style)
	btn.add_theme_stylebox_override("hover",   style)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_color_override("font_color",         Color.BLACK)
	btn.add_theme_color_override("font_hover_color",   Color.BLACK)
	btn.add_theme_color_override("font_pressed_color", Color.BLACK)

	var cap_player := is_player
	btn.pressed.connect(func() -> void:
		if cap_player:
			_set_player_selection(RANDOM_GUILD)
		else:
			_set_ai_selection(RANDOM_GUILD)
	)
	return btn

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


func _apply_guild_selected(btn: Button, guild: Constants.GuildFaction) -> void:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	btn.add_theme_stylebox_override("normal", _guild_stylebox(fill.lerp(Color.BLACK, 0.3), Color.WHITE, 3))
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.modulate = Color.WHITE


func _apply_guild_deselected(btn: Button, guild: Constants.GuildFaction) -> void:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color  = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	btn.add_theme_stylebox_override("normal", _guild_stylebox(dark, alt, 2))
	btn.add_theme_color_override("font_color", alt)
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
		player_deck = _get_starter_deck(player_guild)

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
		opponent_deck = _get_starter_deck(opponent_guild)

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
		if _get_starter_deck(guild) != null:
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
