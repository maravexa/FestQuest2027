## CharacterMotor — the shared third-person locomotion core for any CharacterBody3D humanoid.
##
## Factored out of the FF27 overworld player controller so the SAME walk / sprint / crouch / jump /
## dodge-roll / gravity feel and HumanoidAnimator driving can back both the overworld player and the
## Icon Arena shooter pawn (and any future 3D unit). It is a plain RefCounted helper — NOT a Node — so
## a caller owns one and drives it from its own `_physics_process`; the motor never reaches up into a
## scene tree, autoload, or game system. Game-specific behaviour (the overworld's water / horse / build
## modes, the shooter's weapons / camera) stays in the caller and layers on top.
##
## What the motor owns (the genuinely reusable slice):
##   - asymmetric jump gravity (rise vs fall) for a snappy, non-floaty hop
##   - sprint with a per-frame stamina drain, crouch (speed + optional model squash), dodge roll
##   - velocity from a world-space move direction + slope/floor-snap config on the body
##   - turning a "facing node" toward the movement heading (free third-person) OR a fixed aim yaw
##     (over-the-shoulder / first-person shooter), selectable via `facing_mode`
##   - feeding the locomotion state to a HumanoidAnimator each frame (null-safe for primitive bodies)
##
## Stamina is injected, not assumed: `get_stamina` / `spend_stamina` default to "unlimited" (so an
## arcade shooter sprints freely) and the overworld points them at PlayerVitals. Tuning fields all
## default to the overworld's hand-tuned constants, so a fresh motor already feels like the overworld.
##
## Per-frame contract (the caller does this from its physics step):
##     motor.aim_yaw = camera_yaw            # only used in AIM facing mode
##     motor.sitting = mounted               # context flags forwarded to the animator
##     motor.step(world_move_dir, sprint, crouch, jump_pressed, delta)
##     motor.sync_animator(delta)            # drives the HumanoidAnimator (call after any movement path)
## `world_move_dir` is the already-resolved, camera-relative horizontal direction (Vector3, y≈0, zero
## when idle) — the caller computes it because the overworld uses its camera gimbal while the shooter
## uses the aim yaw. Roll is a one-shot: `motor.try_roll(dir)` (spends stamina, locks movement for
## `roll_duration`); `step()` plays it out and ignores the move input until it ends.
class_name CharacterMotor
extends RefCounted

## Which way the body turns: toward where it is MOVING (free third-person look) or toward a fixed
## AIM yaw the caller feeds in (shooter — the body always faces the crosshair and strafes).
enum FacingMode { MOVEMENT, AIM }

# --- tuning (defaults mirror the FF27 overworld player controller) ---
## Base walk speed (m/s) before sprint / crouch / per-frame multipliers.
var move_speed: float = 7.0
## Sprint speed multiplier applied to move_speed while sprinting.
var sprint_multiplier: float = 5.0
## Rise gravity (m/s²); the fall is multiplied so the jump arc doesn't float (see fall_gravity_mult).
var gravity: float = 18.0
var fall_gravity_mult: float = 1.6
## Jump launch speed (m/s), from the ground only.
var jump_velocity: float = 7.2
## Horizontal velocity smoothing (m/s²): ground accel/decel give the movement a little momentum instead
## of snapping; air uses a weaker rate so mid-air steering (air control) has less authority and momentum
## carries through a jump. High defaults keep ground movement responsive.
var ground_accel: float = 80.0
var ground_decel: float = 90.0
var air_accel: float = 25.0
## Jump feel: coyote grace (still jump just after walking off a ledge) and input buffering (a jump
## pressed just before landing fires on touchdown), in seconds.
var coyote_time: float = 0.12
var jump_buffer_time: float = 0.12
## Crouch: speed multiplier + optional model squash (scale.y / drop) applied to crouch_node.
var crouch_speed_mult: float = 0.5
var crouch_model_scale: float = 0.5
var crouch_model_drop: float = -0.3
## Dodge roll: locked horizontal speed (m/s) and how long the roll + clip lock lasts (s).
var roll_speed: float = 9.0
var roll_duration: float = 0.6
## How fast the facing node eases toward the movement heading (MOVEMENT mode).
var rotation_speed: float = 10.0
## How fast the facing node snaps to the aim yaw (AIM mode) — a stiffer lerp than free look.
var aim_turn_lerp: float = 18.0
## Floor handling pushed onto the body in setup().
var floor_max_angle_deg: float = 50.0
var floor_snap_length: float = 0.5

# --- stamina costs (only spent through the hooks below; free when the hooks are the defaults) ---
var jump_stamina_cost: int = 15
var roll_stamina_cost: int = 18
var sprint_stamina_drain: float = 22.0   # stamina/sec while sprinting

# --- per-frame context the caller sets before step() (defaults = a plain on-foot frame) ---
## Extra speed multiplier for transient states the caller models itself (e.g. wading). 1.0 = none.
var speed_mult: float = 1.0
## Gate flags: a caller can forbid sprint / crouch this frame (e.g. crouch suppressed while mounted).
var allow_sprint: bool = true
var allow_crouch: bool = true
## Forwarded to the animator each frame (the caller owns these states; the motor only relays them).
var swimming: bool = false
var sitting: bool = false
var boating: bool = false   # steering a boat — plays the lantern idle (takes priority over sitting)

# --- facing ---
var facing_mode: FacingMode = FacingMode.MOVEMENT
## Target body yaw (radians) used in AIM mode — set it from the camera each frame.
var aim_yaw: float = 0.0

# --- stamina hooks (Callables; defaults = unlimited). The overworld points these at PlayerVitals. ---
## get_stamina() -> int : current stamina (sprint is gated on > 0). Default returns 1 (always able).
var get_stamina: Callable = Callable()
## spend_stamina(amount: int) -> bool : try to spend; returns false (and spends nothing) if short.
var spend_stamina: Callable = Callable()

# --- wiring (set in setup) ---
var body: CharacterBody3D = null
## The Node3D rotated to face movement/aim. For the overworld this is the child PlayerModel (the body
## itself never rotates); for the shooter it is the pawn body (so strafing is relative to the aim).
var facing_node: Node3D = null
## The Node3D squashed while crouching. Pass a model node to enable the crouch squash; leave null to
## skip it (e.g. a primitive shooter pawn, or a caller that draws the crouch itself). NEVER point this
## at the body when the body is also the facing node — scaling a CharacterBody3D squashes its collider.
var crouch_node: Node3D = null
## The HumanoidAnimator to drive, or null for a primitive body (every animator hook is null-checked).
var animator: HumanoidAnimator = null

# --- runtime ---
var _crouching: bool = false
var _sprint_accum: float = 0.0      # fractional sprint-stamina spend carried between frames
var _roll_timer: float = 0.0        # seconds left in the active dodge roll (0 = not rolling)
var _roll_dir: Vector3 = Vector3.FORWARD
var _coyote_timer: float = 0.0      # grace window (s) to still jump after leaving the ground
var _jump_buffer_timer: float = 0.0 # buffered jump input (s) so a press just before landing fires


func _init() -> void:
	# Default the stamina hooks to "unlimited" so a motor works with zero wiring (the shooter case).
	get_stamina = Callable(self, "_unlimited_stamina")
	spend_stamina = Callable(self, "_free_spend")


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Wire the motor to a body + the node it turns + the animator (+ the node to squash on crouch, or
## null for no squash). Applies the slope / floor-snap config to the body.
func setup(body_ref: CharacterBody3D, facing_ref: Node3D, animator_ref: HumanoidAnimator, crouch_ref: Node3D = null) -> void:
	body = body_ref
	facing_node = facing_ref
	animator = animator_ref
	crouch_node = crouch_ref
	if body != null:
		body.floor_snap_length = floor_snap_length
		body.floor_max_angle = deg_to_rad(floor_max_angle_deg)
		body.floor_block_on_wall = false


# ---------------------------------------------------------------------------
# Per-frame movement
# ---------------------------------------------------------------------------

## Advance one physics frame. `world_move_dir` is the desired horizontal travel direction in WORLD
## space (y ignored, zero when there's no input). `want_sprint` / `want_crouch` are the held intents;
## `jump_pressed` is the edge (just-pressed) this frame. Handles an in-progress roll first, then
## crouch, speed, gravity/jump, velocity, facing, and move_and_slide. Does NOT touch the animator —
## the caller calls sync_animator() afterwards (so every movement path animates uniformly).
func step(world_move_dir: Vector3, want_sprint: bool, want_crouch: bool, jump_pressed: bool, delta: float) -> void:
	if body == null:
		return

	# A dodge roll owns the body: lock horizontal travel to the roll direction, still apply gravity.
	if _roll_timer > 0.0:
		_roll_timer -= delta
		if not body.is_on_floor():
			body.velocity.y -= gravity * delta
		body.velocity.x = _roll_dir.x * roll_speed
		body.velocity.z = _roll_dir.z * roll_speed
		body.move_and_slide()
		return

	_apply_crouch(want_crouch and allow_crouch)

	# Resolve horizontal speed: sprint (gated by stamina), then crouch, then the per-frame multiplier.
	# Sprint only applies — and only drains stamina — while actually moving (holding sprint while idle
	# costs nothing), matching the overworld feel.
	var moving: bool = world_move_dir.length_squared() > 0.0001
	var speed: float = move_speed
	var can_sprint: bool = moving and want_sprint and allow_sprint and not _crouching and int(get_stamina.call()) > 0
	if can_sprint:
		speed *= sprint_multiplier
		_spend_sprint_stamina(delta)
	else:
		_sprint_accum = 0.0
	if _crouching:
		speed *= crouch_speed_mult
	speed *= speed_mult

	# Coyote-time (grace to jump just after walking off a ledge) + jump buffering (a jump pressed just
	# before landing fires on touchdown). Tracked each frame from the grounded state and the input edge.
	var on_floor: bool = body.is_on_floor()
	_coyote_timer = coyote_time if on_floor else maxf(_coyote_timer - delta, 0.0)
	_jump_buffer_timer = jump_buffer_time if jump_pressed else maxf(_jump_buffer_timer - delta, 0.0)

	# Gravity (asymmetric so the jump doesn't hang).
	if not on_floor:
		var g: float = gravity
		if body.velocity.y < 0.0:
			g *= fall_gravity_mult
		body.velocity.y -= g * delta
	# Jump: from the ground OR within the coyote window, with a pressed/buffered input, stamina allowing.
	if (on_floor or _coyote_timer > 0.0) and _jump_buffer_timer > 0.0 and bool(spend_stamina.call(jump_stamina_cost)):
		body.velocity.y = jump_velocity
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0

	# Horizontal velocity eased toward the target (accel/decel) for a little momentum; airborne uses a
	# weaker rate (air control) so you can still steer mid-jump but with less authority + carry momentum.
	var planar: Vector2 = Vector2(world_move_dir.x, world_move_dir.z)
	if planar.length() > 1.0:
		planar = planar.normalized()
	var target_h: Vector2 = planar * speed
	var cur_h: Vector2 = Vector2(body.velocity.x, body.velocity.z)
	var rate: float = air_accel if not on_floor else (ground_accel if target_h.length_squared() > 0.0001 else ground_decel)
	cur_h = cur_h.move_toward(target_h, rate * delta)
	body.velocity.x = cur_h.x
	body.velocity.z = cur_h.y

	_apply_facing(world_move_dir, delta)
	body.move_and_slide()


## Turn the facing node: toward the aim yaw in AIM mode (always, even idle — a shooter faces its
## crosshair); toward the movement heading in MOVEMENT mode (only while actually moving).
func _apply_facing(world_move_dir: Vector3, delta: float) -> void:
	if facing_node == null:
		return
	if facing_mode == FacingMode.AIM:
		facing_node.rotation.y = lerp_angle(facing_node.rotation.y, aim_yaw, clampf(aim_turn_lerp * delta, 0.0, 1.0))
		return
	if world_move_dir.length_squared() > 0.0001:
		var target: float = atan2(world_move_dir.x, world_move_dir.z)
		facing_node.rotation.y = lerp_angle(facing_node.rotation.y, target, rotation_speed * delta)


## Drive the HumanoidAnimator from the body's current velocity + grounded state + context flags.
## Call once per frame after the movement step (and after the caller's own swim/fly move_and_slide).
## No-op when the body has no animator (a primitive model).
func sync_animator(delta: float) -> void:
	if animator == null or body == null:
		return
	animator.set_crouching(_crouching)
	animator.set_swimming(swimming)
	animator.set_sitting(sitting)
	animator.set_boating(boating)
	var planar_speed: float = Vector2(body.velocity.x, body.velocity.z).length()
	animator.tick(planar_speed, body.is_on_floor(), body.velocity.y, delta)


# ---------------------------------------------------------------------------
# Crouch / roll
# ---------------------------------------------------------------------------

## Apply or clear the crouch pose (only on a state change). Squashes crouch_node to half height and
## drops it so the feet stay grounded; records the state so step() halves the speed and the animator
## plays the crouch variant. The squash is skipped when crouch_node is null (caller draws it itself).
func _apply_crouch(want: bool) -> void:
	if want == _crouching:
		return
	_crouching = want
	if crouch_node != null:
		crouch_node.scale.y = crouch_model_scale if want else 1.0
		crouch_node.position.y = crouch_model_drop if want else 0.0


## Force the crouch off immediately (e.g. before the overworld lifts the rider onto a horse, so the
## squash/drop doesn't fight the mount transform). Safe to call when not crouched.
func cancel_crouch() -> void:
	_apply_crouch(false)


func is_crouching() -> bool:
	return _crouching


## Begin a dodge roll if stamina allows: spends the roll cost, locks movement to `roll_dir` (or the
## current facing when `roll_dir` is zero) for roll_duration, snaps the facing node to it, and fires
## the ROLL action on the animator. Returns true if the roll started. Caller gates the valid states
## (on foot, grounded, not already rolling — though a re-entrant call is rejected here too).
func try_roll(roll_dir: Vector3) -> bool:
	if _roll_timer > 0.0:
		return false
	if not bool(spend_stamina.call(roll_stamina_cost)):
		return false
	var d: Vector3 = roll_dir
	d.y = 0.0
	if d.length_squared() <= 0.0001:
		d = _facing_forward()
	d = d.normalized()
	_roll_dir = d
	_roll_timer = roll_duration
	if facing_node != null:
		facing_node.rotation.y = atan2(d.x, d.z)
	if animator != null:
		animator.request_action(HumanoidClipMap.ROLL, roll_duration)
	return true


func is_rolling() -> bool:
	return _roll_timer > 0.0


## The flat forward vector of the facing node (its model faces -Z at yaw 0, so forward = (sin, 0, cos)).
func _facing_forward() -> Vector3:
	if facing_node == null:
		return Vector3.FORWARD
	var y: float = facing_node.rotation.y
	return Vector3(sin(y), 0.0, cos(y))


# ---------------------------------------------------------------------------
# Stamina
# ---------------------------------------------------------------------------

## Spend the sprint drain for this frame, carrying the fractional remainder so a small per-frame cost
## isn't lost to int truncation. The caller already confirmed there is stamina to spend.
func _spend_sprint_stamina(delta: float) -> void:
	_sprint_accum += sprint_stamina_drain * delta
	var whole: int = int(_sprint_accum)
	if whole > 0:
		_sprint_accum -= float(whole)
		spend_stamina.call(whole)


# Default hooks: unlimited stamina (an arcade shooter never tires). Overridden by the overworld.
func _unlimited_stamina() -> int:
	return 1


func _free_spend(_amount: int) -> bool:
	return true
