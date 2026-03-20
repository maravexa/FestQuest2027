## TCGEngine — the core Icons TCG (Gwent-style) card game engine.
## Receives a season_filter and opponent_config from the launching layer.
## Never knows which layer launched it (decoupled via config).
## Delegates match execution to TCGMatchManager.
class_name TCGEngine
extends Node

signal match_ended(player_won: bool)
signal round_ended(player_score: int, opponent_score: int)

## Season filter passed in by the launching layer.
var season_filter: Array = []

## Opponent configuration resource (AIPersonality + DeckDefinition).
var opponent_config: Resource = null

## Difficulty tier 1–4 (controls execution quality, not strategy).
var difficulty_tier: int = 1

## The match manager driving the current game.
var _match_manager: TCGMatchManager = null

## Initializes the engine with a context from the parent layer.
## Call this before adding the engine to the scene tree.
func configure(seasons: Array, config: Resource, tier: int) -> void:
	season_filter = seasons
	opponent_config = config
	difficulty_tier = tier

## Starts a new match using the configured settings.
func start_match() -> void:
	if _match_manager != null:
		_match_manager.queue_free()
	_match_manager = TCGMatchManager.new()
	add_child(_match_manager)
	_match_manager.match_ended.connect(_on_match_ended)

## Ends the current match and emits match_ended.
func end_match(player_won: bool) -> void:
	match_ended.emit(player_won)

## Returns the current board state for external queries.
func get_board_state() -> TCGBoardState:
	if _match_manager != null:
		return _match_manager.board_state
	return null

func _on_match_ended(result: String) -> void:
	match_ended.emit(result == "victory")
