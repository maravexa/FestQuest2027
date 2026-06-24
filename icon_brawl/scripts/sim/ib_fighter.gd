## IBFighter — a single Icon Brawl platform-fighter brawler (a CharacterBody3D constrained to XY).
##
## Derives all its base combat numbers from an Icon card via the shared IconUnitProfile (HP for the
## red-zone threshold, shield_base for the blue shield ring, attack for hit strength, the special's
## element), so it never re-implements the card→unit translation. Movement is a classic 2.5D platformer:
## horizontal run on X, gravity + jump on Y, Z pinned to 0. It supports a DOUBLE jump (the jump counter
## resets the moment the body lands), and three attacks — WEAK (fast jab), STRONG (charge-and-release,
## strength scaled by how long it was held), and SPECIAL (the card special's element) — each in three
## DIRECTIONS (up / down / side, side being the neutral default) that pick the hitbox offset + the
## humanoid animation state.
##
## Hitboxes are short Area3D pulses spawned in front of / above / below the fighter; whatever opposing
## fighter they overlap takes the hit (routed through its shield ring, then its damage-percent model,
## then knockback). The animator may be null for primitive models — every call is null-checked (mirrors
## EIUnit). The fighter is driven either by an IBPlayerInput (the local player) or a tiny built-in AI.
class_name IBFighter
extends CharacterBody3D

## Three attack directions; SIDE is the neutral default (matches IBPlayerInput.attack_direction()).
enum AttackDir { SIDE = 0, UP = 1, DOWN = 2 }
## Which attack a hitbox pulse came from (drives strength + which element/anim it used).
enum AttackKind { WEAK, STRONG, SPECIAL }
## The committed strong-attack state machine. NONE = free to act. HOOK = throwing the melee hook (no
## shield — vulnerable — while the hitbox is live). HOOK_REC = the recovery tempo pause after a clean
## hook. STUNNED = struck mid-hook (Hit Chest stagger), locked out for STRONG_STUN_TIME. While the
## phase is anything but NONE the fighter is rooted and cannot start another attack (no spamming).
enum StrongPhase { NONE, HOOK, HOOK_REC, STUNNED }

## Gravity (units/s^2) pulling the fighter down the Y axis.
const GRAVITY: float = 38.0
## Horizontal run speed (scaled a touch by the card's speed stat in setup).
const BASE_RUN_SPEED: float = 9.0
## Jump launch velocity (Y). The second (air) jump uses the same impulse.
const JUMP_VELOCITY: float = 16.0
## Max jumps before touching ground (2 = double jump).
const MAX_JUMPS: int = 2
## Fast-fall: extra downward pull while DOWN is held in the air.
const FAST_FALL_BONUS: float = 30.0
## Air horizontal control fraction (so air movement feels a little floatier than ground).
const AIR_CONTROL: float = 0.65
## Terminal downward speed so a long fall doesn't tunnel through thin platforms.
const MAX_FALL_SPEED: float = 45.0

## Weak jab: short lock, modest strength multiplier off the card's attack.
const WEAK_LOCK: float = 0.18
const WEAK_STRENGTH_MULT: float = 0.6
## The neutral jab alternates Punch Jab → Punch Cross while punches keep landing inside this window;
## a gap longer than this resets the next punch back to the jab.
const WEAK_CHAIN_WINDOW: float = 1.0
## Strong (committed melee hook): a flat heavy multiplier off the card's attack.
const STRONG_STRENGTH_MULT: float = 2.0
## The hook's active / vulnerable window — the fighter cannot shield and the hit lands during it.
const STRONG_HOOK_TIME: float = 0.45
## The recovery tempo pause played after a clean hook before the fighter can act again.
const STRONG_HOOK_REC_TIME: float = 0.40
## Stun (Hit Chest) when the fighter is struck mid-hook.
const STRONG_STUN_TIME: float = 0.5
## Special: elemental, a flat strong multiplier, longer lock (the "cast").
const SPECIAL_STRENGTH_MULT: float = 1.8
const SPECIAL_LOCK: float = 0.42
## Cooldown shared between the quick attacks (weak / special) so a held key doesn't machine-gun hitboxes.
const ATTACK_COOLDOWN: float = 0.22
## How long a hitbox pulse stays live (a single overlap window).
const HITBOX_LIFETIME: float = 0.12
## Reach of an attack hitbox from the fighter's torso.
const HITBOX_REACH: float = 1.3
const HITBOX_RADIUS: float = 1.0

# --- identity / derived stats ---
var definition: CardDefinition = null
var profile: IconUnitProfile = null
var is_player: bool = false
## Hit strength baseline (card attack). Each attack multiplies this.
var _attack_strength: float = 1.0
var _run_speed: float = BASE_RUN_SPEED
## The special attack's element (PHYSICAL when the card has no special).
var _special_element: int = Constants.ElementType.PHYSICAL

# --- runtime ---
## +1 facing right, -1 facing left (the side-attack + model yaw use it).
var _facing: int = 1
var _jumps_left: int = MAX_JUMPS
## Cooldown gating the quick attacks (weak / special) so a held key doesn't machine-gun hitboxes.
var _attack_cd: float = 0.0
## Neutral-jab combo: 0 → next punch is the jab, 1 → next punch is the cross. Reset to the jab whenever
## the chain window lapses. `_weak_chain_timer` counts down the window after each punch.
var _weak_combo_step: int = 0
var _weak_chain_timer: float = 0.0
## The committed strong-attack state machine (StrongPhase) + the seconds left in the current phase.
var _strong_phase: int = StrongPhase.NONE
var _strong_phase_time: float = 0.0
## True this frame while the shield button is held AND the fighter is free to shield (no committed move).
## Drives whether take_hit routes through the shield and whether the bubble ring is raised.
var _shield_active: bool = false
## Lives in the shared match world so it can find the opponent + the stage for KO checks.
var match_ctrl = null  # IBMatchController (untyped to avoid a cyclic class_name dependency)
var stage: IBStage = null

# --- visual / components ---
var _model: Node3D = null
var _animator: HumanoidAnimator = null
var _shield: IBShieldRing = null
var damage_model: IBDamageModel = null
## Input driver (player only); AI fighters leave this null and run _ai_tick instead.
var input: IBPlayerInput = null
## Simple AI retarget/attack jitter timer.
var _ai_cd: float = 0.0


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Configure the fighter from an Icon card. `player_owned` picks player input vs AI. `world_ctrl` is the
## IBMatchController (for opponent lookup) and `stage_ref` the IBStage (bounds / respawn).
func setup(card: CardDefinition, player_owned: bool, world_ctrl, stage_ref: IBStage) -> void:
	definition = card
	is_player = player_owned
	match_ctrl = world_ctrl
	stage = stage_ref

	profile = IconUnitProfile.from_card(card)
	_attack_strength = float(maxi(profile.attack, 1))
	_run_speed = BASE_RUN_SPEED + float(maxi(profile.speed, 1)) * 0.4
	var special: CardAbility = profile.get_special()
	_special_element = special.element if special != null else Constants.ElementType.PHYSICAL

	# Constrain to the XY plane: the body never moves in Z (we pin it each frame anyway).
	axis_lock_linear_z = true
	# Collide with solid platforms always; pass-through platforms are masked in only while falling.
	collision_layer = 0
	collision_mask = IBStage.LAYER_SOLID

	damage_model = IBDamageModel.new()
	damage_model.configure(profile.hp)

	if player_owned:
		input = IBPlayerInput.new()

	_build_visual()
	_build_body_collider()


func _build_visual() -> void:
	var built: Dictionary = IconUnitProfile.build_unit_visual(definition)
	_model = built.get("model", null)
	_animator = built.get("animator", null)  # ALWAYS null-check before driving it.
	if _model != null:
		add_child(_model)

	# The blue Smash-style shield bubble (sized from the card's defense).
	_shield = IBShieldRing.new()
	add_child(_shield)
	_shield.configure(profile.shield_base)

	_apply_facing()


## A capsule body collider so the fighter rests on platforms. Low tessellation per the scene budget.
func _build_body_collider() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.8
	shape.shape = capsule
	shape.position = Vector3(0.0, 0.9, 0.0)
	add_child(shape)


# ---------------------------------------------------------------------------
# Per-frame
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _attack_cd > 0.0:
		_attack_cd -= delta
	if _weak_chain_timer > 0.0:
		_weak_chain_timer -= delta
	_update_strong_phase(delta)

	var move_dir: float = 0.0
	var want_jump: bool = false
	var fast_fall: bool = false

	if input != null:
		input.poll()
		move_dir = input.move_x
		want_jump = input.jump_pressed
		fast_fall = input.down_held and not is_on_floor()
		_consume_attack_input()
	else:
		move_dir = _ai_tick(delta)
		want_jump = _ai_want_jump

	# A committed strong attack (hook / recovery) or a chest-hit stun roots the fighter and swallows
	# its movement inputs until the move finishes — gravity and any knockback still apply below.
	if _strong_phase != StrongPhase.NONE:
		move_dir = 0.0
		want_jump = false
		fast_fall = false

	# The shield bubble is raised only while its button is held AND the fighter is free (a committed
	# strong move keeps the shield DOWN so the fighter is vulnerable, per the design).
	_shield_active = (input != null and input.shield_held) and _strong_phase == StrongPhase.NONE
	if _shield != null:
		_shield.set_raised(_shield_active)

	# Horizontal: full control on the ground, reduced in the air.
	var control: float = 1.0 if is_on_floor() else AIR_CONTROL
	velocity.x = move_dir * _run_speed * control if move_dir != 0.0 else lerpf(velocity.x, 0.0, 0.2)
	if move_dir > 0.01:
		_set_facing(1)
	elif move_dir < -0.01:
		_set_facing(-1)

	# Jumps (double): reset count on the ground; spend one per press while any remain.
	if is_on_floor():
		_jumps_left = MAX_JUMPS
	if want_jump and _jumps_left > 0:
		velocity.y = JUMP_VELOCITY
		_jumps_left -= 1

	# Gravity + fast-fall, clamped to terminal speed.
	velocity.y -= GRAVITY * delta
	if fast_fall:
		velocity.y -= FAST_FALL_BONUS * delta
	velocity.y = maxf(velocity.y, -MAX_FALL_SPEED)

	# Soft (pass-through) platforms: only collide with them while descending and not holding down, so the
	# fighter can jump up THROUGH them and drop down by holding S.
	if velocity.y <= 0.0 and not fast_fall:
		collision_mask = IBStage.LAYER_SOLID | IBStage.LAYER_PASS_THROUGH
	else:
		collision_mask = IBStage.LAYER_SOLID

	move_and_slide()

	# Pin to the XY plane (z = 0) so nothing drifts in depth.
	global_position.z = 0.0

	if _shield != null:
		_shield.tick(delta)
	_drive_animator(delta)
	_check_blast_ko()


## Translate the player input's edge events into attacks. The strong attack is a single committed
## press — it runs its whole hook + recovery before the fighter can act again (no charge, no spam).
func _consume_attack_input() -> void:
	if input == null:
		return
	var dir: int = input.attack_direction()
	if input.weak_pressed:
		_do_attack(AttackKind.WEAK, dir)
	if input.strong_pressed:
		_start_strong(dir)
	if input.special_pressed:
		_do_attack(AttackKind.SPECIAL, dir)


## True when the fighter may begin a new attack: no committed strong move is in progress (its phase is
## NONE) and the quick-attack cooldown has elapsed.
func _can_attack() -> bool:
	return _strong_phase == StrongPhase.NONE and _attack_cd <= 0.0


# ---------------------------------------------------------------------------
# Attacks
# ---------------------------------------------------------------------------

## Fire a quick attack (weak jab or special) in `dir`: spawn a hitbox pulse, play the matching animator
## state, and start the shared cooldown. The weak jab alternates its punch clip (jab / cross). The
## committed strong attack runs through _start_strong instead. Gated by _can_attack() (no spam, and no
## quick attack mid-hook).
func _do_attack(kind: int, dir: int) -> void:
	if not _can_attack():
		return
	_attack_cd = ATTACK_COOLDOWN

	var strength: float
	var element: int = Constants.ElementType.PHYSICAL
	var lock: float
	var anim: StringName
	if kind == AttackKind.SPECIAL:
		strength = _attack_strength * SPECIAL_STRENGTH_MULT
		element = _special_element
		lock = SPECIAL_LOCK
		anim = HumanoidClipMap.CAST
	else:
		# Weak neutral jab — alternates Punch Jab / Punch Cross (only this branch advances the combo).
		strength = _attack_strength * WEAK_STRENGTH_MULT
		lock = WEAK_LOCK
		anim = _next_weak_anim()

	_spawn_hitbox(dir, strength, element, kind)

	if _animator != null:
		_animator.request_action(anim, lock)


## The neutral jab alternates Punch Jab → Punch Cross. The first punch — or the first after the chain
## window lapses — is always the jab; each further punch inside the window toggles to the next. Advances
## the combo step and re-opens the 1-second window. Returns the clip-map state to play for this punch.
func _next_weak_anim() -> StringName:
	if _weak_chain_timer <= 0.0:
		_weak_combo_step = 0  # fresh combo — start on the jab
	var anim: StringName = HumanoidClipMap.PUNCH_CROSS if _weak_combo_step == 1 else HumanoidClipMap.PUNCH_JAB
	_weak_combo_step = 1 - _weak_combo_step
	_weak_chain_timer = WEAK_CHAIN_WINDOW
	return anim


## Begin the committed strong attack — throw the melee hook. The hitbox lands now (full strong strength);
## the fighter then holds the vulnerable hook (no shield) for STRONG_HOOK_TIME, after which
## _update_strong_phase carries it into the recovery pause. Gated by _can_attack() (no spamming).
func _start_strong(dir: int) -> void:
	if not _can_attack():
		return
	_attack_cd = ATTACK_COOLDOWN
	var strength: float = _attack_strength * STRONG_STRENGTH_MULT
	_spawn_hitbox(dir, strength, Constants.ElementType.PHYSICAL, AttackKind.STRONG)
	_enter_strong_phase(StrongPhase.HOOK)


## Enter a strong-attack phase: set its timer and play its animation, locked to the phase length so the
## clip and the gameplay phase stay in lock-step. The animator may be null (primitive model) — the phase
## timing still runs, it just isn't shown.
func _enter_strong_phase(phase: int) -> void:
	_strong_phase = phase
	var anim: StringName = &""
	match phase:
		StrongPhase.HOOK:
			_strong_phase_time = STRONG_HOOK_TIME
			anim = HumanoidClipMap.MELEE_HOOK
		StrongPhase.HOOK_REC:
			_strong_phase_time = STRONG_HOOK_REC_TIME
			anim = HumanoidClipMap.MELEE_HOOK_REC
		StrongPhase.STUNNED:
			_strong_phase_time = STRONG_STUN_TIME
			anim = HumanoidClipMap.HIT_CHEST
		_:
			_strong_phase = StrongPhase.NONE
			return
	if _animator != null:
		_animator.request_action(anim, _strong_phase_time)


## Advance the committed strong-attack timer. A clean hook (survived its window without being hit) flows
## into the recovery pause; finishing the recovery — or the chest-hit stun — returns the fighter to NONE
## so it can attack and move again.
func _update_strong_phase(delta: float) -> void:
	if _strong_phase == StrongPhase.NONE:
		return
	_strong_phase_time -= delta
	if _strong_phase_time > 0.0:
		return
	if _strong_phase == StrongPhase.HOOK:
		_enter_strong_phase(StrongPhase.HOOK_REC)
	else:
		_strong_phase = StrongPhase.NONE


## Spawn a short-lived Area3D hitbox at the offset for `dir`, carrying the hit's strength + element +
## kind. It auto-frees after HITBOX_LIFETIME; on overlap it asks the match controller to apply the hit.
func _spawn_hitbox(dir: int, strength: float, element: int, kind: int) -> void:
	var area := Area3D.new()
	area.position = _hitbox_offset(dir)
	# Hitboxes don't need a layer of their own; they only query overlaps with fighter bodies.
	area.monitoring = true
	area.collision_layer = 0
	area.collision_mask = 0  # we hit-test fighters explicitly via the controller, not physics layers.
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = HITBOX_RADIUS
	shape.shape = sphere
	area.add_child(shape)
	add_child(area)

	# Resolve the hit immediately against the opponent (a single pulse, bootstrap-simple) rather than
	# relying on Area3D physics callbacks (which need a body layer setup). The controller knows the
	# opponents and does the proximity test against this hitbox's world position.
	if match_ctrl != null and match_ctrl.has_method("apply_hitbox"):
		var world_pos: Vector3 = area.global_position
		var knock_dir: Vector3 = _knockback_direction(dir)
		match_ctrl.apply_hitbox(self, world_pos, HITBOX_RADIUS, strength, element, kind, knock_dir)

	# Let the visual pulse linger briefly, then free it.
	var timer: SceneTreeTimer = get_tree().create_timer(HITBOX_LIFETIME)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(area):
			area.queue_free())


## Local-space offset of the hitbox for an attack direction (side = in front by facing).
func _hitbox_offset(dir: int) -> Vector3:
	match dir:
		AttackDir.UP:
			return Vector3(0.0, 1.8, 0.0)
		AttackDir.DOWN:
			return Vector3(0.0, 0.1, 0.0)
		_:
			return Vector3(float(_facing) * HITBOX_REACH, 0.9, 0.0)


## World-space launch direction a hit in `dir` imparts (up launches up; down spikes down; side knocks
## away in the facing direction with a slight upward arc — Smash-style).
func _knockback_direction(dir: int) -> Vector3:
	match dir:
		AttackDir.UP:
			return Vector3(0.0, 1.0, 0.0)
		AttackDir.DOWN:
			return Vector3(0.0, -1.0, 0.0)
		_:
			return Vector3(float(_facing), 0.45, 0.0).normalized()


# ---------------------------------------------------------------------------
# Taking a hit (called by the match controller when an opponent's hitbox lands)
# ---------------------------------------------------------------------------

## Receive a hit. While mid-hook the fighter has no shield, so a connecting hit lands in full and cancels
## the committed swing into a Hit Chest stagger (stunned for STRONG_STUN_TIME). Otherwise the shield —
## only up while its button is held — soaks what it can; the overflow accrues to the damage percent and
## launches the body with knockback scaled by the accumulated %. A hit during the recovery pause breaks
## it out of recovery. `element` tints the on-screen note (a full build would proc it through EffectElements).
func take_hit(strength: float, element: int, knock_dir: Vector3) -> void:
	# Struck mid-hook: no shield, full damage, and the committed swing is punished with a chest-hit stun.
	if _strong_phase == StrongPhase.HOOK:
		damage_model.add_damage(strength)
		_launch(knock_dir, damage_model.knockback_for(strength))
		_enter_strong_phase(StrongPhase.STUNNED)
		return

	# The shield soaks the hit only while it is actively raised (button held) and still has charge.
	var overflow: float = strength
	if _shield_active and _shield != null and _shield.has_shield():
		overflow = _shield.absorb(strength)
	if overflow <= 0.0:
		return  # fully shielded: no damage and no knockback

	damage_model.add_damage(overflow)
	_launch(knock_dir, damage_model.knockback_for(strength))
	# A hit during the recovery pause interrupts it — the fighter doesn't get the clean "act again" beat.
	if _strong_phase == StrongPhase.HOOK_REC:
		_strong_phase = StrongPhase.NONE
		_strong_phase_time = 0.0
	if _animator != null:
		_animator.request_action(HumanoidClipMap.HIT, 0.18)


## Launch the body along `knock_dir` at `magnitude`, kept on the XY plane. Shared by every hit that gets
## through the shield (and the mid-hook punish).
func _launch(knock_dir: Vector3, magnitude: float) -> void:
	velocity = knock_dir.normalized() * magnitude
	velocity.z = 0.0


# ---------------------------------------------------------------------------
# KO / respawn
# ---------------------------------------------------------------------------

## KO when knocked past the stage blast bounds → respawn from the top platform, fresh percent + shield.
func _check_blast_ko() -> void:
	if stage == null:
		return
	if stage.is_out_of_bounds(global_position):
		respawn()


## Reset the fighter at the top respawn platform: zero velocity, refilled shield, cleared damage percent,
## and every attack / combo / shield state back to neutral.
func respawn() -> void:
	global_position = stage.respawn_point()
	velocity = Vector3.ZERO
	_jumps_left = MAX_JUMPS
	_strong_phase = StrongPhase.NONE
	_strong_phase_time = 0.0
	_weak_combo_step = 0
	_weak_chain_timer = 0.0
	_attack_cd = 0.0
	_shield_active = false
	damage_model.reset()
	if _shield != null:
		_shield.configure(profile.shield_base)
		_shield.set_raised(false)
	if match_ctrl != null and match_ctrl.has_method("on_fighter_ko"):
		match_ctrl.on_fighter_ko(self)


# ---------------------------------------------------------------------------
# Facing + animation
# ---------------------------------------------------------------------------

func _set_facing(f: int) -> void:
	if f == _facing:
		return
	_facing = f
	_apply_facing()


## Yaw the model so it faces along the X axis in the side view. The model was built facing -Z (with the
## IconUnitProfile +PI flip); rotating ±90° about Y turns it to face screen-left / screen-right.
func _apply_facing() -> void:
	if _model == null:
		return
	_model.rotation.y = (PI * 0.5) if _facing > 0 else (-PI * 0.5)


## Feed the humanoid animator this frame's locomotion (no-op when the model is a primitive / null rig).
func _drive_animator(delta: float) -> void:
	if _animator == null:
		return
	var planar: float = absf(velocity.x)
	_animator.tick(planar, is_on_floor(), velocity.y, delta)


# ---------------------------------------------------------------------------
# Tiny built-in AI (the non-player fighter): walk toward the opponent, jab when close, hop occasionally.
# ---------------------------------------------------------------------------

var _ai_want_jump: bool = false

func _ai_tick(delta: float) -> float:
	_ai_want_jump = false
	if match_ctrl == null or not match_ctrl.has_method("opponent_of"):
		return 0.0
	var foe = match_ctrl.opponent_of(self)
	if foe == null or not is_instance_valid(foe):
		return 0.0
	var dx: float = foe.global_position.x - global_position.x
	var dy: float = foe.global_position.y - global_position.y
	_ai_cd -= delta
	# Close the gap; jab when in reach.
	if absf(dx) <= HITBOX_REACH + 0.4 and _ai_cd <= 0.0:
		_ai_cd = 0.5
		_do_attack(AttackKind.WEAK, AttackDir.SIDE)
		return 0.0
	# Hop toward a foe standing above us.
	if dy > 2.5 and is_on_floor():
		_ai_want_jump = true
	return signf(dx)
