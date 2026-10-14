## Bounded free-for-all. First to 10 kills or the five-minute score leader wins.
class_name IAModeDeathmatch
extends IAGameMode

const KILL_TARGET: int = 10
const TIME_LIMIT: float = 300.0
var _player_kills: int = 0
var _scores: Dictionary = {}
var _elapsed: float = 0.0
var _over: bool = false
var _won: bool = false

func setup(world_ref, map: IAMapDef) -> void:
	super.setup(world_ref, map)
	_player_kills = 0
	_scores.clear()
	_elapsed = 0.0
	_over = false
	_won = false

func on_kill(killer, victim) -> void:
	if _over or killer == null or not is_instance_valid(killer) or killer == victim: return
	var id: int = killer.get_instance_id()
	_scores[id] = int(_scores.get(id, 0)) + 1
	if killer.is_player: _player_kills = _scores[id]
	if _scores[id] >= KILL_TARGET:
		_over = true
		_won = killer.is_player

func tick(delta: float) -> void:
	if _over: return
	_elapsed += delta
	if _elapsed >= TIME_LIMIT:
		_over = true
		_won = _player_kills > 0
		if world != null:
			for pawn in world.all_pawns():
				if not pawn.is_player and int(_scores.get(pawn.get_instance_id(), 0)) >= _player_kills:
					_won = false

func is_over() -> bool:
	return _over

func result() -> bool:
	return _over and _won

func display_name() -> String:
	return "Deathmatch"

func hud_line() -> String:
	return "Kills: %d / %d · %ds" % [_player_kills, KILL_TARGET, maxi(0, ceili(TIME_LIMIT - _elapsed))]

func player_kills() -> int:
	return _player_kills
