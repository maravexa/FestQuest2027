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
var _waves: Array = []
var wave_index: int = -1
var _wave_active: bool = false
var _spawn_remaining: int = 0
var _spawn_timer: float = 0.0
var _current_wave: Dictionary = {}

## (Re)initialises the director for a level's wave table.
func setup(waves: Array) -> void:
	_waves = waves
	wave_index = -1
	_wave_active = false
	_spawn_remaining = 0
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
	_spawn_remaining = int(_current_wave.get("count", 1))
	_spawn_timer = 0.0
	_wave_active = true
	return _current_wave

## The wave currently spawning (or the most recent one).
func current_wave() -> Dictionary:
	return _current_wave

## Advances the spawn timer by delta; returns true exactly once each time a creep is due (consuming
## one from the wave's remaining count). The engine creates the creep on a true result.
func tick(delta: float) -> bool:
	if not _wave_active or _spawn_remaining <= 0:
		return false
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_remaining -= 1
		_spawn_timer = float(_current_wave.get("interval", 1.0))
		return true
	return false

## True once every creep in the active wave has been released (none left to spawn).
func spawn_done() -> bool:
	return _spawn_remaining <= 0

## Marks the active wave cleared and returns its completion reward (essence).
func mark_cleared() -> int:
	_wave_active = false
	return int(_current_wave.get("reward", 0))

## True when more waves remain after the current one.
func has_more() -> bool:
	return (wave_index + 1) < _waves.size()
