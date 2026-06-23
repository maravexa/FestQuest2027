## TDWaveDirector — schedules IconsTD wave spawns: the wave queue, the active wave, and the
## per-creep spawn cadence.
##
## A pure scheduler: it owns WHICH wave is running and WHEN the next creep should be released, but
## not the creeps themselves nor win/lose — TDEngine spawns the creep when tick() says so and owns
## the board + outcomes. Splitting the queue/timing out of the engine keeps the spawn rules in one
## small place, which is where new wave shapes (bursts, mixed rarities, timed bosses) would land.
class_name TDWaveDirector
extends RefCounted

## The wave dictionaries (see TDLevelLibrary schema). Index -1 means no wave has started yet.
##
## A wave is a SEQUENCE of spawn groups (so an "icon wave" can spawn minions and then a few icons):
##   { hp_mult, interval, reward, groups: [ {rarity, count, boss}, … ] }
## A legacy flat wave ({rarity, count, boss, …} with no `groups`) is read as a single group, so old
## authored maps keep working. start_next() flattens the active wave into a per-creep spawn queue.
var _waves: Array = []
var wave_index: int = -1
var _wave_active: bool = false
## The flattened per-creep spawn order for the active wave, and how many have been released.
var _spawn_queue: Array[Dictionary] = []
var _spawn_index: int = 0
var _spawn_timer: float = 0.0
var _current_wave: Dictionary = {}

## (Re)initialises the director for a level's wave table.
func setup(waves: Array) -> void:
	_waves = waves
	wave_index = -1
	_wave_active = false
	_spawn_queue = []
	_spawn_index = 0
	_spawn_timer = 0.0
	_current_wave = {}

func total() -> int:
	return _waves.size()

func is_active() -> bool:
	return _wave_active

## True when the next wave may be launched (idle between waves, and more remain).
func can_start() -> bool:
	return not _wave_active and (wave_index + 1) < _waves.size()

## Starts the next wave and returns its dict, or an empty dict if none can start.
func start_next() -> Dictionary:
	if not can_start():
		return {}
	wave_index += 1
	_current_wave = _waves[wave_index]
	_spawn_queue = _build_spawn_queue(_current_wave)
	_spawn_index = 0
	_spawn_timer = 0.0
	_wave_active = true
	return _current_wave

## Flattens a wave's groups into one creep-spec per creep, in spawn order (group 0's creeps first, …).
## Each spec carries the wave-wide hp_mult so the engine can scale durability at spawn.
func _build_spawn_queue(wave: Dictionary) -> Array[Dictionary]:
	var queue: Array[Dictionary] = []
	var hp_mult: float = float(wave.get("hp_mult", 1.0))
	var groups: Array = wave.get("groups", [])
	if groups.is_empty():
		# Legacy flat wave — treat the whole wave as a single group.
		groups = [{
			"rarity": wave.get("rarity", Constants.Rarity.COMMON),
			"count": wave.get("count", 1),
			"boss": wave.get("boss", false),
		}]
	for g: Dictionary in groups:
		var rarity: int = int(g.get("rarity", Constants.Rarity.COMMON))
		var boss: bool = bool(g.get("boss", false))
		var count: int = maxi(0, int(g.get("count", 0)))
		for _i: int in count:
			queue.append({"rarity": rarity, "boss": boss, "hp_mult": hp_mult})
	return queue

## The wave currently spawning (or the most recent one).
func current_wave() -> Dictionary:
	return _current_wave

## Advances the spawn timer by delta; returns the next creep's spec dict each time one is due (else an
## empty dict). The engine creates the creep from the returned spec.
func tick(delta: float) -> Dictionary:
	if not _wave_active or _spawn_index >= _spawn_queue.size():
		return {}
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		var spec: Dictionary = _spawn_queue[_spawn_index]
		_spawn_index += 1
		_spawn_timer = float(_current_wave.get("interval", 1.0))
		return spec
	return {}

## True once every creep in the active wave has been released (none left to spawn).
func spawn_done() -> bool:
	return _spawn_index >= _spawn_queue.size()

## Marks the active wave cleared and returns its completion reward (essence).
func mark_cleared() -> int:
	_wave_active = false
	return int(_current_wave.get("reward", 0))

## True when more waves remain after the current one.
func has_more() -> bool:
	return (wave_index + 1) < _waves.size()
