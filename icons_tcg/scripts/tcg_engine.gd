## TCGEngine — the core Icons TCG (Gwent-style) card game engine.
## Receives a season_filter and opponent_config from the launching layer.
## Never knows which layer launched it (decoupled via config).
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

## Initializes the engine with a context from the parent layer.
## Call this before adding the engine to the scene tree.
func configure(seasons: Array, config: Resource, tier: int) -> void:
	season_filter = seasons
	opponent_config = config
	difficulty_tier = tier

## Starts a new match. Stub — implemented in Phase 3.
func start_match() -> void:
	pass

## Ends the current match and emits match_ended.
func end_match(player_won: bool) -> void:
	match_ended.emit(player_won)

## Returns the current board state as a Dictionary for AI evaluation.
func get_board_state() -> Dictionary:
	return {}
