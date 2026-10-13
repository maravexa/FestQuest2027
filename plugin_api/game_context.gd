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
## "normal" | "menu" | "standalone" | "bracket" | "sandbox" | "card_table".
## Standalone launchers also pass an explicit `return_scene` in extras.
@export var launch_mode: String = "normal"

@export_group("Extras")
## Arbitrary key/value bag for game-specific parameters (opponent_config, etc.).
## Mini-games read from this; core never writes game-specific keys here.
@export var extras: Dictionary = {}


## Convert this GameContext to a plain Dictionary for legacy compatibility.
func to_dict() -> Dictionary:
	var d := {
		"season_filter": season_filter,
		"launch_mode": launch_mode,
	}
	# Merge extras so legacy code that expects flat keys can find them
	d.merge(extras)
	return d


## Create a GameContext from a plain Dictionary.
## Unknown keys go into extras.
static func from_dict(d: Dictionary) -> GameContext:
	var ctx := GameContext.new()
	if d.has("season_filter"):
		var raw: Array = d["season_filter"]
		var typed: Array[int] = []
		typed.assign(raw)
		ctx.season_filter = typed
	if d.has("launch_mode"):
		ctx.launch_mode = d["launch_mode"]
	# Everything else goes into extras
	for key in d:
		if key not in ["season_filter", "launch_mode"]:
			ctx.extras[key] = d[key]
	return ctx


## Create a GameContext from a Variant that might be a Dictionary, a GameContext, or null.
## This is the normalization entry point — call this from GameLayerMgr.
static func normalize(v: Variant) -> GameContext:
	if v is GameContext:
		return v
	if v is Dictionary:
		return GameContext.from_dict(v)
	return GameContext.new()
