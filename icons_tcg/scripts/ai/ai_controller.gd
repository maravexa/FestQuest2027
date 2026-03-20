## AIController — main AI entry point for the Icons TCG engine.
## Reads an AIPersonality resource and delegates to sub-systems.
class_name AIController
extends RefCounted

## The AI personality resource driving behavior.
var personality: AIPersonality = null

## Reference to the current match's board state.
var board_state: TCGBoardState = null

## Currently active personality mode (may differ from personality.mode after flip).
var current_mode: Constants.AIPersonalityMode = Constants.AIPersonalityMode.DEFENSIVE

## Tracks turns since last personality flip for cooldown.
var turns_since_flip: int = 0

## Running estimate of opponent's deck composition.
var opponent_estimator: AIOpponentEstimator = AIOpponentEstimator.new()

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Initializes the AI with a personality and board state reference.
func setup(ai_personality: AIPersonality, match_board_state: TCGBoardState) -> void:
	personality = ai_personality
	board_state = match_board_state
	current_mode = personality.mode
	turns_since_flip = 0
	opponent_estimator = AIOpponentEstimator.new()

# ---------------------------------------------------------------------------
# Mulligan
# ---------------------------------------------------------------------------

## Decides which cards to keep from the opening hand.
## Returns indices of cards to keep.
func decide_mulligan(hand: Array[TCGCardInstance]) -> Array[int]:
	return AIMulligan.evaluate_hand(hand, current_mode, personality.difficulty_tier)

# ---------------------------------------------------------------------------
# Turn decision
# ---------------------------------------------------------------------------

## Decides the next action for the AI's turn.
## Returns {action: String, card: TCGCardInstance, target: TCGCardInstance, score: float}
func decide_play() -> Dictionary:
	# Check personality flip.
	var new_mode: Constants.AIPersonalityMode = AIPersonalityFSM.check_flip(
		personality, board_state, current_mode, turns_since_flip
	)
	if new_mode != current_mode:
		current_mode = new_mode
		turns_since_flip = 0

	# Score all available actions.
	var hand: Array[TCGCardInstance] = board_state.get_hand(false)
	var actions: Array[Dictionary] = AIPlayScorer.score_all_actions(
		board_state, hand, current_mode, personality.difficulty_tier
	)

	turns_since_flip += 1

	if actions.is_empty():
		return {"action": "end_turn", "card": null, "target": null, "score": -1.0}
	return actions[0]

## Records an opponent play for deck estimation (tier 3+ tracking).
func record_opponent_play(card: TCGCardInstance) -> void:
	opponent_estimator.record_play(card)
