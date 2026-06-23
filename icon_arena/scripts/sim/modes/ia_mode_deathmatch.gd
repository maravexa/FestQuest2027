## IAModeDeathmatch — first-to-N-kills mode (bootstrap: counts kills, never ends).
##
## Tallies kills toward KILL_TARGET and surfaces the count on the HUD, but is_over() returns false so
## the match does not auto-end yet (Phase 2 is a bootstrap — full win logic lands later).
class_name IAModeDeathmatch
extends IAGameMode

## Kills required to win (the count the HUD counts toward); no auto-end in the bootstrap.
const KILL_TARGET: int = 25

var _player_kills: int = 0
var _total_kills: int = 0


func setup(world_ref, map: IAMapDef) -> void:
	super.setup(world_ref, map)
	_player_kills = 0
	_total_kills = 0


func on_kill(killer, victim) -> void:
	_total_kills += 1
	if killer != null and is_instance_valid(killer) and "is_player" in killer and killer.is_player:
		_player_kills += 1


## Bootstrap: the kill count climbs toward KILL_TARGET but the match never ends here.
func is_over() -> bool:
	return false


func display_name() -> String:
	return "Deathmatch"


func hud_line() -> String:
	return "Kills: %d / %d" % [_player_kills, KILL_TARGET]


## Exposed for tests / HUD: how many kills the player has banked.
func player_kills() -> int:
	return _player_kills
