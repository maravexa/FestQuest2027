## TournamentBracket — defines a full bracket (winners or losers) for one act.
## Contains ordered rounds (IconChallenge resources) and metadata for season filtering.
## 6 total brackets in the game: 3 acts × (Winners + Losers).
class_name TournamentBracket
extends Resource

@export_group("Identity")
@export var bracket_id: StringName = &""
@export var bracket_type: Constants.BracketType = Constants.BracketType.WINNERS
## Which act/layer this bracket belongs to.
@export var act: Constants.Season = Constants.Season.S25
## Season filter applied to the player's deck pool and AI deck pool for this bracket.
@export var season_filter: Array[Constants.Season] = []

@export_group("Rounds")
## Ordered list of IconChallenge resources, one per round. Play sequentially.
@export var rounds: Array[IconChallenge] = []

@export_group("Rewards")
## Arbitrary reward data granted on full bracket completion (story flags, cosmetics, etc.).
@export var bracket_reward: Dictionary = {}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Returns the IconChallenge at the given round index, or null if out of range.
func get_round(index: int) -> IconChallenge:
	if index < 0 or index >= rounds.size():
		return null
	return rounds[index]

## Returns the total number of rounds in this bracket.
func get_round_count() -> int:
	return rounds.size()
