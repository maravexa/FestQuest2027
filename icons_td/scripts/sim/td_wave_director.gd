## Schedules one spawn queue while retaining the rewards of overlapping, uncleared waves.
class_name TDWaveDirector
extends RefCounted

var _waves: Array = []
var _endless: bool = false
var wave_index: int = -1
var _spawn_queue: Array[Dictionary] = []
var _spawn_index: int = 0
var _spawn_timer: float = 0.0
var _current_wave: Dictionary = {}
var _pending_rewards: Dictionary = {}
var cleared_waves: int = 0

func setup(waves: Array, endless: bool = false) -> void:
	_waves = waves
	_endless = endless
	wave_index = -1
	_spawn_queue.clear()
	_spawn_index = 0
	_spawn_timer = 0.0
	_current_wave = {}
	_pending_rewards.clear()
	cleared_waves = 0

## Zero denotes an unbounded total. Presenters use the map's Endless flag to label it.
func total() -> int:
	return 0 if _endless else _waves.size()

func is_active() -> bool:
	return not _pending_rewards.is_empty()

func can_start() -> bool:
	return spawn_done() and has_more()

func start_next() -> Dictionary:
	if not can_start(): return {}
	wave_index += 1
	_current_wave = _waves[wave_index] if wave_index < _waves.size() else TDLevelLibrary.generated_wave(wave_index + 1)
	_spawn_queue = _build_spawn_queue(_current_wave)
	_spawn_index = 0
	_spawn_timer = 0.0
	_pending_rewards[wave_index] = int(_current_wave.get("reward", 0))
	return _current_wave

func _build_spawn_queue(wave: Dictionary) -> Array[Dictionary]:
	var queue: Array[Dictionary] = []
	var groups: Array = wave.get("groups", [])
	if groups.is_empty(): groups = [wave]
	for group: Dictionary in groups:
		var boss: bool = bool(group.get("boss", false))
		for _i: int in maxi(0, int(group.get("count", 1))):
			queue.append({"rarity": int(group.get("rarity", Constants.Rarity.COMMON)), "boss": boss,
				"hp_mult": float(wave.get("hp_mult", 1.0)), "wave_index": wave_index,
				"speed": float(group.get("speed", 1.0 if boss else 1.7)) * float(wave.get("speed_mult", 1.0))})
	return queue

func current_wave() -> Dictionary:
	return _current_wave

func tick(delta: float) -> Dictionary:
	if spawn_done(): return {}
	_spawn_timer -= delta
	if _spawn_timer > 0.0: return {}
	var spec: Dictionary = _spawn_queue[_spawn_index]
	_spawn_index += 1
	_spawn_timer += maxf(1.0 / 60.0, float(_current_wave.get("interval", 1.0)))
	return spec

func spawn_done() -> bool:
	return _spawn_index >= _spawn_queue.size()

## Living creep counts are supplied by the engine, keyed by their originating wave.
func collect_cleared_rewards(living: Dictionary) -> Array[int]:
	var rewards: Array[int] = []
	for index: int in _pending_rewards.keys():
		if index == wave_index and not spawn_done(): continue
		if int(living.get(index, 0)) > 0: continue
		rewards.append(int(_pending_rewards[index]))
		_pending_rewards.erase(index)
		cleared_waves += 1
	return rewards

func has_more() -> bool:
	return _endless or wave_index + 1 < _waves.size()
