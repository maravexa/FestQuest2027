## TCGAIController — drives the AI opponent in an Icons TCG match.
## Supports 5 personality modes and split-personality FSM.
class_name TCGAIController
extends Node

## The AI's current active personality.
var active_personality: AIPersonality = null

## Current board state snapshot.
var _board_state: Dictionary = {}

## Initializes the AI with a personality resource.
func setup(personality: AIPersonality) -> void:
	active_personality = personality

## Evaluates the board and returns the AI's chosen action. Stub — Phase 3.
func choose_action(board_state: Dictionary) -> Dictionary:
	_board_state = board_state
	_check_split_personality_flip()
	return {}

## Checks if the split-personality flip trigger is met and swaps mode if so.
func _check_split_personality_flip() -> void:
	if active_personality == null or not active_personality.is_split_personality:
		return
	if active_personality.flip_trigger == null:
		return
	if active_personality.flip_trigger.evaluate(_board_state):
		active_personality.mode = active_personality.secondary_mode
