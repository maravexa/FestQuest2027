## BoardCondition — a trigger condition evaluated against the TCG board state.
## Used by split-personality AI to determine when to flip modes.
class_name BoardCondition
extends Resource

@export_group("Condition")
## Human-readable label for the editor.
@export var condition_label: String = ""
## Condition type key (e.g. "hp_below", "cards_remaining", "score_delta").
@export var condition_type: StringName = &""
## Threshold value compared against the board state.
@export var threshold: float = 0.0
## Whether condition applies to the AI ("self") or the opponent ("opponent").
@export var target: String = "self"


## Evaluates this condition against the TCG board state. The AI ("self") is
## the non-player side. Owns the condition semantics — AIPersonalityFSM
## delegates here during flip checks; never duplicate this dispatch.
func evaluate(board_state: TCGBoardState) -> bool:
	var is_self: bool = (target == "self")
	# "self" = AI side = not player.
	var side: bool = not is_self  # is_player perspective

	match condition_type:
		&"hp_below":
			var total_hp: int = board_state.get_total_board_hp(not side)
			return float(total_hp) < threshold
		&"cards_remaining":
			var count: int = board_state.get_board_count(not side)
			return float(count) <= threshold
		&"score_delta":
			var own_adv: float = AIEvaluator.evaluate_board_advantage(board_state, not side)
			if is_self:
				return own_adv < threshold
			else:
				return own_adv > threshold
		&"board_count_above":
			var count: int = board_state.get_board_count(not side)
			return float(count) >= threshold
		_:
			push_warning("BoardCondition: unknown condition type '%s'" % condition_type)
			return false
