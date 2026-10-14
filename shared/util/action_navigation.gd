## Cardinal action navigation with analog deadzone, immediate direction changes and held cadence.
class_name ActionNavigation
extends RefCounted

const INITIAL_DELAY: float = 0.32
const REPEAT_DELAY: float = 0.11
var _direction := Vector2i.ZERO
var _remaining: float = 0.0
var _require_neutral: bool = false

func reset() -> void:
	_direction = Vector2i.ZERO
	_remaining = 0.0
	_require_neutral = true

func step(delta: float) -> Vector2i:
	return sample(Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down", 0.35), delta)

func sample(axis: Vector2, delta: float) -> Vector2i:
	if axis.length() <= 0.35:
		_direction = Vector2i.ZERO
		_require_neutral = false
		return Vector2i.ZERO
	if _require_neutral: return Vector2i.ZERO
	var direction := Vector2i(signi(int(signf(axis.x))), 0) if absf(axis.x) >= absf(axis.y) else Vector2i(0, signi(int(signf(axis.y))))
	if direction != _direction:
		_direction = direction
		_remaining = INITIAL_DELAY
		return direction
	_remaining -= delta
	if _remaining > 0.0: return Vector2i.ZERO
	_remaining = REPEAT_DELAY
	return direction
