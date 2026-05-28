## TCGMainController — entry point menu for Icons TCG launched through the CyberGIRL.
## Attached to icons_tcg/scenes/tcg_main.tscn.
##
## Back-navigation contract:
##   - Implements setup(context: Dictionary) — called by GameLayerMgr after instantiation.
##   - Uses GameLayerMgr.pop_layer() to go back — never queue_free() itself.
##   - Never directly references the parent layer — communicates via signals or autoloads only.
class_name TCGMainController
extends PanelContainer

const BRACKET_SELECTOR_PATH: String = "res://icons_tcg/scenes/bracket_selector.tscn"
const CARD_BATTLE_PATH: String = "res://icons_tcg/scenes/card_battle.tscn"
const SANDBOX_BATTLE_PATH: String = "res://icons_tcg/scenes/sandbox_battle.tscn"
const GUILD_SELECT_PATH: String = "res://icons_tcg/scenes/guild_select.tscn"
const DECK_BUILDER_PATH: String = "res://icons_tcg/scenes/deck_builder.tscn"
const CARD_EDITOR_PATH: String = "res://icons_tcg/scenes/card_editor.tscn"

## Context passed by GameLayerMgr when this scene was pushed.
var context: Dictionary = {}

## Season filter extracted from context.
var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

## Stored config for Play Again.
var _last_match_config: Dictionary = {}

## Whether the current/next battle should use sandbox mode.
var _sandbox_mode: bool = false

@onready var _title_label: Label = $CenterContainer/ContentColumn/TitleLabel
@onready var _quickplay_btn: Button = $CenterContainer/ContentColumn/QuickplayButton
@onready var _sandbox_btn: Button = $CenterContainer/ContentColumn/SandboxButton
@onready var _deck_builder_btn: Button = $CenterContainer/ContentColumn/DeckBuilderButton
@onready var _card_editor_btn: Button = $CenterContainer/ContentColumn/CardEditorButton
@onready var _back_btn: Button = $CenterContainer/ContentColumn/BackButton
@onready var _menu_container: CenterContainer = $CenterContainer

## Active child scenes.
var _guild_select_instance: Control = null
var _battle_instance: Control = null
var _deck_builder_instance: Control = null
var _card_editor_instance: Control = null

func _ready() -> void:
	_setup_tcg_menu_styling()
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_sandbox_btn.pressed.connect(_on_sandbox_pressed)
	_deck_builder_btn.pressed.connect(_on_deck_builder_pressed)
	_card_editor_btn.pressed.connect(_on_card_editor_pressed)
	_back_btn.pressed.connect(_on_back_pressed)

func _setup_tcg_menu_styling() -> void:
	# Black background
	MenuStyle.apply_black_background(self)

	# Title — large, centered
	MenuStyle.style_heading(_title_label, "ICONS & MINIONS", 36)

	# Menu buttons — large, uniform width, centered
	for btn: Button in [_quickplay_btn, _sandbox_btn, _deck_builder_btn, _card_editor_btn, _back_btn]:
		MenuStyle.style_menu_button(btn, 22, 350, 50)

## Called by GameLayerMgr immediately after instantiation.
func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]

## Builds the season filter, appending MOD if any mods are loaded.
func _build_season_filter() -> Array:
	var seasons: Array = season_filter.duplicate()
	var mod_loader := get_node_or_null("/root/ModLoader")
	if mod_loader and mod_loader.get_loaded_mods().size() > 0:
		if not seasons.has(Constants.Season.MOD):
			seasons.append(Constants.Season.MOD)
	return seasons

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_quickplay_pressed() -> void:
	_sandbox_mode = false
	_show_guild_select()

func _on_sandbox_pressed() -> void:
	_sandbox_mode = true
	_show_guild_select()

func _on_deck_builder_pressed() -> void:
	_show_deck_builder()

func _on_card_editor_pressed() -> void:
	_show_card_editor()

func _on_back_pressed() -> void:
	GameLayerMgr.pop_layer()

# ---------------------------------------------------------------------------
# Deck builder flow
# ---------------------------------------------------------------------------

func _show_deck_builder() -> void:
	_menu_container.visible = false

	var db_scene: PackedScene = load(DECK_BUILDER_PATH)
	if db_scene == null:
		push_warning("TCGMainController: could not load deck_builder.tscn")
		_menu_container.visible = true
		return

	_deck_builder_instance = db_scene.instantiate()
	add_child(_deck_builder_instance)
	_deck_builder_instance.back_requested.connect(_on_deck_builder_back)

func _on_deck_builder_back() -> void:
	if _deck_builder_instance:
		_deck_builder_instance.queue_free()
		_deck_builder_instance = null
	_menu_container.visible = true

# ---------------------------------------------------------------------------
# Card editor flow
# ---------------------------------------------------------------------------

func _show_card_editor() -> void:
	_menu_container.visible = false

	var ce_scene: PackedScene = load(CARD_EDITOR_PATH)
	if ce_scene == null:
		push_warning("TCGMainController: could not load card_editor.tscn")
		_menu_container.visible = true
		return

	_card_editor_instance = ce_scene.instantiate()
	add_child(_card_editor_instance)
	_card_editor_instance.back_requested.connect(_on_card_editor_back)

func _on_card_editor_back() -> void:
	if _card_editor_instance:
		_card_editor_instance.queue_free()
		_card_editor_instance = null
	_menu_container.visible = true

# ---------------------------------------------------------------------------
# Guild selection flow
# ---------------------------------------------------------------------------

func _show_guild_select() -> void:
	_menu_container.visible = false

	var gs_scene: PackedScene = load(GUILD_SELECT_PATH)
	if gs_scene == null:
		push_warning("TCGMainController: could not load guild_select.tscn")
		_menu_container.visible = true
		return

	# Quickplay shows only Season 25; Sandbox shows all available seasons.
	var select_filter: Array = (
		[Constants.Season.S25] if not _sandbox_mode
		else _build_season_filter()
	)

	_guild_select_instance = gs_scene.instantiate()
	# Set season_filter BEFORE add_child() so _build_ui() in _ready() uses the correct value.
	_guild_select_instance.season_filter = select_filter
	add_child(_guild_select_instance)
	_guild_select_instance.start_match_requested.connect(_on_guild_select_start)
	_guild_select_instance.back_requested.connect(_on_guild_select_back)

func _on_guild_select_back() -> void:
	if _guild_select_instance:
		_guild_select_instance.queue_free()
		_guild_select_instance = null
	_menu_container.visible = true

func _on_guild_select_start(config: Dictionary) -> void:
	_last_match_config = config

	if _guild_select_instance:
		_guild_select_instance.queue_free()
		_guild_select_instance = null

	_start_battle(config)

# ---------------------------------------------------------------------------
# Battle flow
# ---------------------------------------------------------------------------

func _start_battle(config: Dictionary) -> void:
	_menu_container.visible = false

	var battle_path: String = SANDBOX_BATTLE_PATH if _sandbox_mode else CARD_BATTLE_PATH
	var battle_scene: PackedScene = load(battle_path)
	if battle_scene == null:
		push_warning("TCGMainController: could not load card_battle.tscn")
		_menu_container.visible = true
		return

	_battle_instance = battle_scene.instantiate()
	add_child(_battle_instance)

	var player_deck: DeckDefinition = config["player_deck"]
	var opponent_deck: DeckDefinition = config["opponent_deck"]
	var ai_personality: AIPersonality = config["ai_personality"]
	var player_guild: Constants.GuildFaction = config["player_guild"]
	var opponent_guild: Constants.GuildFaction = config["opponent_guild"]
	var sf: Array = config.get("season_filter", _build_season_filter())
	var board_theme: String = context.get("board_theme", "")
	if board_theme.is_empty():
		board_theme = "cyber" if Constants.Season.S27 in sf else "parchment"

	_battle_instance.setup_match(
		player_deck, opponent_deck, ai_personality, sf,
		player_guild, opponent_guild, board_theme
	)
	_battle_instance.match_finished.connect(_on_battle_finished)

func _on_battle_finished(_result: String, action: String) -> void:
	if _battle_instance:
		_battle_instance.queue_free()
		_battle_instance = null

	match action:
		"play_again":
			# Rebuild decks with same guilds for a fresh match
			var config: Dictionary = _last_match_config.duplicate()
			var player_guild: Constants.GuildFaction = config["player_guild"]
			var opponent_guild: Constants.GuildFaction = config["opponent_guild"]
			config["player_deck"] = _build_guild_deck(player_guild)
			config["opponent_deck"] = _build_guild_deck(opponent_guild)
			# Fresh AI personality
			var ai_personality: AIPersonality = AIPersonality.new()
			var modes: Array = Constants.AIPersonalityMode.values()
			ai_personality.mode = modes[randi() % modes.size()]
			ai_personality.difficulty_tier = 2
			ai_personality.personality_id = &"quickplay_ai"
			config["ai_personality"] = ai_personality
			_last_match_config = config
			_start_battle(config)
		"change_guild":
			_show_guild_select()
		_:
			_menu_container.visible = true

# ---------------------------------------------------------------------------
# Deck building helpers
# ---------------------------------------------------------------------------

func _build_guild_deck(guild: Constants.GuildFaction) -> DeckDefinition:
	var deck: DeckDefinition = DeckDefinition.new()
	var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
	deck.deck_name = "%s Starter" % guild_name
	var target_size: int = Constants.DECK_RULES[Constants.DeckMode.STANDARD]["size"]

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

	for card: CardDefinition in guild_cards:
		if deck.card_ids.size() >= target_size:
			break
		deck.card_ids.append(card.id)
	for card: CardDefinition in other_cards:
		if deck.card_ids.size() >= target_size:
			break
		deck.card_ids.append(card.id)
	return deck
