## Namespaced keyboard, controller and touch actions normalized into fighter intent.
## Jump is independent from up-aim; down remains both drop/fast-fall and down-aim.
## Edges are sampled once per physics tick, including hit-stop. Modal reset suppresses
## held buttons until release. Rebinding and pad deadzones belong to MiniGameSettings.
class_name IBPlayerInput
extends RefCounted

## Movement axis this frame (-1 left, +1 right, 0 none).
var move_x: float = 0.0
## Edge-triggered jump request (true only on the frame W goes down).
var jump_pressed: bool = false
var jump_held := false
## Held Down aims/fast-falls; a brief tap and release drops through one-way platforms.
var down_held: bool = false
## Held this frame: up — the independent "up" attack-direction modifier.
var up_held: bool = false

## Edge-triggered attack requests (true only on the frame the key goes down).
var weak_pressed: bool = false
var strong_pressed: bool = false
var special_pressed: bool = false
var special_held := false

const TAUNT_ACTIONS: Array[StringName] = [&"brawl_taunt_up", &"brawl_taunt_right", &"brawl_taunt_down", &"brawl_taunt_left"]
var taunt_pressed := 0
var _taunt_bits := 0
## Held this frame: the strong button (K). The strong attack is a chargeable smash — held = wind up for more
## power, released (or auto at full charge) = swing.
var strong_held: bool = false
## Held Shield raises the bubble; its separate press edge also buffers an impact tech.
var shield_held: bool = false
## Edge-triggered dodge (Shift): the fighter picks roll / spot-dodge / air-dodge from the held direction
## + grounded state.
var dodge_pressed: bool = false
## Edge-triggered grab (I): a short-range catch that beats the shield and throws (loses to a faster attack).
var grab_pressed: bool = false

## Deliberate recovery gestures, shared by keyboard/pad/touch (AI supplies the same intents).
const GESTURE_PRESS := 0.55
const GESTURE_RELEASE := 0.25
var up_pressed := false
var down_pressed := false
var shield_pressed := false
var horizontal_pressed := 0
var _up_latched := false
var _down_latched := false
var _horizontal_latched := 0
var _prev_shield := false

## Previous-frame key states for edge detection.
var _prev_jump: bool = false
var _prev_weak: bool = false
var _prev_special: bool = false
var _prev_strong: bool = false
var _prev_dodge: bool = false
var _prev_grab: bool = false


## Sample the keyboard into this frame's intent. Call once per physics frame before the fighter consumes it.
func poll() -> void:
	move_x = _horizontal_axis()

	var up_strength := _strength(&"brawl_aim_up")
	var down_strength := _strength(&"brawl_drop")
	up_held = up_strength >= GESTURE_RELEASE
	down_held = down_strength >= GESTURE_RELEASE

	var jump_now: bool = _pressed(&"brawl_jump")
	jump_pressed = jump_now and not _prev_jump
	_prev_jump = jump_now
	jump_held = jump_now

	var weak_now: bool = _pressed(&"brawl_attack_weak")
	weak_pressed = weak_now and not _prev_weak
	_prev_weak = weak_now

	var special_now: bool = _pressed(&"brawl_special")
	special_pressed = special_now and not _prev_special
	_prev_special = special_now
	special_held = special_now

	var strong_now: bool = _pressed(&"brawl_attack_strong")
	strong_pressed = strong_now and not _prev_strong
	strong_held = strong_now
	_prev_strong = strong_now

	var dodge_now: bool = _pressed(&"brawl_dodge")
	dodge_pressed = dodge_now and not _prev_dodge
	_prev_dodge = dodge_now

	var grab_now: bool = _pressed(&"brawl_grab")
	grab_pressed = grab_now and not _prev_grab
	_prev_grab = grab_now

	shield_held = _pressed(&"brawl_shield")
	shield_pressed = shield_held and not _prev_shield
	_prev_shield = shield_held
	_sample_recovery_axes(down_strength, move_x, up_strength)
	var taunts := _held_taunts()
	var edges := taunts & ~_taunt_bits
	_taunt_bits = taunts
	taunt_pressed = 0
	for i: int in TAUNT_ACTIONS.size():
		if edges & (1 << i):
			taunt_pressed = i + 1
			break


func _held_taunts() -> int:
	var bits := 0
	for i: int in TAUNT_ACTIONS.size():
		if _pressed(TAUNT_ACTIONS[i]):
			bits |= 1 << i
	return bits


func _strength(action: StringName) -> float:
	return Input.get_action_strength(action)


func _pressed(action: StringName) -> bool:
	return _strength(action) > 0.0


func _horizontal_axis() -> float:
	return _strength(&"brawl_move_right") - _strength(&"brawl_move_left")


func _sample_recovery_axes(down_strength: float, horizontal: float, up_strength := 0.0) -> void:
	if up_strength < GESTURE_RELEASE:
		_up_latched = false
	up_pressed = up_strength >= GESTURE_PRESS and not _up_latched
	if up_pressed:
		_up_latched = true
	down_pressed = false
	horizontal_pressed = 0
	if down_strength < GESTURE_RELEASE: _down_latched = false
	if down_strength >= GESTURE_PRESS and not _down_latched:
		_down_latched = true
		down_pressed = true
	if absf(horizontal) < GESTURE_RELEASE or signi(_horizontal_latched) != int(signf(horizontal)):
		_horizontal_latched = 0
	if absf(horizontal) >= GESTURE_PRESS and _horizontal_latched == 0:
		_horizontal_latched = int(signf(horizontal))
		horizontal_pressed = _horizontal_latched


## The attack direction the player is aiming this frame: up wins, then down, else side (neutral).
## Returns an IBFighter.AttackDir value (kept as an int so this RefCounted needn't import the fighter).
func attack_direction() -> int:
	# 0 = SIDE, 1 = UP, 2 = DOWN (must match IBFighter.AttackDir).
	if up_held:
		return 1
	if down_held:
		return 2
	return 0


## Aim for the sampled Special edge. Remote input carries the aim from the press
## even if the direction has been released by the time the host consumes it.
func special_aim() -> Vector2:
	return Vector2(float(attack_direction()), move_x)


## Suppress edges from buttons held across modal suspension until released.
func reset() -> void:
	move_x = 0.0
	up_pressed = false
	down_pressed = false
	shield_pressed = false
	horizontal_pressed = 0
	_prev_shield = _pressed(&"brawl_shield")
	_up_latched = _strength(&"brawl_aim_up") >= GESTURE_RELEASE
	_down_latched = _strength(&"brawl_drop") >= GESTURE_RELEASE
	var horizontal := _horizontal_axis()
	_horizontal_latched = int(signf(horizontal)) if absf(horizontal) >= GESTURE_RELEASE else 0
	jump_pressed = false
	jump_held = false
	weak_pressed = false
	strong_pressed = false
	special_pressed = false
	special_held = false
	taunt_pressed = 0
	_taunt_bits = _held_taunts()
	dodge_pressed = false
	grab_pressed = false
	strong_held = false
	shield_held = false
	down_held = false
	up_held = false
	_prev_jump = _pressed(&"brawl_jump")
	_prev_weak = _pressed(&"brawl_attack_weak")
	_prev_strong = _pressed(&"brawl_attack_strong")
	_prev_special = _pressed(&"brawl_special")
	_prev_dodge = _pressed(&"brawl_dodge")
	_prev_grab = _pressed(&"brawl_grab")
