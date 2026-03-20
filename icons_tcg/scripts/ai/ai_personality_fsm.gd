## AIPersonalityFSM — handles split-personality state transitions.
## Evaluates BoardCondition against current board state and respects flip cooldown.
class_name AIPersonalityFSM
extends RefCounted

## Minimum turns between personality flips.
const FLIP_COOLDOWN: int = 3

## Checks whether the AI personality should flip modes.
## Returns the mode that should be active (may be the same as current).
static func check_flip(
	personality: AIPersonality,
	board_state: TCGBoardState,
	current_mode: Constants.AIPersonalityMode,
	turns_since_flip: int
) -> Constants.AIPersonalityMode:
	# No flip if not a split personality.
	if not personality.is_split_personality:
		return current_mode

	# Respect cooldown.
	if turns_since_flip < FLIP_COOLDOWN:
		return current_mode

	# No trigger means no flip.
	if personality.flip_trigger == null:
		return current_mode

	var condition: BoardCondition = personality.flip_trigger as BoardCondition
	if condition == null:
		return current_mode

	# Evaluate the board condition.
	var triggered: bool = _evaluate_condition(condition, board_state)

	if triggered and current_mode == personality.mode:
		# Flip to secondary.
		return personality.secondary_mode
	elif not triggered and current_mode == personality.secondary_mode:
		# Flip back to primary.
		return personality.mode

	return current_mode

## Evaluates a BoardCondition against the TCGBoardState.
static func _evaluate_condition(condition: BoardCondition, board_state: TCGBoardState) -> bool:
	var is_self: bool = (condition.target == "self")
	# "self" = AI side = not player.
	var side: bool = not is_self  # is_player perspective

	match condition.condition_type:
		&"hp_below":
			var total_hp: int = board_state.get_total_board_hp(not side)
			return float(total_hp) < condition.threshold
		&"cards_remaining":
			var count: int = board_state.get_board_count(not side)
			return float(count) <= condition.threshold
		&"score_delta":
			var own_adv: float = AIEvaluator.evaluate_board_advantage(board_state, not side)
			if is_self:
				return own_adv < condition.threshold
			else:
				return own_adv > condition.threshold
		&"board_count_above":
			var count: int = board_state.get_board_count(not side)
			return float(count) >= condition.threshold
		_:
			push_warning("AIPersonalityFSM: unknown condition type '%s'" % condition.condition_type)
			return false
