## TCGMainController — entry point menu for Icons TCG launched through the CyberGIRL.
## Attached to icons_tcg/scenes/tcg_main.tscn.
##
## Back-navigation contract:
##   - Implements setup(context: Dictionary) — called by GameLayerMgr after instantiation.
##   - Uses GameLayerMgr.pop_layer() to go back — never queue_free() itself.
##   - Never directly references the parent layer — communicates via signals or autoloads only.
class_name TCGMainController
extends Control

const BRACKET_SELECTOR_PATH: String = "res://icons_tcg/scenes/bracket_selector.tscn"
const CARD_BATTLE_PATH: String = "res://icons_tcg/scenes/card_battle.tscn"

## Context passed by GameLayerMgr when this scene was pushed.
var context: Dictionary = {}

## Season filter extracted from context.
var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

@onready var _deck_builder_btn: Button = $VBoxContainer/DeckBuilderButton
@onready var _quickplay_btn: Button = $VBoxContainer/QuickplayButton
@onready var _brackets_btn: Button = $VBoxContainer/BracketsButton
@onready var _back_btn: Button = $VBoxContainer/BackButton

func _ready() -> void:
	_deck_builder_btn.pressed.connect(_on_deck_builder_pressed)
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_brackets_btn.pressed.connect(_on_brackets_pressed)
	_back_btn.pressed.connect(_on_back_pressed)

## Called by GameLayerMgr immediately after instantiation.
func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_deck_builder_pressed() -> void:
	push_warning("TCGMainController: Deck Builder is coming in a future phase")

func _on_quickplay_pressed() -> void:
	var player_deck: DeckDefinition = _build_player_deck()
	var opponent_deck: DeckDefinition = _build_ai_deck()

	if player_deck.card_ids.is_empty() or opponent_deck.card_ids.is_empty():
		push_warning("TCGMainController: could not build decks for quickplay")
		return

	var ai_personality: AIPersonality = AIPersonality.new()
	var modes: Array = Constants.AIPersonalityMode.values()
	ai_personality.mode = modes[randi() % modes.size()]
	ai_personality.difficulty_tier = 2
	ai_personality.personality_id = &"quickplay_ai"

	var battle_scene: PackedScene = load(CARD_BATTLE_PATH)
	if battle_scene == null:
		push_warning("TCGMainController: could not load card_battle.tscn")
		return

	var battle_instance: Control = battle_scene.instantiate()
	add_child(battle_instance)
	battle_instance.setup_match(player_deck, opponent_deck, ai_personality, season_filter)
	battle_instance.match_finished.connect(_on_battle_finished.bind(battle_instance))
	$VBoxContainer.visible = false

func _on_battle_finished(result: String, battle_instance: Control) -> void:
	battle_instance.queue_free()
	$VBoxContainer.visible = true

## Builds a player deck from owned cards, or falls back to CardDatabase.
func _build_player_deck() -> DeckDefinition:
	var deck: DeckDefinition = DeckDefinition.new()
	deck.deck_name = "Quickplay Player"
	var target_size: int = Constants.DECK_RULES[Constants.DeckMode.TEST]["size"]

	# Try owned cards first.
	var owned: Array[CardDefinition] = CardCollectionMgr.get_available_cards(season_filter)
	var spawnable_owned: Array[CardDefinition] = []
	for card: CardDefinition in owned:
		if card.card_class == Constants.CardClass.ICON or card.card_class == Constants.CardClass.MINION:
			spawnable_owned.append(card)

	if spawnable_owned.size() >= target_size:
		spawnable_owned.shuffle()
		for i: int in range(target_size):
			deck.card_ids.append(spawnable_owned[i].id)
		return deck

	# Fallback: use all cards from CardDatabase matching season filter.
	var all_cards: Array[CardDefinition] = CardDatabase.query(season_filter, [])
	var spawnable: Array[CardDefinition] = []
	for card: CardDefinition in all_cards:
		if card.card_class == Constants.CardClass.ICON or card.card_class == Constants.CardClass.MINION:
			spawnable.append(card)
	spawnable.shuffle()
	var count: int = mini(target_size, spawnable.size())
	for i: int in range(count):
		deck.card_ids.append(spawnable[i].id)
	return deck

## Builds an AI opponent deck from a random guild.
func _build_ai_deck() -> DeckDefinition:
	var deck: DeckDefinition = DeckDefinition.new()
	deck.deck_name = "Quickplay AI"
	var target_size: int = Constants.DECK_RULES[Constants.DeckMode.TEST]["size"]

	var guilds: Array = Constants.GuildFaction.values()
	var chosen_guild: Constants.GuildFaction = guilds[randi() % guilds.size()]

	var all_cards: Array[CardDefinition] = CardDatabase.query(season_filter, [])
	var guild_cards: Array[CardDefinition] = []
	var other_cards: Array[CardDefinition] = []
	for card: CardDefinition in all_cards:
		if card.card_class != Constants.CardClass.ICON and card.card_class != Constants.CardClass.MINION:
			continue
		if card.faction == chosen_guild:
			guild_cards.append(card)
		else:
			other_cards.append(card)

	guild_cards.shuffle()
	other_cards.shuffle()

	# Fill from guild first, then pad with others.
	for card: CardDefinition in guild_cards:
		if deck.card_ids.size() >= target_size:
			break
		deck.card_ids.append(card.id)
	for card: CardDefinition in other_cards:
		if deck.card_ids.size() >= target_size:
			break
		deck.card_ids.append(card.id)
	return deck

func _on_brackets_pressed() -> void:
	var bracket_context: Dictionary = {
		"season_filter": season_filter,
		"mode": "bracket",
	}
	GameLayerMgr.push_layer(BRACKET_SELECTOR_PATH, bracket_context)

func _on_back_pressed() -> void:
	GameLayerMgr.pop_layer()
