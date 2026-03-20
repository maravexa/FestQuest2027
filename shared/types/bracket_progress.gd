## BracketProgress — tracks a player's current position in a tournament bracket.
class_name BracketProgress
extends Resource

@export_group("Reference")
## The bracket this progress tracks.
@export var bracket_id: StringName = &""

@export_group("State")
## Current round index (0-based).
@export var current_round: int = 0
## Whether the player has been eliminated and dropped to losers bracket.
@export var in_losers_bracket: bool = false
## Number of losses in the losers bracket (max 1 before restart).
@export var losers_losses: int = 0
## Set of icon_ids that have been cleared first time (exotic drop flag).
@export var first_clears: Array[StringName] = []
## Whether this bracket has been fully completed.
@export var bracket_complete: bool = false

## Returns true if the given icon has already yielded its exotic reward.
func has_first_clear(icon_id: StringName) -> bool:
	return icon_id in first_clears

## Records a first clear for the given icon.
func mark_first_clear(icon_id: StringName) -> void:
	if icon_id not in first_clears:
		first_clears.append(icon_id)
