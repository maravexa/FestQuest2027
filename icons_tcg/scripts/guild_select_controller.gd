## GuildSelectController — pre-match guild selection screen for Quickplay.
## Shows 6 guild buttons, deck dropdown, opponent dropdown, and Start/Back buttons.
class_name GuildSelectController
extends Control

signal start_match_requested(config: Dictionary)
signal back_requested

var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

var _selected_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION

var _guild_buttons: Array[Button] = []
var _guild_entries: Array = []  # Array of [Button, GuildFaction, String]
var _deck_label: Label = null
var _opponent_option: OptionButton = null
var _start_btn: Button = null
var _back_btn: Button = null
var _warning_label: Label = null

func _ready() -> void:
	_build_ui()
	_select_guild(Constants.GuildFaction.IMPERIAL_LEGION)

func setup(p_season_filter: Array) -> void:
	season_filter = p_season_filter

func _build_ui() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	# Black background panel
	var bg: PanelContainer = PanelContainer.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(bg)
	add_child(bg)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var main_vbox: VBoxContainer = VBoxContainer.new()
	main_vbox.custom_minimum_size = Vector2(650, 0)
	main_vbox.add_theme_constant_override("separation", 16)
	center.add_child(main_vbox)

	# Title
	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Choose Your Guild", 30)
	main_vbox.add_child(title)

	# Spacer
	var spacer1: Control = Control.new()
	spacer1.custom_minimum_size.y = 20
	main_vbox.add_child(spacer1)

	# Guild buttons — 3x2 grid
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	main_vbox.add_child(grid)

	var guilds: Array = Constants.GuildFaction.values()
	for guild_val in guilds:
		var guild: Constants.GuildFaction = guild_val as Constants.GuildFaction
		var btn: Button = Button.new()
		var display_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
		btn.text = display_name
		btn.add_theme_font_size_override("font_size", 18)
		btn.custom_minimum_size = Vector2(200, 55)

		var guild_color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
		var guild_alt: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_color)
		var dark_guild: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))

		var style := StyleBoxFlat.new()
		style.bg_color = dark_guild
		style.border_color = guild_alt
		style.set_border_width_all(2)
		style.set_corner_radius_all(6)
		style.content_margin_top = 8
		style.content_margin_bottom = 8
		style.content_margin_left = 16
		style.content_margin_right = 16
		btn.add_theme_stylebox_override("normal", style)

		var hover_style := style.duplicate()
		hover_style.bg_color = guild_color.lerp(Color.BLACK, 0.5)
		btn.add_theme_stylebox_override("hover", hover_style)

		var pressed_style := style.duplicate()
		pressed_style.bg_color = guild_color.lerp(Color.BLACK, 0.3)
		btn.add_theme_stylebox_override("pressed", pressed_style)

		btn.add_theme_color_override("font_color", guild_alt)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)

		var captured_guild: Constants.GuildFaction = guild
		btn.pressed.connect(func() -> void: _select_guild(captured_guild))
		grid.add_child(btn)
		_guild_buttons.append(btn)
		_guild_entries.append([btn, guild, display_name])

	# Spacer
	var spacer2: Control = Control.new()
	spacer2.custom_minimum_size.y = 10
	main_vbox.add_child(spacer2)

	# Deck row
	var deck_row: HBoxContainer = HBoxContainer.new()
	deck_row.add_theme_constant_override("separation", 12)
	deck_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(deck_row)

	var deck_title: Label = Label.new()
	deck_title.text = "Deck:"
	deck_title.add_theme_font_size_override("font_size", 16)
	deck_title.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	deck_title.custom_minimum_size.x = 120
	deck_row.add_child(deck_title)

	_deck_label = Label.new()
	_deck_label.text = "Starter"
	_deck_label.add_theme_font_size_override("font_size", 16)
	_deck_label.add_theme_color_override("font_color", Color.WHITE)
	deck_row.add_child(_deck_label)

	# Opponent selection
	var opp_row: HBoxContainer = HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 12)
	opp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(opp_row)

	var opp_title: Label = Label.new()
	opp_title.text = "Opponent:"
	opp_title.add_theme_font_size_override("font_size", 16)
	opp_title.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	opp_title.custom_minimum_size.x = 120
	opp_row.add_child(opp_title)

	_opponent_option = OptionButton.new()
	_opponent_option.custom_minimum_size = Vector2(250, 0)
	_opponent_option.add_theme_font_size_override("font_size", 16)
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

	# Spacer
	var spacer3: Control = Control.new()
	spacer3.custom_minimum_size.y = 10
	main_vbox.add_child(spacer3)

	# Buttons row
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 20)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(btn_row)

	_start_btn = Button.new()
	_start_btn.text = "Start Match"
	MenuStyle.style_menu_button(_start_btn, 20, 180, 48)
	_start_btn.pressed.connect(_on_start_pressed)
	btn_row.add_child(_start_btn)

	_back_btn = Button.new()
	_back_btn.text = "Back"
	MenuStyle.style_menu_button(_back_btn, 20, 180, 48)
	_back_btn.pressed.connect(func() -> void: back_requested.emit())
	btn_row.add_child(_back_btn)

func _select_guild(guild: Constants.GuildFaction) -> void:
	_selected_guild = guild

	for entry in _guild_entries:
		var btn: Button = entry[0]
		var g: Constants.GuildFaction = entry[1]
		var guild_color: Color = Constants.GUILD_FILL_COLORS.get(g, Color.GRAY)
		var guild_alt: Color = Constants.GUILD_ALT_COLORS.get(g, guild_color)
		var dark_guild: Color = Constants.GUILD_COLORS.get(g, Color(0.1, 0.1, 0.1))

		if g == guild:
			# Selected — vibrant background, white border
			var selected_style := StyleBoxFlat.new()
			selected_style.bg_color = guild_color.lerp(Color.BLACK, 0.3)
			selected_style.border_color = Color.WHITE
			selected_style.set_border_width_all(3)
			selected_style.set_corner_radius_all(6)
			selected_style.content_margin_top = 8
			selected_style.content_margin_bottom = 8
			selected_style.content_margin_left = 16
			selected_style.content_margin_right = 16
			btn.add_theme_stylebox_override("normal", selected_style)
			btn.add_theme_color_override("font_color", Color.WHITE)
			btn.modulate = Color.WHITE
		else:
			# Unselected — dark background, guild alt-colored border and text
			var style := StyleBoxFlat.new()
			style.bg_color = dark_guild
			style.border_color = guild_alt
			style.set_border_width_all(2)
			style.set_corner_radius_all(6)
			style.content_margin_top = 8
			style.content_margin_bottom = 8
			style.content_margin_left = 16
			style.content_margin_right = 16
			btn.add_theme_stylebox_override("normal", style)
			btn.add_theme_color_override("font_color", guild_alt)
			btn.modulate = Color(0.7, 0.7, 0.7, 0.8)

func _on_start_pressed() -> void:
	_warning_label.visible = false

	# Determine opponent guild
	var opp_idx: int = _opponent_option.selected
	var opponent_guild: Constants.GuildFaction
	if opp_idx <= 0:
		opponent_guild = _get_random_opponent_guild()
	else:
		var guilds: Array = Constants.GuildFaction.values()
		opponent_guild = guilds[opp_idx - 1]

	var player_deck: DeckDefinition = _get_starter_deck(_selected_guild)
	var opponent_deck: DeckDefinition = _get_starter_deck(opponent_guild)

	if player_deck == null or opponent_deck == null:
		push_error("Missing starter deck — cannot start match")
		_warning_label.text = "Starter deck not found. Run convert_decks.gd to generate decks."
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

func _get_starter_deck(guild: Constants.GuildFaction) -> DeckDefinition:
	var guild_name: String = Constants.GuildFaction.keys()[guild].to_lower()
	var path := "res://shared/data/decks/starter_decks/%s_starter.tres" % guild_name
	if ResourceLoader.exists(path):
		return load(path) as DeckDefinition

	# Fallback: scan directory for a file containing the guild name
	for filename: String in DirAccess.get_files_at("res://shared/data/decks/starter_decks/"):
		if filename.ends_with("_starter.tres") and guild_name in filename:
			return load("res://shared/data/decks/starter_decks/" + filename) as DeckDefinition

	push_warning("No starter deck found for guild: %s" % guild_name)
	return null

func _get_random_opponent_guild() -> Constants.GuildFaction:
	var available: Array = []
	for guild in Constants.GuildFaction.values():
		if guild != _selected_guild and _get_starter_deck(guild) != null:
			available.append(guild)
	if available.is_empty():
		return Constants.GuildFaction.IMPERIAL_LEGION
	return available[randi() % available.size()]
