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

## Evaluates this condition against a board state Dictionary. Stub for Phase 3.
func evaluate(_board_state: Dictionary) -> bool:
	push_warning("BoardCondition.evaluate: not yet implemented for type '%s'" % condition_type)
	return false
