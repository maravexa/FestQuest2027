## IBPlayerInput — reads the keyboard each frame into a flat intent struct for an IBFighter.
##
## Keeps raw input out of the fighter so the fighter's _physics_process is just "consume intent". The
## Rebindable controls read the brawl_* actions seeded by MiniGameSettings. The movement actions
## (jump/drop = up/down) double as the attack DIRECTION
## modifier: an attack with up held aims up, with down held aims down, otherwise side (neutral).
##
## Controls (single local player; a second fighter is AI in the bootstrap):
##   A / D            move left / right
##   W                jump (press again in the air → double jump)
##   S                drop / aim attacks downward
##   J                weak attack (neutral jab — alternates jab / cross)
##   K                strong attack (commit a melee hook; vulnerable during it)
##   L                special (elemental)
##   Space            raise the bubble shield (only up while held)
##   Shift            dodge (roll if a direction is held, spot-dodge in place, air-dodge in the air)
##   I                grab (beats shield, throws; loses to a faster attack)
## The attack/throw direction is taken from W (up) / S (down) held at the moment it fires; neutral = side.
class_name IBPlayerInput
extends RefCounted

## Movement axis this frame (-1 left, +1 right, 0 none).
var move_x: float = 0.0
## Edge-triggered jump request (true only on the frame W goes down).
var jump_pressed: bool = false
## Held this frame: down (S) — used both for fast-fall and as the "down" attack-direction modifier.
var down_held: bool = false
## Held this frame: up (W) — the "up" attack-direction modifier (W is also the jump key; held counts as up-aim).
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

	up_held = Input.is_action_pressed(&"brawl_jump")
	down_held = Input.is_action_pressed(&"brawl_drop")

	var jump_now: bool = up_held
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


## The attack direction the player is aiming this frame: up (W) wins, then down (S), else side (neutral).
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
