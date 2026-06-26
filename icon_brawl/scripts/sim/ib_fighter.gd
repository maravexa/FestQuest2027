## IBFighter — a single Icon Brawl platform-fighter brawler (a CharacterBody3D constrained to XY).
##
## Derives all its base combat numbers from an Icon card via the shared IconUnitProfile (HP for the
## red-zone threshold, shield_base for the blue shield ring, attack for hit strength, the special's
## element), so it never re-implements the card→unit translation. Movement is a classic 2.5D platformer:
## horizontal run on X, gravity + jump on Y, Z pinned to 0, with a DOUBLE jump (the counter resets on land).
##
## Every attack — WEAK (fast jab), STRONG (committed hook), SPECIAL (the card special's element), each in
## three DIRECTIONS (up / down / side, side being neutral) — runs through ONE frame-data state machine:
## STARTUP (wind-up, no hitbox, rooted + shield forced down) → ACTIVE (the hitbox is live and published as
## `live_hitbox` for the IBCombatResolver to read) → RECOVERY (the punishable whiff / cool-down lag). The
## per-move timings + hit properties come from IBMoveLibrary (IBAttackDef), so the fighter no longer
## resolves a hit the instant a key is pressed — a swing now has a real startup you can react to and a
## recovery you can punish (the core of the fighting-feel rework).
##
## Any unshielded hit puts the fighter into hit-stun (locked out + launched, interrupting any in-progress
## attack), and it is KO'd only when knocked past the stage's blast bounds (off the screen). The animator
## may be null for primitive models — every call is null-checked (mirrors EIUnit). The fighter is driven
## either by an IBPlayerInput (the local player) or a tiny built-in AI.
class_name IBFighter
extends CharacterBody3D

## Three attack directions; SIDE is the neutral default (matches IBPlayerInput.attack_direction()).
enum AttackDir { SIDE = 0, UP = 1, DOWN = 2 }
## Which attack a hitbox came from (drives strength + which element/anim it uses). Order matches the
## IBMoveLibrary KIND_* ints (WEAK = 0, STRONG = 1, SPECIAL = 2).
enum AttackKind { WEAK, STRONG, SPECIAL }
## The unified attack state machine every move runs through. NONE = free to act. STARTUP = winding up (no
## hitbox yet, rooted, shield forced down). ACTIVE = the hitbox is live (published via live_hitbox). RECOVERY
## = the punishable cool-down. While the state is anything but NONE the fighter is committed and cannot start
## another attack or raise its shield; being struck mid-move routes through the shared hit-stun (which also
## interrupts the move).
enum AttackState { NONE, STARTUP, ACTIVE, RECOVERY }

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

## The neutral jab alternates Punch Jab → Punch Cross while punches keep landing inside this window;
## a gap longer than this resets the next punch back to the jab.
const WEAK_CHAIN_WINDOW: float = 1.0

## Stun (Hit Chest stagger) floor when the fighter is struck mid-attack (during any of its committed
## frames). Generalises the old "punish a committed hook" so interrupting ANY swing reads as a real punish.
const ATTACK_INTERRUPT_STUN: float = 0.5

## Hit stun: when a fighter is struck (and not fully shielded) it is locked out of moving / attacking
## while it plays its hit reaction, and its launch momentum is preserved (no input damping) so it actually
## flies. The stun lasts at least HIT_STUN_BASE (so the hit animation reads) and grows with the knockback
## it took (a big launch keeps it stunned through the whole arc, so a clean hit carries it off the screen
## before it can recover), capped at HIT_STUN_MAX. The same duration is handed to the animator so the
## fighter is stunned for exactly as long as the hit animation runs.
const HIT_STUN_BASE: float = 0.3
const HIT_STUN_PER_KNOCK: float = 0.012
const HIT_STUN_MAX: float = 1.2
## A tiny air-drag bleed applied to launch momentum while stunned, so a knocked fighter coasts and slowly
## settles instead of sliding forever — small enough that a real launch still clears the blast bounds.
const KNOCKBACK_AIR_DRAG: float = 3.0

## Counter-hit: a strike that lands while the victim is mid-attack (any committed frame) hits harder and
## launches farther — rewarding reads / whiff-punishes and discouraging reckless attacking.
const COUNTER_DAMAGE_MULT: float = 1.5
const COUNTER_KNOCK_MULT: float = 1.4

## Clash (equal-priority trade): both swings cancel and the fighters bounce apart with a brief lockout —
## no damage, no launch. The "ting" of two attacks meeting in the same frame.
const CLASH_PUSHBACK: float = 7.0
const CLASH_HOP: float = 4.0
const CLASH_STUN: float = 0.25
const CLASH_HITSTOP: float = 0.08

## AI: how close (world X) the AI stops advancing on its target — about a body's width inside jab range, so
## it never tries to walk into / through the player (the fighter collision layer keeps them apart too).
const AI_STOP_DISTANCE: float = 1.2
## AI: only re-face the target once it is clearly to one side (a dead zone), so a foe hovering at the same
## X doesn't make the AI flip-flop its facing every frame (the "two mirror ghosts" jitter).
const AI_FACE_DEADZONE: float = 0.35

## How fast (radians/sec-ish lerp weight) the model eases toward its target facing yaw. Fast enough that a
## real turn reads as instant, but it smooths out any single-frame flip so a brief facing wobble can never
## render as a 180° mirror snap.
const FACE_TURN_SPEED: float = 18.0

# --- identity / derived stats ---
var definition: CardDefinition = null
var profile: IconUnitProfile = null
var is_player: bool = false
## Hit strength baseline (card attack). Each attack multiplies this by its move's damage_mult.
var _attack_strength: float = 1.0
var _run_speed: float = BASE_RUN_SPEED
## The special attack's element (PHYSICAL when the card has no special).
var _special_element: int = Constants.ElementType.PHYSICAL
## The frame-data move table for this fighter (AttackKind → IBAttackDef), cached from IBMoveLibrary.
var _moves: Dictionary = {}

# --- runtime ---
## +1 facing right, -1 facing left (the side-attack + model yaw use it).
var _facing: int = 1
## The model's target facing yaw (radians); the visible yaw eases toward it so a turn never snaps 180°.
var _target_yaw: float = PI * 0.5
## Seconds of hit-stun left. While > 0 the fighter cannot move / attack / shield and its launch momentum
## is preserved (it is being knocked back). Set in take_hit, ticked down each frame, cleared on respawn.
var _hitstun_time: float = 0.0
## Seconds of hit-stop (freeze-on-contact) left. While > 0 the fighter is frozen — no movement, no gravity,
## no timers advance, the model paused — so a connect "sticks" for a few frames. Set via apply_hitstop by the
## resolver on both parties of a hit; the launch it stored applies once the freeze ends.
var _hitstop_time: float = 0.0
var _jumps_left: int = MAX_JUMPS
## Neutral-jab combo: 0 → next punch is the jab, 1 → next punch is the cross. Reset to the jab whenever
## the chain window lapses. `_weak_chain_timer` counts down the window after each punch.
var _weak_combo_step: int = 0
var _weak_chain_timer: float = 0.0
## The unified attack state machine (AttackState) + the seconds left in the current phase, plus the move
## being executed and the direction it was thrown in.
var _attack_state: int = AttackState.NONE
var _attack_state_time: float = 0.0
var _current_move: IBAttackDef = null
var _current_attack_dir: int = AttackDir.SIDE
## Targets this swing has already connected with (instance_id → true), so a multi-frame ACTIVE window only
## hits each fighter once. Cleared when a new attack begins / the attack ends / on respawn.
var _swing_hit: Dictionary = {}
## The fighter's live attack hitbox, published ONLY during the ACTIVE window and read by the IBCombatResolver
## once per frame; empty ({}) at all other times. Keys: world_pos, radius, strength, element, kind,
## knock_dir, knock_scale, priority.
var live_hitbox: Dictionary = {}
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
## When false the built-in AI idles (does nothing) — toggled from the pause menu's AI On/Off control so a
## tester can practise against a dummy. Only meaningful on AI fighters (the player ignores it).
var ai_enabled: bool = true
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

	# Cache the shared frame-data move table (read-only defs, safe to share between fighters).
	_moves = {
		AttackKind.WEAK: IBMoveLibrary.get_move(AttackKind.WEAK),
		AttackKind.STRONG: IBMoveLibrary.get_move(AttackKind.STRONG),
		AttackKind.SPECIAL: IBMoveLibrary.get_move(AttackKind.SPECIAL),
	}

	# Constrain to the XY plane: the body never moves in Z (we pin it each frame anyway).
	axis_lock_linear_z = true
	# Sit on the fighter layer so the two bodies collide with each other (they can crowd but never share
	# the exact same space). Collide with solid platforms + other fighters always; pass-through platforms
	# are masked in only while falling.
	collision_layer = IBStage.LAYER_FIGHTER
	collision_mask = IBStage.LAYER_SOLID | IBStage.LAYER_FIGHTER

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

	_apply_facing(true)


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
	# Hit-stop: a connect freezes both parties for a few frames (impact "stick"). While frozen, hold the
	# velocity + pose and advance NOTHING — the stored launch applies once the freeze ends. Thaw the model on
	# the frame the freeze lapses.
	if _hitstop_time > 0.0:
		_hitstop_time -= delta
		if _hitstop_time <= 0.0:
			_set_model_frozen(false)
		return

	if _weak_chain_timer > 0.0:
		_weak_chain_timer -= delta
	_update_attack_state(delta)

	# Hit-stun runs alongside the attack FSM: while it ticks down the fighter is a launched ragdoll —
	# no input, no shield, momentum preserved (see the horizontal block below).
	var stunned: bool = _hitstun_time > 0.0
	if stunned:
		_hitstun_time -= delta

	# An in-progress attack also locks out acting (the STARTUP/ACTIVE/RECOVERY commitment), so a whiffed
	# swing is rooted through its recovery and can be punished. Free to act only when NOT stunned and NOT
	# mid-attack; otherwise no movement intent and no new attacks are read (gravity / knockback still apply).
	var attacking: bool = _attack_state != AttackState.NONE
	var can_act: bool = not stunned and not attacking

	# Poll the player's keyboard every frame (so edge-detection prev-states stay fresh and a held attack key
	# can't re-fire the instant a move ends); only ACT on it when free.
	if input != null:
		input.poll()

	var move_dir: float = 0.0
	var want_jump: bool = false
	var fast_fall: bool = false
	if can_act:
		if input != null:
			move_dir = input.move_x
			want_jump = input.jump_pressed
			fast_fall = input.down_held and not is_on_floor()
			_consume_attack_input()
		else:
			move_dir = _ai_tick(delta)
			want_jump = _ai_want_jump

	# The shield bubble is raised only while the fighter is free (a committed attack or hit-stun keeps it
	# DOWN so the fighter is vulnerable) and the button is held.
	_shield_active = can_act and input != null and input.shield_held
	if _shield != null:
		_shield.set_raised(_shield_active)

	# Horizontal movement. While stunned the launch momentum is PRESERVED (only a faint air drag bleeds it
	# off) so a knocked fighter actually flies. A held direction → full ground / reduced air control. A
	# GROUNDED attack roots you (eases to a stop, so the whiff is punishable); an AERIAL attack keeps your
	# drift (light air drag) so air moves aren't stiff.
	var control: float = 1.0 if is_on_floor() else AIR_CONTROL
	if stunned:
		velocity.x = move_toward(velocity.x, 0.0, KNOCKBACK_AIR_DRAG * delta)
	elif move_dir != 0.0:
		velocity.x = move_dir * _run_speed * control
		_set_facing(1 if move_dir > 0.0 else -1)
	elif attacking and not is_on_floor():
		velocity.x = move_toward(velocity.x, 0.0, KNOCKBACK_AIR_DRAG * 0.5 * delta)
	else:
		velocity.x = lerpf(velocity.x, 0.0, 0.2)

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

	# Always collide with solid platforms + the other fighter; only collide with soft (pass-through)
	# platforms while descending and not holding down, so a fighter can jump up THROUGH them and drop down
	# by holding S.
	if velocity.y <= 0.0 and not fast_fall:
		collision_mask = IBStage.LAYER_SOLID | IBStage.LAYER_FIGHTER | IBStage.LAYER_PASS_THROUGH
	else:
		collision_mask = IBStage.LAYER_SOLID | IBStage.LAYER_FIGHTER

	move_and_slide()

	# Pin to the XY plane (z = 0) so nothing drifts in depth.
	global_position.z = 0.0

	_update_facing_visual(delta)
	if _shield != null:
		_shield.tick(delta)
	_drive_animator(delta)
	_check_blast_ko()


## Translate the player input's edge events into the start of an attack. At most one attack begins per
## frame; the attack FSM (no committed move in progress) gates whether it actually starts.
func _consume_attack_input() -> void:
	if input == null:
		return
	var dir: int = input.attack_direction()
	if input.weak_pressed:
		_begin_attack(AttackKind.WEAK, dir)
	elif input.strong_pressed:
		_begin_attack(AttackKind.STRONG, dir)
	elif input.special_pressed:
		_begin_attack(AttackKind.SPECIAL, dir)


## True when the fighter may begin a new attack: no committed move is in progress (the can_act gate already
## handles hit-stun before this is ever reached).
func _can_attack() -> bool:
	return _attack_state == AttackState.NONE


# ---------------------------------------------------------------------------
# Attacks (the unified STARTUP → ACTIVE → RECOVERY frame-data state machine)
# ---------------------------------------------------------------------------

## Begin an attack of `kind` in `dir`: look up its frame data, play the swing clip across the whole move so
## the animation reads start-to-finish, and enter STARTUP. The hitbox does NOT land yet — it goes live when
## the state advances to ACTIVE (after the move's startup). Gated by _can_attack() (no spam, no double-start).
func _begin_attack(kind: int, dir: int) -> void:
	if not _can_attack():
		return
	var move: IBAttackDef = _moves.get(kind, null)
	if move == null:
		return
	_current_move = move
	_current_attack_dir = dir
	_swing_hit.clear()
	live_hitbox = {}
	var anim: StringName = _anim_for(kind)
	if _animator != null and anim != &"":
		_animator.request_action(anim, move.total_time())
	_enter_attack_state(AttackState.STARTUP)


## Enter an attack phase: set its timer and, for ACTIVE, publish the live hitbox; for RECOVERY, drop the
## hitbox and (for the hook) switch to its recovery clip so the committed-tempo pause still reads.
func _enter_attack_state(state: int) -> void:
	_attack_state = state
	match state:
		AttackState.STARTUP:
			_attack_state_time = _current_move.startup
		AttackState.ACTIVE:
			_attack_state_time = _current_move.active
			_refresh_live_hitbox()
		AttackState.RECOVERY:
			_attack_state_time = _current_move.recovery
			live_hitbox = {}
			var rec_anim: StringName = _recovery_anim_for(_current_move.kind)
			if _animator != null and rec_anim != &"":
				_animator.request_action(rec_anim, _current_move.recovery)
		_:
			_end_attack()


## Advance the attack timer. STARTUP flows into ACTIVE, ACTIVE into RECOVERY, and finishing RECOVERY frees
## the fighter (NONE). The live hitbox is refreshed every ACTIVE frame so it tracks the body. (Being struck
## mid-move is handled by take_hit, which clears the whole attack into hit-stun.)
func _update_attack_state(delta: float) -> void:
	if _attack_state == AttackState.NONE:
		return
	_attack_state_time -= delta
	if _attack_state_time > 0.0:
		if _attack_state == AttackState.ACTIVE:
			_refresh_live_hitbox()
		return
	match _attack_state:
		AttackState.STARTUP:
			_enter_attack_state(AttackState.ACTIVE)
		AttackState.ACTIVE:
			_enter_attack_state(AttackState.RECOVERY)
		_:
			_end_attack()


## Publish (or refresh) the live hitbox for the current move at the fighter's current position, so the
## IBCombatResolver can test it against opponents this frame. Side attacks reach out by facing; up/down use
## a fixed vertical offset. The special carries the card special's element; everything else is PHYSICAL.
func _refresh_live_hitbox() -> void:
	if _current_move == null:
		live_hitbox = {}
		return
	var dir: int = _current_attack_dir
	var strength: float = _attack_strength * _current_move.damage_mult
	var element: int = _special_element if _current_move.kind == AttackKind.SPECIAL else Constants.ElementType.PHYSICAL
	live_hitbox = {
		"world_pos": global_position + _hitbox_offset(dir, _current_move.reach),
		"radius": _current_move.radius,
		"strength": strength,
		"element": element,
		"kind": _current_move.kind,
		"knock_dir": _knockback_direction(dir),
		"knock_scale": _current_move.knockback_scale,
		"priority": _current_move.priority,
	}


## Clear the attack back to NONE (no committed move, no live hitbox, no swing-hit record). Called when an
## attack finishes its recovery, when a hit interrupts it, and on respawn.
func _end_attack() -> void:
	_attack_state = AttackState.NONE
	_attack_state_time = 0.0
	_current_move = null
	live_hitbox = {}
	_swing_hit.clear()


## The animator state for the swing clip of `kind`. The weak jab alternates Punch Jab → Punch Cross (this
## is the only place that advances the combo); strong is the hook; special is the cast.
func _anim_for(kind: int) -> StringName:
	match kind:
		AttackKind.SPECIAL:
			return HumanoidClipMap.CAST
		AttackKind.STRONG:
			return HumanoidClipMap.MELEE_HOOK
		_:
			return _next_weak_anim()


## The optional recovery-phase clip. Only the hook has a dedicated recovery tempo pose; other moves let
## their single swing clip play through the recovery window.
func _recovery_anim_for(kind: int) -> StringName:
	return HumanoidClipMap.MELEE_HOOK_REC if kind == AttackKind.STRONG else &""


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


## True if this swing has already connected with `target` (so the multi-frame ACTIVE window won't re-hit
## the same fighter). Read by the IBCombatResolver before applying a hit.
func has_hit_this_swing(target) -> bool:
	return target != null and _swing_hit.has(target.get_instance_id())


## Record that this swing connected with `target` (the resolver calls this right after applying a hit).
func mark_hit(target) -> void:
	if target != null:
		_swing_hit[target.get_instance_id()] = true


## Local-space offset of the hitbox for an attack direction (side = in front by facing, at `reach`).
func _hitbox_offset(dir: int, reach: float) -> Vector3:
	match dir:
		AttackDir.UP:
			return Vector3(0.0, 1.8, 0.0)
		AttackDir.DOWN:
			return Vector3(0.0, 0.1, 0.0)
		_:
			return Vector3(float(_facing) * reach, 0.9, 0.0)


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
# Taking a hit (called by the IBCombatResolver when an opponent's hitbox lands)
# ---------------------------------------------------------------------------

## Receive a hit. While mid-attack the fighter has no shield, so a connecting hit lands in full — and being
## caught mid-attack is a **counter-hit**: it hits harder (COUNTER_DAMAGE_MULT) and launches farther
## (COUNTER_KNOCK_MULT) on top of the Hit Chest stagger. Otherwise the shield — only up while its button is
## held — soaks what it can; a fully-soaked hit does nothing, otherwise the overflow accrues to the damage
## percent and launches the body with knockback scaled by the current zone (1×→10×) and the move's
## knock_scale. Any unshielded hit also puts the fighter into hit-stun (locked out + knocked back) so a hard
## hit carries it off the screen. (Hit-stop is applied separately by the resolver to both parties.)
func take_hit(strength: float, knock_dir: Vector3, knock_scale: float = 1.0) -> void:
	var mid_attack: bool = _attack_state != AttackState.NONE

	# The shield soaks the hit only while actively raised (button held) and still charged — and never
	# mid-attack (a committed move keeps the shield down, the design's vulnerability window).
	var applied: float = strength
	if not mid_attack and _shield_active and _shield != null and _shield.has_shield():
		applied = _shield.absorb(strength)
		if applied <= 0.0:
			return  # fully shielded: no damage, no knockback, no stun

	# Counter-hit: caught mid-attack → more percent and more launch.
	var knock_mult: float = knock_scale
	if mid_attack:
		applied *= COUNTER_DAMAGE_MULT
		knock_mult *= COUNTER_KNOCK_MULT

	damage_model.add_damage(applied)
	var magnitude: float = damage_model.knockback_for(strength) * maxf(knock_mult, 0.0)
	_launch(knock_dir, magnitude)
	_apply_hitstun(magnitude, mid_attack)


## Put the fighter into hit-stun: interrupt any committed attack, lock out movement / attacks / shield for
## the computed duration, and play the matching hit reaction for exactly that long (so it is stunned for as
## long as the animation runs). A mid-attack punish uses the Hit Chest stagger and lasts at least
## ATTACK_INTERRUPT_STUN; the duration otherwise grows with the knockback taken (capped) so a big launch
## keeps the fighter stunned through its whole arc — it cannot recover and arrest the launch before flying off.
func _apply_hitstun(magnitude: float, mid_attack: bool) -> void:
	var stun: float = clampf(HIT_STUN_BASE + magnitude * HIT_STUN_PER_KNOCK, HIT_STUN_BASE, HIT_STUN_MAX)
	if mid_attack:
		stun = maxf(stun, ATTACK_INTERRUPT_STUN)
	_hitstun_time = stun
	# Being hit interrupts any committed attack (no clean "act again" beat).
	_end_attack()
	if _animator != null:
		_animator.request_action(HumanoidClipMap.HIT_CHEST if mid_attack else HumanoidClipMap.HIT, stun)


## Launch the body along `knock_dir` at `magnitude`, kept on the XY plane. Shared by every hit that gets
## through the shield (and the mid-attack punish).
func _launch(knock_dir: Vector3, magnitude: float) -> void:
	velocity = knock_dir.normalized() * magnitude
	velocity.z = 0.0


# ---------------------------------------------------------------------------
# Hit-stop (freeze-on-contact) + clash
# ---------------------------------------------------------------------------

## Freeze the fighter in place for `duration` (the longer of any current freeze) — the impact "stick". The
## resolver calls this on BOTH parties of a hit. While frozen the model subtree is paused too so the pose
## holds; the velocity already set by the launch survives the freeze and applies once it ends.
func apply_hitstop(duration: float) -> void:
	_hitstop_time = maxf(_hitstop_time, duration)
	_set_model_frozen(true)


## True while frozen by hit-stop (its hitbox is held mid-impact and shouldn't scan for new victims).
func is_frozen() -> bool:
	return _hitstop_time > 0.0


## True whenever a committed attack is in progress (any non-NONE state). Read by the resolver to flag a
## counter-hit + its FX; matches the mid_attack test take_hit uses for the counter bonus + stagger.
func is_in_attack() -> bool:
	return _attack_state != AttackState.NONE


## Pause / resume the model subtree (incl. its AnimationPlayer) so the animation freezes with the gameplay
## during hit-stop, keeping the pose aligned with the frozen action lock. Null-safe (primitive models).
func _set_model_frozen(on: bool) -> void:
	if _model != null:
		_model.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT


## Equal-priority clash: cancel the swing, bounce away (`push_sign` = +1 right / -1 left), brief lockout +
## freeze, NO damage / launch. Both fighters in the trade get this (mirrored push), playing the hit clip as
## a recoil. The "ting" of two equal attacks meeting.
func clash(push_sign: float) -> void:
	_end_attack()
	velocity.x = push_sign * CLASH_PUSHBACK
	velocity.y = CLASH_HOP
	_hitstun_time = maxf(_hitstun_time, CLASH_STUN)
	apply_hitstop(CLASH_HITSTOP)
	if _animator != null:
		_animator.request_action(HumanoidClipMap.HIT, CLASH_STUN)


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
	_end_attack()
	_hitstun_time = 0.0
	_hitstop_time = 0.0
	_set_model_frozen(false)
	_weak_combo_step = 0
	_weak_chain_timer = 0.0
	_shield_active = false
	damage_model.reset()
	if _shield != null:
		_shield.configure(profile.shield_base)
		_shield.set_raised(false)
	if match_ctrl != null and match_ctrl.has_method("on_fighter_ko"):
		match_ctrl.on_fighter_ko(self)


# ---------------------------------------------------------------------------
# HUD queries (read by the match controller's per-fighter readout)
# ---------------------------------------------------------------------------

## Whole shield points remaining — the number of blue HUD squares (and 3D tick rings) lit right now.
func shield_points() -> int:
	return _shield.points_remaining() if _shield != null else 0


## Total shield capacity in whole points — how many HUD squares to draw (filled + empty).
func shield_capacity() -> int:
	return int(round(_shield.max_shield)) if _shield != null else 0


# ---------------------------------------------------------------------------
# Facing + animation
# ---------------------------------------------------------------------------

func _set_facing(f: int) -> void:
	if f == _facing:
		return
	_facing = f
	_apply_facing()


## Set the model's TARGET facing yaw along the X axis in the side view. The model was built facing -Z (with
## the IconUnitProfile +PI flip); rotating ±90° about Y turns it to face screen-left / screen-right. The
## visible yaw eases toward this target in _update_facing_visual so a turn never snaps a full 180° (which
## read as "two mirror ghosts"); `immediate` is true only at spawn so the first pose isn't an ease-in.
func _apply_facing(immediate: bool = false) -> void:
	_target_yaw = (PI * 0.5) if _facing > 0 else (-PI * 0.5)
	if immediate and _model != null:
		_model.rotation.y = _target_yaw


## Ease the model's yaw toward the current facing target. Fast enough that a real turn reads as instant,
## but a single-frame facing flip-flop can never render as an abrupt 180° mirror.
func _update_facing_visual(delta: float) -> void:
	if _model == null:
		return
	_model.rotation.y = lerp_angle(_model.rotation.y, _target_yaw, clampf(FACE_TURN_SPEED * delta, 0.0, 1.0))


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
	# Toggled off from the pause menu: idle and do nothing (a stationary practice dummy).
	if not ai_enabled:
		return 0.0
	if match_ctrl == null or not match_ctrl.has_method("opponent_of"):
		return 0.0
	var foe = match_ctrl.opponent_of(self)
	if foe == null or not is_instance_valid(foe):
		return 0.0
	var dx: float = foe.global_position.x - global_position.x
	var dy: float = foe.global_position.y - global_position.y
	_ai_cd -= delta

	# Face the foe only once it is clearly to one side (a dead zone), so a foe hovering at the same X can't
	# make the AI flip-flop its facing every frame (the rapid 180° mirror jitter).
	if absf(dx) > AI_FACE_DEADZONE:
		_set_facing(1 if dx > 0.0 else -1)

	# Jab when in reach (a body's width inside the weak move's reach).
	var weak_reach: float = 1.3
	if _moves.has(AttackKind.WEAK) and _moves[AttackKind.WEAK] != null:
		weak_reach = _moves[AttackKind.WEAK].reach
	if absf(dx) <= weak_reach + 0.4 and _ai_cd <= 0.0:
		_ai_cd = 0.5
		_begin_attack(AttackKind.WEAK, AttackDir.SIDE)
		return 0.0
	# Hop toward a foe standing above us.
	if dy > 2.5 and is_on_floor():
		_ai_want_jump = true
	# Advance only until about a body's width away — never try to walk into / through the player (the
	# fighter collision layer also keeps them from sharing the exact same space).
	if absf(dx) <= AI_STOP_DISTANCE:
		return 0.0
	return signf(dx)
