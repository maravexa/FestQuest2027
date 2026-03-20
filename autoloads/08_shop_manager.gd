## ShopManager — manages both Slithering Crescent shop instances with independent timers.
## FestQuest 2D shop uses Doubloons; FF27 3D shop uses Credits.
## Rotation is deterministic from seed (save/reload safe, invariant #6).
extends Node

## Rotation interval constants in seconds of in-game play time.
const FQ_ROTATION_INTERVAL: float = 1200.0   # ~20 min FQ play
const FF27_ROTATION_INTERVAL: float = 1800.0  # ~30 min FF27 play

## Accumulated in-game play time per layer (seconds).
var _fq_timer: float = 0.0
var _ff27_timer: float = 0.0

## Current rotation seeds (deterministic inventory, invariant #6).
var _fq_seed: int = 0
var _ff27_seed: int = 0

## Current rotation number per shop.
var _fq_rotation: int = 0
var _ff27_rotation: int = 0

# ---------------------------------------------------------------------------
# Timer advancement — call each process frame from the active layer
# ---------------------------------------------------------------------------

## Advance FestQuest shop timer by delta seconds (call only when FQ layer active).
func advance_fq_time(delta: float) -> void:
	_fq_timer += delta
	while _fq_timer >= FQ_ROTATION_INTERVAL:
		_fq_timer -= FQ_ROTATION_INTERVAL
		_fq_rotation += 1

## Advance FF27 shop timer by delta seconds (call only when FF27 layer active).
func advance_ff27_time(delta: float) -> void:
	_ff27_timer += delta
	while _ff27_timer >= FF27_ROTATION_INTERVAL:
		_ff27_timer -= FF27_ROTATION_INTERVAL
		_ff27_rotation += 1

# ---------------------------------------------------------------------------
# Rotation seed helpers
# ---------------------------------------------------------------------------

## Returns the deterministic seed for the current FQ shop rotation.
func get_fq_rotation_seed() -> int:
	return _fq_seed ^ (_fq_rotation * 0x9E3779B9)

## Returns the deterministic seed for the current FF27 shop rotation.
func get_ff27_rotation_seed() -> int:
	return _ff27_seed ^ (_ff27_rotation * 0x9E3779B9)

func serialize() -> Dictionary:
	return {
		"fq_timer": _fq_timer,
		"ff27_timer": _ff27_timer,
		"fq_seed": _fq_seed,
		"ff27_seed": _ff27_seed,
		"fq_rotation": _fq_rotation,
		"ff27_rotation": _ff27_rotation,
	}

func deserialize(data: Dictionary) -> void:
	_fq_timer = float(data.get("fq_timer", 0.0))
	_ff27_timer = float(data.get("ff27_timer", 0.0))
	_fq_seed = int(data.get("fq_seed", 0))
	_ff27_seed = int(data.get("ff27_seed", 0))
	_fq_rotation = int(data.get("fq_rotation", 0))
	_ff27_rotation = int(data.get("ff27_rotation", 0))
