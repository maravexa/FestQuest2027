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
## Held this frame: down — used both for fast-fall and as the "down" attack-direction modifier.
var down_held: bool = false
## Held this frame: up — the independent "up" attack-direction modifier.
var up_held: bool = false

## Edge-triggered attack requests (true only on the frame the key goes down).
var weak_pressed: bool = false
var strong_pressed: bool = false
var special_pressed: bool = false
## Held this frame: the strong button (K). The strong attack is a chargeable smash — held = wind up for more
## power, released (or auto at full charge) = swing.
var strong_held: bool = false
## Held this frame: the shield button (Space). The shield bubble is only raised while this is down.
var shield_held: bool = false
## Edge-triggered dodge (Shift): the fighter picks roll / spot-dodge / air-dodge from the held direction
## + grounded state.
var dodge_pressed: bool = false
## Edge-triggered grab (I): a short-range catch that beats the shield and throws (loses to a faster attack).
var grab_pressed: bool = false

## Previous-frame key states for edge detection.
var _prev_jump: bool = false
var _prev_weak: bool = false
var _prev_special: bool = false
var _prev_strong: bool = false
var _prev_dodge: bool = false
var _prev_grab: bool = false


## Sample the keyboard into this frame's intent. Call once per physics frame before the fighter consumes it.
func poll() -> void:
	move_x = Input.get_axis(&"brawl_move_left", &"brawl_move_right")

	up_held = Input.is_action_pressed(&"brawl_aim_up")
	down_held = Input.is_action_pressed(&"brawl_drop")

	var jump_now: bool = Input.is_action_pressed(&"brawl_jump")
	jump_pressed = jump_now and not _prev_jump
	_prev_jump = jump_now

	var weak_now: bool = Input.is_action_pressed(&"brawl_attack_weak")
	weak_pressed = weak_now and not _prev_weak
	_prev_weak = weak_now

	var special_now: bool = Input.is_action_pressed(&"brawl_special")
	special_pressed = special_now and not _prev_special
	_prev_special = special_now

	var strong_now: bool = Input.is_action_pressed(&"brawl_attack_strong")
	strong_pressed = strong_now and not _prev_strong
	strong_held = strong_now
	_prev_strong = strong_now

	var dodge_now: bool = Input.is_action_pressed(&"brawl_dodge")
	dodge_pressed = dodge_now and not _prev_dodge
	_prev_dodge = dodge_now

	var grab_now: bool = Input.is_action_pressed(&"brawl_grab")
	grab_pressed = grab_now and not _prev_grab
	_prev_grab = grab_now

	shield_held = Input.is_action_pressed(&"brawl_shield")


## The attack direction the player is aiming this frame: up wins, then down, else side (neutral).
## Returns an IBFighter.AttackDir value (kept as an int so this RefCounted needn't import the fighter).
func attack_direction() -> int:
	# 0 = SIDE, 1 = UP, 2 = DOWN (must match IBFighter.AttackDir).
	if up_held:
		return 1
	if down_held:
		return 2
	return 0


## Suppress edges from buttons held across modal suspension until released.
func reset() -> void:
	move_x = 0.0
	jump_pressed = false
	weak_pressed = false
	strong_pressed = false
	special_pressed = false
	dodge_pressed = false
	grab_pressed = false
	strong_held = false
	shield_held = false
	down_held = false
	up_held = false
	_prev_jump = Input.is_action_pressed(&"brawl_jump")
	_prev_weak = Input.is_action_pressed(&"brawl_attack_weak")
	_prev_strong = Input.is_action_pressed(&"brawl_attack_strong")
	_prev_special = Input.is_action_pressed(&"brawl_special")
	_prev_dodge = Input.is_action_pressed(&"brawl_dodge")
	_prev_grab = Input.is_action_pressed(&"brawl_grab")
