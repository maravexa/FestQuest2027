## TournamentBracket — defines a full bracket (winners or losers) for one act.
class_name TournamentBracket
extends Resource

@export_group("Identity")
@export var bracket_id: StringName = &""
@export var bracket_name: String = ""
@export var season: Constants.Season = Constants.Season.S25
@export var is_losers_bracket: bool = false

@export_group("Opponents")
## Ordered list of IconChallenge resources for each round.
@export var rounds: Array[Resource] = []

@export_group("Rewards")
## Exotic card ids awarded upon first full bracket clear. One-time drop.
@export var exotic_card_ids: Array[StringName] = []
