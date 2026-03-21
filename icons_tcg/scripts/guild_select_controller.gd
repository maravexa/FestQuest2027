## GuildSelectController — pre-match guild selection screen for Quickplay.
## Shows 6 guild buttons, deck dropdown, opponent dropdown, and Start/Back buttons.
class_name GuildSelectController
extends Control

signal start_match_requested(config: Dictionary)
signal back_requested

var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

var _selected_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
var _opponent_choice: int = -1  ## -1 = Random, 0-5 = specific guild

var _guild_buttons: Array[Button] = []
var _guild_button_styles: Array[StyleBoxFlat] = []
var _deck_label: Label = null
var _opponent_option: OptionButton = null
var _start_btn: Button = null
var _warning_label: Label = null

func _ready() -> void:
	_build_ui()
	_select_guild(Constants.GuildFaction.IMPERIAL_LEGION)

func setup(p_season_filter: Array) -> void:
	season_filter = p_season_filter

func _build_ui() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	var bg: PanelContainer = PanelContainer.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color("#1A1A2E")
	bg.add_theme_stylebox_override("panel", bg_style)
	add_child(bg)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var main_vbox: VBoxContainer = VBoxContainer.new()
	main_vbox.custom_minimum_size = Vector2(600, 0)
	main_vbox.add_theme_constant_override("separation", 16)
	center.add_child(main_vbox)

	# Title
	var title: Label = Label.new()
	title.text = "Choose Your Guild"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color.WHITE)
	main_vbox.add_child(title)

	# Guild buttons — 3x2 grid
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	main_vbox.add_child(grid)

	var guilds: Array = Constants.GuildFaction.values()
	for guild_val in guilds:
		var guild: Constants.GuildFaction = guild_val as Constants.GuildFaction
		var btn: Button = Button.new()
		var display_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
		btn.text = display_name
		btn.custom_minimum_size = Vector2(180, 50)

		var style: StyleBoxFlat = StyleBoxFlat.new()
		var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
		style.bg_color = fill.darkened(0.3)
		style.set_border_width_all(2)
		style.border_color = fill.darkened(0.5)
		style.set_corner_radius_all(6)
		style.set_content_margin_all(8)
		btn.add_theme_stylebox_override("normal", style)

		var hover_style: StyleBoxFlat = style.duplicate()
		hover_style.bg_color = fill.darkened(0.1)
		btn.add_theme_stylebox_override("hover", hover_style)

		var alt_color: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
		btn.add_theme_color_override("font_color", alt_color)
		btn.add_theme_color_override("font_hover_color", alt_color)
		btn.add_theme_font_size_override("font_size", 14)

		var captured_guild: Constants.GuildFaction = guild
		btn.pressed.connect(func() -> void: _select_guild(captured_guild))
		grid.add_child(btn)
		_guild_buttons.append(btn)
		_guild_button_styles.append(style)

	# Deck label
	var deck_row: HBoxContainer = HBoxContainer.new()
	deck_row.add_theme_constant_override("separation", 8)
	deck_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(deck_row)

	var deck_title: Label = Label.new()
	deck_title.text = "Deck:"
	deck_title.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	deck_row.add_child(deck_title)

	_deck_label = Label.new()
	_deck_label.text = "Starter"
	_deck_label.add_theme_color_override("font_color", Color.WHITE)
	deck_row.add_child(_deck_label)

	# Opponent selection
	var opp_row: HBoxContainer = HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 8)
	opp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(opp_row)

	var opp_title: Label = Label.new()
	opp_title.text = "Opponent:"
	opp_title.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	opp_row.add_child(opp_title)

	_opponent_option = OptionButton.new()
	_opponent_option.custom_minimum_size = Vector2(180, 30)
	_opponent_option.add_item("Random")
	for guild_val in guilds:
		var guild: Constants.GuildFaction = guild_val as Constants.GuildFaction
		_opponent_option.add_item(Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown"))
	opp_row.add_child(_opponent_option)

	# Warning label
	_warning_label = Label.new()
	_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning_label.add_theme_font_size_override("font_size", 11)
	_warning_label.add_theme_color_override("font_color", Color("#CCCC22"))
	_warning_label.visible = false
	main_vbox.add_child(_warning_label)

	# Buttons row
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 16)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(btn_row)

	_start_btn = Button.new()
	_start_btn.text = "Start Match"
	_start_btn.custom_minimum_size = Vector2(140, 40)
	_start_btn.pressed.connect(_on_start_pressed)
	btn_row.add_child(_start_btn)

	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	back_btn.custom_minimum_size = Vector2(100, 40)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	btn_row.add_child(back_btn)

func _select_guild(guild: Constants.GuildFaction) -> void:
	_selected_guild = guild
	# Update visual selection
	var guilds: Array = Constants.GuildFaction.values()
	for i: int in range(_guild_buttons.size()):
		var btn: Button = _guild_buttons[i]
		var style: StyleBoxFlat = _guild_button_styles[i]
		var g: Constants.GuildFaction = guilds[i] as Constants.GuildFaction
		var fill: Color = Constants.GUILD_FILL_COLORS.get(g, Color.GRAY)
		if g == guild:
			style.bg_color = fill
			style.border_color = Color.WHITE
			btn.modulate = Color.WHITE
		else:
			style.bg_color = fill.darkened(0.3)
			style.border_color = fill.darkened(0.5)
			btn.modulate = Color(0.7, 0.7, 0.7, 0.8)

func _on_start_pressed() -> void:
	_warning_label.visible = false

	# Determine opponent guild
	var opp_idx: int = _opponent_option.selected
	var opponent_guild: Constants.GuildFaction
	if opp_idx <= 0:
		# Random — pick different guild from player
		var guilds: Array = Constants.GuildFaction.values()
		var candidates: Array = []
		for g in guilds:
			if g != _selected_guild:
				candidates.append(g)
		opponent_guild = candidates[randi() % candidates.size()]
	else:
		var guilds: Array = Constants.GuildFaction.values()
		opponent_guild = guilds[opp_idx - 1]

	# Build player deck
	var player_deck: DeckDefinition = _build_starter_deck(_selected_guild)
	var opponent_deck: DeckDefinition = _build_starter_deck(opponent_guild)

	if player_deck.card_ids.is_empty() or opponent_deck.card_ids.is_empty():
		_warning_label.text = "Not enough cards to build decks. Trying with padded cards..."
		_warning_label.visible = true
		return

	# Pick random AI personality at tier 2
	var ai_personality: AIPersonality = AIPersonality.new()
	var modes: Array = Constants.AIPersonalityMode.values()
	ai_personality.mode = modes[randi() % modes.size()]
	ai_personality.difficulty_tier = 2
	ai_personality.personality_id = &"quickplay_ai"

	var config: Dictionary = {
		"player_deck": player_deck,
		"opponent_deck": opponent_deck,
		"ai_personality": ai_personality,
		"player_guild": _selected_guild,
		"opponent_guild": opponent_guild,
		"season_filter": season_filter,
	}
	start_match_requested.emit(config)

func _build_starter_deck(guild: Constants.GuildFaction) -> DeckDefinition:
	var deck: DeckDefinition = DeckDefinition.new()
	var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
	deck.deck_name = "%s Starter" % guild_name
	var target_size: int = Constants.DECK_RULES[Constants.DeckMode.TEST]["size"]

	var all_cards: Array[CardDefinition] = CardDatabase.query(season_filter, [])
	var guild_cards: Array[CardDefinition] = []
	var other_cards: Array[CardDefinition] = []
	for card: CardDefinition in all_cards:
		if card.card_class != Constants.CardClass.ICON and card.card_class != Constants.CardClass.MINION:
			continue
		if card.faction == guild:
			guild_cards.append(card)
		else:
			other_cards.append(card)

	guild_cards.shuffle()
	other_cards.shuffle()

	# Fill from guild first, then pad with others
	for card: CardDefinition in guild_cards:
		if deck.card_ids.size() >= target_size:
			break
		deck.card_ids.append(card.id)
	for card: CardDefinition in other_cards:
		if deck.card_ids.size() >= target_size:
			break
		deck.card_ids.append(card.id)

	if deck.card_ids.size() < target_size:
		_warning_label.text = "Only found %d cards for %s (need %d). Padded with random cards." % [
			deck.card_ids.size(), guild_name, target_size
		]
		_warning_label.visible = true

	return deck
