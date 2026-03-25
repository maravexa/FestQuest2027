# plugin_api/game_context.gd
class_name GameContext
extends Resource

## Passed by core to the active mini-game on start() and resume().
## Read-only from the mini-game's perspective.
## Deps: none (pure data container)

@export_group("Season")
## Subset of Constants.Season values available in this launch context.
@export var season_filter: Array[int] = []

@export_group("Launch")
## Matches IMiniGame.get_game_id() of the target plugin.
@export var game_id: StringName = &""
## "normal" | "bracket" | "sandbox" | "card_table"
@export var launch_mode: String = "normal"

@export_group("Extras")
## Arbitrary key/value bag for game-specific parameters (opponent_config, etc.).
## Mini-games read from this; core never writes game-specific keys here.
@export var extras: Dictionary = {}
