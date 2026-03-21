## CardTableController — tavern card table interaction in FestQuest zones.
## Offers casual matches, tournament brackets, and deck building.
## All three options push layers through GameLayerMgr — FestQuest pauses while
## the card game runs, resumes when the player pops back.
class_name CardTableController
extends Control

signal closed

@onready var _casual_btn: Button = $MenuContainer/CasualMatchBtn
@onready var _brackets_btn: Button = $MenuContainer/BracketsBtn
@onready var _deck_builder_btn: Button = $MenuContainer/DeckBuilderBtn
@onready var _back_btn: Button = $MenuContainer/BackBtn

## The zone's faction affinity — used to generate casual opponents.
var _faction: Constants.GuildFaction = Constants.GuildFaction.SHADOW_LEGION
var _season_filter: Array = [Constants.Season.S25]

const TCG_MAIN_PATH: String = "res://icons_tcg/scenes/tcg_main.tscn"
const BRACKET_SELECTOR_PATH: String = "res://icons_tcg/scenes/bracket_selector.tscn"


func _ready() -> void:
	_casual_btn.pressed.connect(_on_casual_pressed)
	_brackets_btn.pressed.connect(_on_brackets_pressed)
	_deck_builder_btn.pressed.connect(_on_deck_builder_pressed)
	_back_btn.pressed.connect(_on_back_pressed)


func setup(context: Dictionary) -> void:
	if context.has("faction"):
		_faction = context["faction"] as Constants.GuildFaction
	if context.has("season_filter"):
		_season_filter = context["season_filter"]


func _on_casual_pressed() -> void:
	var opponent_data: Dictionary = _generate_casual_opponent()
	GameLayerMgr.push_layer(TCG_MAIN_PATH, {
		"season_filter": _season_filter,
		"board_theme": "parchment",
		"mode": "casual",
		"opponent": opponent_data,
	})


func _on_brackets_pressed() -> void:
	GameLayerMgr.push_layer(BRACKET_SELECTOR_PATH, {
		"season_filter": _season_filter,
		"board_theme": "parchment",
	})


func _on_deck_builder_pressed() -> void:
	GameLayerMgr.push_layer(TCG_MAIN_PATH, {
		"season_filter": _season_filter,
		"board_theme": "parchment",
		"mode": "deck_builder",
	})


func _on_back_pressed() -> void:
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()


## Generates a casual opponent config matching the zone's faction affinity.
func _generate_casual_opponent() -> Dictionary:
	# Build a personality with tier 1-2 difficulty
	var personality: AIPersonality = AIPersonality.new()
	personality.personality_id = &"casual_tavern"
	personality.difficulty_tier = randi_range(1, 2)

	# Pick a personality mode that loosely matches the faction
	match _faction:
		Constants.GuildFaction.IMPERIAL_LEGION:
			personality.mode = Constants.AIPersonalityMode.DEFENSIVE
		Constants.GuildFaction.MAGES_GUILD:
			personality.mode = Constants.AIPersonalityMode.ALL_IN
		Constants.GuildFaction.TRASHFIGHTERS:
			personality.mode = Constants.AIPersonalityMode.ALL_IN
		Constants.GuildFaction.BARDS_COLLEGE:
			personality.mode = Constants.AIPersonalityMode.CONTROL
		Constants.GuildFaction.GOURMET_GUILD:
			personality.mode = Constants.AIPersonalityMode.ATTRITION
		_:
			personality.mode = Constants.AIPersonalityMode.DEFENSIVE

	# Build a deck template from S25 cards
	var deck_template: DeckTemplate = DeckTemplate.new()
	deck_template.template_id = &"casual_tavern_deck"
	deck_template.seasons = _season_filter
	deck_template.min_cards = 20
	deck_template.max_cards = 25
	deck_template.type_ratios = Vector3(0.7, 0.3, 0.0)  # No Mech in S25

	return {
		"opponent_name": _get_random_tavern_name(),
		"personality": personality,
		"deck_template": deck_template,
		"doubloon_reward": randi_range(15, 30),
	}


func _get_random_tavern_name() -> String:
	var names: Array[String] = [
		"Dusty Pete", "One-Eyed Mara", "Gamblin' Gil",
		"Lucky Lark", "Shuffles McGee", "The Card Shark",
		"Tavern Regular", "Wandering Trader", "Old Bones",
	]
	return names[randi() % names.size()]
