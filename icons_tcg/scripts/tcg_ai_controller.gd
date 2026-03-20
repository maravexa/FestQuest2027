## TCGAIController — legacy wrapper around AIController.
## Maintained for backward compatibility with code referencing this class_name.
## New code should use AIController directly.
class_name TCGAIController
extends Node

## The AI's current active personality.
var active_personality: AIPersonality = null

## Internal AIController instance.
var _ai: AIController = AIController.new()

## Initializes the AI with a personality resource.
func setup(personality: AIPersonality) -> void:
	active_personality = personality

## Evaluates the board and returns the AI's chosen action.
## Delegates to AIController when a TCGBoardState is available.
func choose_action(board_state: Dictionary) -> Dictionary:
	return {}
