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
## Defensive options complete the neutral game: a held shield BLOCKS strikes (drain + shieldstun + push;
## overwhelmed → a shield-break daze), a Shift dodge grants invulnerability frames (roll / spot / air), and
## an I grab beats the shield to throw (but loses to a faster strike). Any un-blocked hit puts the fighter
## into hit-stun (locked out + launched, interrupting any in-progress action), and it is KO'd only when
## knocked past the stage's blast bounds (off the screen). Survival depth: in hit-stun the player can DI
## (curve the launch); off-stage they can grab a ledge (hang → getup / ledge-jump / drop) or up-special to
## recover, and tech a hard landing; repeated moves stale (less damage) and a combo counter tracks the
## punish. The animator may be null for primitive models — every call is null-checked (mirrors EIUnit). The
## fighter is driven by an IBPlayerInput (the local player) or a tiny built-in AI.
class_name IBFighter
extends CharacterBody3D

## Three attack directions; SIDE is the neutral default (matches IBPlayerInput.attack_direction()).
enum AttackDir { SIDE, UP, DOWN, LOW_DIAGONAL, AIR_NEUTRAL, AIR_BACK, DASH, NEUTRAL }
## Which attack a hitbox came from (drives strength + which element/anim it uses). Order matches the
## IBMoveLibrary KIND_* ints (WEAK = 0, STRONG = 1, SPECIAL = 2).
enum AttackKind { WEAK, STRONG, SPECIAL }
## The unified attack state machine every move runs through. NONE = free to act. STARTUP = winding up (no
## hitbox yet, rooted, shield forced down). ACTIVE = the hitbox is live (published via live_hitbox). RECOVERY
## = the punishable cool-down. While the state is anything but NONE the fighter is committed and cannot start
## another attack or raise its shield; being struck mid-move routes through the shared hit-stun (which also
## interrupts the move).
enum AttackState { NONE, STARTUP, ACTIVE, RECOVERY }
## How a dodge moves: ROLL (a grounded directional dash through the foe), SPOT (in place), AIR (an airborne
## stall + drift). All three grant invulnerability frames during their middle window.
enum DodgeKind { ROLL, SPOT, AIR }
## The grab FSM (a short-range catch that beats shield and throws). STARTUP = wind-up (counter-hittable, so
## a faster attack beats it), ACTIVE = the grab box is live, RECOVERY = the punishable whiff/throw cool-down.
enum GrabState { NONE, STARTUP, ACTIVE, RECOVERY, HOLDING }
## What take_hit did with an incoming strike, so the resolver can pick the right FX / hit-stop: a clean HIT,
## a BLOCKED hit (soaked by the raised shield), or a shield BROKEN (the shield was overwhelmed → long daze).
enum HitResult { HIT, BLOCKED, BROKEN, TIMED_GUARD }
## A buffered action: an attack / dodge / grab pressed slightly before the fighter could act, fired the
## instant it frees up (input buffering — a forgiving feel). NONE = nothing buffered.
enum BufferAction { NONE, WEAK, STRONG, SPECIAL, DODGE, GRAB }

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

## Dodge: total length, the invulnerable sub-window (i-frames) inside it, and the per-kind movement. The
## fighter is vulnerable during the brief startup + recovery (so a badly-timed dodge is still punishable),
## invulnerable in between. A roll dashes ROLL_SPEED, an air-dodge stalls then drifts at AIR_DODGE_SPEED.
const DODGE_DURATION: float = 0.40
const DODGE_IFRAME_START: float = 0.04
const DODGE_IFRAME_END: float = 0.26
const ROLL_SPEED: float = 13.0
const AIR_DODGE_SPEED: float = 11.0
## Gravity fraction during an air-dodge's float (a brief hang), so it reads as a deliberate evade.
const AIR_DODGE_GRAVITY_SCALE: float = 0.2

## Shield block: a blocked hit locks the defender in shieldstun (scaling with the hit) and shoves it back
## (SHIELD_PUSH_DEFENDER, bled by SHIELD_PUSH_DRAG). A hit that overwhelms the shield BREAKS it → a long,
## very punishable daze (SHIELD_BREAK_STUN).
const SHIELDSTUN_BASE: float = 0.10
const SHIELDSTUN_PER_STRENGTH: float = 0.01
const SHIELDSTUN_MAX: float = 0.30
const SHIELD_PUSH_DEFENDER: float = 4.0
const SHIELD_PUSH_DRAG: float = 12.0
const SHIELD_BREAK_STUN: float = 1.4

## Grab: a committed catch with its own startup / active / recovery. Slower than a jab (so a jab beats a
## grab) but it ignores the shield and throws. A whiffed grab's long recovery is very punishable.
const GRAB_STARTUP: float = 0.10
const GRAB_ACTIVE: float = 0.08
const GRAB_RECOVERY: float = 0.40
const GRAB_REACH: float = 1.2
const GRAB_RADIUS: float = 0.9
const LOW_SLIDE_SPEED := 4.5
## The throw (on a grab connect): a strong, percent-scaled launch in the held direction + a small freeze.
const THROW_STRENGTH_MULT: float = 1.6
const THROW_KNOCK_SCALE: float = 1.5
const GRAB_HITSTOP: float = 0.08

## Directional Influence: while in hit-stun the player can hold a direction to curve the launch (units/s^2
## of nudge), the platform-fighter survival tool — enough to angle away from a blast zone, not to negate it.
const DI_STRENGTH: float = 22.0

## Up-special recovery: an airborne up + special gives one upward boost per airtime (re-armed on land /
## ledge), so a launched fighter can climb back. A small facing drift comes with it.
const RECOVERY_BOOST: float = 17.0
const RECOVERY_DRIFT: float = 4.0

## Shield-edge impact tech is eligible only AFTER stun. Timing/contact state belongs to _movement.
const TECH_IFRAME: float = 0.25

## Ledge: how close (X / Y) a falling fighter grabs a ledge from its open-air side, the grab i-frames, the
## no-re-grab cooldown after dropping, the auto-getup timeout, the brief getup i-frames, and the ledge-jump
## horizontal kick toward the stage.
const LEDGE_GRAB_X: float = 0.9
const LEDGE_GRAB_Y: float = 1.3
const LEDGE_IFRAME: float = 0.6
const LEDGE_REGRAB_CD: float = 0.4
const LEDGE_HANG_MAX: float = 4.0
const LEDGE_GETUP_IFRAME: float = 0.15
const LEDGE_JUMP_X: float = 4.0

## Damage staling: a queue of recently-landed move kinds; a move that appears in it hits softer (per
## occurrence, down to STALE_MIN), so repeating one move decays while varied offence stays fresh.
const STALE_QUEUE_SIZE: int = 6
const STALE_PER_OCCURRENCE: float = 0.12
const STALE_MIN: float = 0.5

## Smash charge: seconds of holding the strong button to reach full charge (auto-swings at full). The
## per-move charge_bonus (IBAttackDef) scales how much full charge adds.
const SMASH_CHARGE_TIME: float = 0.7

## Special meter: a 0..METER_MAX resource the special spends (SPECIAL_COST) so it is not free-spammable.
## It builds from damage dealt + taken. With no meter the special does nothing (but an air up-special still
## gives its free recovery boost). The bar shows on the HUD.
const METER_MAX: float = 100.0
const SPECIAL_COST: float = 40.0
const UNPOWERED_AIR_SPECIAL := 0.65
const METER_PER_DAMAGE_DEALT: float = 1.1
const METER_PER_DAMAGE_TAKEN: float = 0.7

## Input buffer: a pressed action within this window of the fighter freeing up still fires (a forgiving feel).
const BUFFER_WINDOW: float = 0.13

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
var fighter_definition: Dictionary = {}
var _context_moves: Dictionary = {}
var _max_jumps := MAX_JUMPS
var _jump_velocity := JUMP_VELOCITY
var _air_control := AIR_CONTROL
var _pulse_time := 0.0
var _pulse_index := 0
const GrabHold = preload("res://icon_brawl/scripts/sim/ib_grab_hold.gd")
const Motion = preload("res://icon_brawl/scripts/render/ib_combat_motion.gd")
const SHORT_HOP_RELEASE := 0.11
const SHORT_HOP_IMPULSE := 0.54
const TIMED_GUARD_SECONDS := 3.0 / 60.0
const TIMED_GUARD_COOLDOWN := 0.27

const FighterCatalog = preload("res://icon_brawl/data/ib_fighter_catalog.gd")
const TAUNT_NAMES: Array[String] = ["", "Cheer", "Challenge", "Bow", "Wave"]
const TAUNT_POSES: Array[StringName] = [&"", &"cheer", &"challenge", &"bow", &"wave"]
const TAUNT_CLIPS: Array[StringName] = [&"", HumanoidClipMap.CAST, HumanoidClipMap.BLOCK, HumanoidClipMap.INTERACT, HumanoidClipMap.WAVE]
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.0
const CROUCH_SPEED := 0.32

var archetype := "all_rounder"
var remote_controlled := false
var local_second_player := false
var seat := -1
var spawn_offset := 0.0
var _grab_hold
var _back_throw_target: IBFighter
var _held_by: IBFighter
var _regrab_grace := 0.0
var net_grab_status := 0
var local_input_suspended := false
var net_pose_sequence := 0
var net_pose: StringName = &""
var net_pose_duration := 0.0
var _crouching := false
var _body: CollisionShape3D
var _swing_grounded := true
var _charge_visual: MeshInstance3D
var _taunt_label: Label3D
var _taunt_time := 0.0
var _timed_guard := 0.0
var _guard_cooldown := 0.0
var _jump_cut_time := 0.0
var _attack_motion := &""
var _has_attack_motion := false
var _grab_reach_scale := 1.0
var _throw_scale := 1.0

func configure_fighter(data: Dictionary) -> bool:
	if not fighter_definition.is_empty() or not FighterCatalog.errors(data).is_empty() or str(data.card_id) != str(definition.id):
		return false
	fighter_definition = data.duplicate(true)
	_run_speed *= float(data.run_scale)
	_jump_velocity *= float(data.jump_scale)
	damage_model._weight *= float(data.weight_scale)
	_air_control *= 1.25 if data.ability == "air_control" else 1.0
	_max_jumps = MAX_JUMPS + (1 if data.ability == "extra_jump" else 0)
	_jumps_left = _max_jumps
	_special_element = int(data.element)
	_apply_archetype(data.archetype)
	for slot: String in FighterCatalog.slots():
		_context_moves[slot] = FighterCatalog.resolve(fighter_definition, slot)
	var tint := Color.html(data.color)
	if _model != null and tint != Color.WHITE:
		# Preserve the separate skin, eyes and clothing surfaces of a MakeHuman body.
		for node: Node in _model.find_children("*", "MeshInstance3D", true, false):
			var mesh := node as MeshInstance3D
			if mesh.mesh == null:
				continue
			for surface: int in mesh.mesh.get_surface_count():
				var material := mesh.get_active_material(surface) as BaseMaterial3D
				if material != null:
					var copy := material.duplicate() as BaseMaterial3D
					copy.albedo_color *= tint
					mesh.set_surface_override_material(surface, copy)
	return true

func _apply_archetype(value: String) -> void:
	archetype = value
	var spec: Dictionary = FighterCatalog.ARCHETYPES[value]
	_run_speed *= float(spec.run)
	_attack_strength *= float(spec.attack)
	_jump_velocity *= float(spec.jump)
	damage_model._weight *= float(spec.weight)
	if value == "heavy":
		_grab_reach_scale = 1.2
		_throw_scale = 1.15


func configure_core_moves(allow_overrides: bool) -> void:
	_apply_archetype(FighterCatalog.core_archetype(profile))
	if not (allow_overrides and IBMoveLibrary.has_card_move(definition.id, AttackKind.SPECIAL)):
		identity_specials = Identity.specials(definition.id)
	if Identity.MAGE_SPEED.has(definition.id):
		_run_speed = Identity.MAGE_SPEED[definition.id]
	if definition.id in Identity.RUNNERS:
		_run_speed = maxf(_run_speed, 12.0)
	var data := FighterCatalog.create(str(definition.id), archetype)
	for slot: String in FighterCatalog.slots():
		var parts := slot.split(":")
		var kind := int(parts[1])
		if allow_overrides and IBMoveLibrary.has_card_move(definition.id, kind):
			continue
		# Keep the reference grounded hook on all-rounders.
		if slot == "0:1:0" and archetype == "all_rounder" and allow_overrides:
			continue
		var move := FighterCatalog.resolve(data, slot)
		if kind != AttackKind.SPECIAL:
			Identity.tune_basics(definition.id, move)
		_context_moves[slot] = move


func ability_names() -> PackedStringArray:
	var names := PackedStringArray()
	for move: IBAttackDef in identity_specials:
		names.append(str(move.kit.name))
	return names


func resolved_move(kind: int, direction: int, ground_override := false, takeoff := false) -> IBAttackDef:
	var grounded := ground_override or (is_on_floor() and not takeoff)
	if kind == AttackKind.SPECIAL and not identity_specials.is_empty():
		match direction:
			AttackDir.UP: return identity_specials[2]
			AttackDir.DOWN, AttackDir.LOW_DIAGONAL: return identity_specials[3]
			AttackDir.NEUTRAL, AttackDir.AIR_NEUTRAL: return identity_specials[0]
			_: return identity_specials[1]
	var slot_direction := direction
	match direction:
		AttackDir.LOW_DIAGONAL:
			slot_direction = AttackDir.DOWN
		AttackDir.AIR_NEUTRAL, AttackDir.AIR_BACK:
			slot_direction = AttackDir.SIDE
	var slot := "%d:%d:%d" % [0 if grounded else 1, kind, slot_direction]
	return _context_moves.get(slot, _moves.get(kind))


func _buffered_attack_direction(grounded: bool) -> int:
	if _buffered_action == BufferAction.SPECIAL and _buffered_dir == AttackDir.SIDE and not identity_specials.is_empty() and absf(_buffered_steer) < 0.2:
		return AttackDir.NEUTRAL
	if grounded:
		if _buffered_dir == AttackDir.DOWN and absf(_buffered_steer) >= IBPlayerInput.GESTURE_PRESS:
			return AttackDir.LOW_DIAGONAL
		return _buffered_dir
	if _buffered_dir in [AttackDir.SIDE, AttackDir.DASH]:
		if absf(_buffered_steer) < 0.2:
			return AttackDir.AIR_NEUTRAL
		return AttackDir.AIR_BACK if _buffered_steer * _facing < 0.0 else AttackDir.SIDE
	return _buffered_dir


func _set_crouch(on: bool) -> void:
	if _crouching == on or _body == null:
		return
	_crouching = on
	var height := CROUCH_HEIGHT if on else STAND_HEIGHT
	(_body.shape as CapsuleShape3D).height = height
	_body.position.y = height * 0.5


func hurt_center() -> Vector3:
	return global_position + Vector3.UP * (0.53 if _crouching else 0.9)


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
## Dodge state: seconds left in the current dodge (0 = not dodging), which kind, the roll/air direction, and
## whether the one air-dodge allowed per airtime has been spent (re-armed on landing).
var _dodge_time: float = 0.0
var _dodge_kind: int = DodgeKind.SPOT
var _dodge_dir: float = 0.0
var _air_dodge_used: bool = false
## Shieldstun: seconds the fighter is locked in block after soaking a hit (can't act, shield stays up).
var _shieldstun_time: float = 0.0
## Grab FSM state + the seconds left in the current phase + the direction the eventual throw launches.
var _grab_state: int = GrabState.NONE
var _grab_state_time: float = 0.0
var _grab_throw_dir: int = AttackDir.SIDE
## The fighter's live grab box, published ONLY during the grab's ACTIVE window (read by the resolver), empty
## otherwise. Keys: world_pos, radius. A grab ignores the shield and throws whatever it catches.
var live_grabbox: Dictionary = {}
## Up-special recovery used this airtime (re-armed on landing / grabbing a ledge).
var _recovery_used: bool = false
## Generic invulnerability timer (ledge-grab + tech i-frames). is_invulnerable() also covers the dodge window.
var _iframe_time: float = 0.0
var _movement = preload("res://icon_brawl/scripts/sim/ib_movement_recovery.gd").new()
## Ledge hang: whether hanging, the grabbed ledge corner + its open-air side (dir), the hang timer, and the
## post-drop no-re-grab cooldown.
var _on_ledge: bool = false
var _ledge_pos: Vector3 = Vector3.ZERO
var _ledge_dir: int = 1
var _ledge_hang_time: float = 0.0
var _ledge_regrab_cd: float = 0.0
## Damage-staling queue (recent landed move kinds) + the current combo count taken (consecutive hits before
## this fighter recovers — surfaced on the HUD).
var _stale_queue: Array[int] = []
var _combo_count: int = 0
## Smash charge: whether a chargeable move is winding up, its accumulated charge (0..1), its aimed direction,
## and the charge level locked in for the swing currently in progress.
var _charging: bool = false
var _charge: float = 0.0
var _charge_dir: int = AttackDir.SIDE
var _swing_charge: float = 0.0
## Special meter (0..METER_MAX), spent by the special, built from damage dealt + taken.
var _meter: float = 0.0
var _free_air_special_used := false
var _special_power := 1.0
const Identity = preload("res://icon_brawl/data/ib_identity_kits.gd")
var identity_specials: Array[IBAttackDef] = []
var special = preload("res://icon_brawl/scripts/sim/ib_special_state.gd").new()
var team := -1
var _ko_pending := false
var _jump_buffer_time := 0.0
## Input buffer: the action waiting to fire when the fighter frees up + the seconds it stays valid + its dir.
var _buffered_action: int = BufferAction.NONE
var _buffered_dir: int = AttackDir.SIDE
var _buffered_steer := 0.0
var _buffer_time: float = 0.0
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
## The intent source: an IBPlayerInput (keyboard) for the player, an IBFighterAI (reactive bot) for an AI
## fighter. Both expose the same fields, so the rest of the fighter reads `input.X` uniformly. Always set.
var input = null
## When false the AI idles (does nothing) — toggled from the pause menu's AI On/Off control so a tester can
## practise against a dummy. Passed to IBFighterAI.decide; meaningless for a player-controlled fighter.
var ai_enabled: bool = true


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
	_attack_strength = IBDamageModel.attack_strength(profile.attack)
	_run_speed = BASE_RUN_SPEED + float(maxi(profile.speed, 1)) * 0.4
	var special: CardAbility = profile.get_special()
	_special_element = special.element if special != null else Constants.ElementType.PHYSICAL

	# Cache the shared frame-data move table (read-only defs, safe to share between fighters).
	_moves = {
		AttackKind.WEAK: IBMoveLibrary.get_move(AttackKind.WEAK, card.id if card != null else &""),
		AttackKind.STRONG: IBMoveLibrary.get_move(AttackKind.STRONG, card.id if card != null else &""),
		AttackKind.SPECIAL: IBMoveLibrary.get_move(AttackKind.SPECIAL, card.id if card != null else &""),
	}

	# Constrain to the XY plane: the body never moves in Z (we pin it each frame anyway).
	axis_lock_linear_z = true
	# Grounded fighters crowd other bodies. Airborne fighters route collision through the stage
	# so an opponent's head or shoulders can't turn into a landing surface.
	collision_layer = IBStage.LAYER_FIGHTER
	collision_mask = IBStage.LAYER_SOLID | IBStage.LAYER_FIGHTER

	damage_model = IBDamageModel.new()
	damage_model.configure(profile.hp)

	if player_owned:
		input = IBPlayerInput.new()
		input.reset()
	else:
		input = IBFighterAI.new()

	_build_visual()
	_build_body_collider()


func _build_visual() -> void:
	var character_id := &"villager_fem" if definition.id == &"mg_arch_mage_mara" else definition.model_character_id
	if character_id != &"":
		_model = UnitModelFactory.build_character_by_id(character_id)
	if _model == null:
		var palette: String = ["ice", "fire", "storm", "hex"][clampi(seat, 0, 3)]
		var outfit := {3: "archmagetunic", 7: "leggings_highwaist_ankle", 8: "mh_culturalibre_male_boots"}
		if definition.id == Identity.RIO:
			outfit[0] = "bp_sword_basic"
			outfit[1] = "bp_sword_basic"
		_model = UnitModelFactory.build_character_by_id(&"demontwink", outfit, {3: palette})
	_animator = HumanoidAnimator.attach(_model)
	if _model == null:
		var fallback := IconUnitProfile.build_unit_visual(definition)
		_model = fallback.get("model")
		_animator = fallback.get("animator")
	Motion.attach(_animator)
	if _model != null:
		add_child(_model)

	# The blue Smash-style shield bubble (sized from the card's defense).
	_shield = IBShieldRing.new()
	add_child(_shield)
	_shield.configure(profile.shield_base)

	_apply_facing(true)


## A capsule body collider so the fighter rests on platforms. Low tessellation per the scene budget.
func _build_body_collider() -> void:
	_body = CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = STAND_HEIGHT
	_body.shape = capsule
	_body.position.y = STAND_HEIGHT * 0.5
	add_child(_body)


# ---------------------------------------------------------------------------
# Per-frame
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _ko_pending: return
	if is_human_controlled() and input != null:
		if local_input_suspended:
			input.reset()
		else:
			input.poll()
		if local_input_suspended or (remote_controlled and input.inactive):
			clear_buffered_input()
			cancel_charge()
		if _held_by != null or _grab_hold != null:
			_buffered_action = BufferAction.NONE
			_buffer_time = 0.0
			_jump_buffer_time = 0.0
		else:
			if input.jump_pressed: _jump_buffer_time = BUFFER_WINDOW
			_capture_buffer()
			_movement.capture(self)
	# Hit-stop: a connect freezes both parties for a few frames (impact "stick"). While frozen, hold the
	# velocity + pose and advance NOTHING — the stored launch applies once the freeze ends. Thaw the model on
	# the frame the freeze lapses.
	if _hitstop_time > 0.0:
		_hitstop_time -= delta
		if _hitstop_time <= 0.0:
			_set_model_frozen(false)
		return

	var was_iced: bool = special.freeze > 0.0
	special.tick(self, delta)
	if special.freeze > 0.0:
		velocity = Vector3.ZERO
		_set_model_frozen(true)
		_buffered_action = BufferAction.NONE
		_jump_buffer_time = 0.0
		return
	if was_iced:
		_set_model_frozen(false)

	# Cooldowns / invulnerability timers (ledge re-grab, ledge/tech i-frames, the tech input buffer).
	if _ledge_regrab_cd > 0.0:
		_ledge_regrab_cd -= delta
	if _iframe_time > 0.0:
		_iframe_time -= delta
	if _buffer_time > 0.0:
		_buffer_time -= delta

	# Update the intent source once (fresh edges): the player's keyboard, or the AI's decision. Used by both
	# the ledge handler and the normal flow below.
	if not is_human_controlled():
		input.decide(self, _foe(), stage, ai_enabled, delta)
		_movement.capture(self)
	_movement.tick(self, delta)
	_regrab_grace = maxf(0.0, _regrab_grace - delta)
	if _held_by != null:
		velocity = Vector3.ZERO
		_update_facing_visual(delta)
		_drive_animator(delta)
		return

	# A ledge hang owns the whole frame: locked position, no gravity, its own getup / jump / drop options.
	if _on_ledge:
		_update_ledge(delta)
		if _shield != null:
			_shield.set_raised(false)
		_update_facing_visual(delta)
		_drive_animator(delta)
		return

	# Tick timers and advance the action FSMs (attack / dodge / grab). A combo on this fighter ends the
	# moment its hit-stun lapses (it recovered).
	_jump_buffer_time = maxf(0.0, _jump_buffer_time - delta)
	if _weak_chain_timer > 0.0:
		_weak_chain_timer -= delta
	if _shieldstun_time > 0.0:
		_shieldstun_time -= delta
	if _hitstun_time > 0.0:
		_hitstun_time -= delta
		if _hitstun_time <= 0.0:
			_combo_count = 0
	_update_attack_state(delta)
	_update_dodge(delta)
	_update_grab(delta)
	_update_charge(delta)
	# Buffer the latest action press every frame (even while locked), so it fires when the fighter frees up.
	if _grab_hold == null:
		_capture_buffer()
	_chain_blade()

	# Committed-state flags. The fighter may only START a new action when in none of them; otherwise its
	# current action / reaction plays out (gravity + knockback still apply). Charging a smash counts as busy.
	var stunned: bool = _hitstun_time > 0.0
	var in_shieldstun: bool = _shieldstun_time > 0.0
	var dodging: bool = _dodge_time > 0.0
	var attacking: bool = _attack_state != AttackState.NONE
	var grabbing: bool = _grab_state != GrabState.NONE
	var charging: bool = _charging
	var can_act: bool = not (stunned or in_shieldstun or dodging or attacking or grabbing or charging or special.air_mode == &"dive")

	var dropped: bool = _movement.try_drop(self)
	var defer_action: bool = dropped or _movement.pending()
	var preserve_approach: bool = _movement.approaching_wall(self, delta)
	var deferred_jump := false
	var move_dir: float = 0.0
	var want_jump: bool = false
	var fast_fall: bool = false
	if is_on_floor() and velocity.y <= 0.0:
		_jumps_left = _max_jumps
		_air_dodge_used = false
		_recovery_used = false
		_free_air_special_used = false
	if can_act:
		move_dir = input.move_x
		want_jump = not dropped and (input.jump_pressed or _jump_buffer_time > 0.0)
		deferred_jump = want_jump and defer_action
		if deferred_jump: want_jump = false
		_jump_buffer_time = 0.0
		if not defer_action:
			_consume_buffer(want_jump and _jumps_left > 0 and is_on_floor())
		fast_fall = input.down_held and not is_on_floor() and not want_jump and velocity.y <= 0.0
		if input.taunt_pressed > 0 and is_on_floor() and not want_jump and not defer_action and not input.shield_held and _free_for_recovery():
			_show_taunt(input.taunt_pressed)

	# A new action may have started this frame (above), so re-read its flags before driving this frame's
	# shield + movement — otherwise free-state movement would leak into the first frame of a dodge / grab / charge.
	dodging = _dodge_time > 0.0
	attacking = _attack_state != AttackState.NONE
	grabbing = _grab_state != GrabState.NONE
	charging = _charging
	if dodging or attacking or grabbing or charging:
		move_dir = 0.0

	# The shield is raised while free + holding the button, OR held up through shieldstun (stuck in block).
	# Any committed action (attack / dodge / grab / charge) or hit-stun forces it DOWN (vulnerable).
	var shield_busy: bool = stunned or attacking or dodging or grabbing or charging
	var shield_was_active := _shield_active
	_shield_active = (not shield_busy) and (in_shieldstun or (input != null and input.shield_held))
	_timed_guard = maxf(0.0, _timed_guard - delta) if _shield_active else 0.0
	_guard_cooldown = maxf(0.0, _guard_cooldown - delta)
	if _shield_active and not shield_was_active and not in_shieldstun and input.shield_pressed and _guard_cooldown <= 0.0:
		_timed_guard = TIMED_GUARD_SECONDS
		_guard_cooldown = TIMED_GUARD_COOLDOWN
	if _shield != null:
		_shield.set_raised(_shield_active)
	var low_attack: bool = attacking and _swing_grounded and (_current_attack_dir in [AttackDir.DOWN, AttackDir.LOW_DIAGONAL] or _current_move.kit.get("action") == &"slide")
	var wants_crouch: bool = is_on_floor() and not want_jump and (low_attack or (not shield_busy and not _shield_active and input.down_held and is_human_controlled()))
	if wants_crouch or not is_on_floor() or not _crouching or not test_move(global_transform, Vector3.UP * (STAND_HEIGHT - CROUCH_HEIGHT)):
		_set_crouch(wants_crouch)
	_taunt_time = 0.0 if shield_busy or _shield_active or want_jump or absf(move_dir) > 0.1 else maxf(0.0, _taunt_time - delta)
	if _taunt_label != null:
		_taunt_label.visible = _taunt_time > 0.0

	# Horizontal movement by state. A dodge owns its own velocity; stun applies Directional Influence (the
	# player curves the launch) + buffers a tech; shieldstun bleeds its pushback; a held direction runs; a
	# grounded attack/grab roots you (the whiff is punishable); an aerial attack keeps its drift.
	var control: float = 1.0 if is_on_floor() else _air_control
	if dodging:
		pass
	elif stunned:
		if input != null:
			velocity.x += input.move_x * DI_STRENGTH * delta
			var di_y: float = (1.0 if input.up_held else 0.0) - (1.0 if input.down_held else 0.0)
			velocity.y += di_y * DI_STRENGTH * delta
		velocity.x = move_toward(velocity.x, 0.0, KNOCKBACK_AIR_DRAG * delta)
	elif in_shieldstun:
		velocity.x = move_toward(velocity.x, 0.0, SHIELD_PUSH_DRAG * delta)
	elif preserve_approach or (_movement.launched and _movement.tech_time > 0.0):
		velocity.x = move_toward(velocity.x, 0.0, KNOCKBACK_AIR_DRAG * delta)
	elif _movement.wall_control_time > 0.0:
		velocity.x = _movement.wall_direction * _movement.WALL_SPEED
	elif move_dir != 0.0:
		velocity.x = move_dir * _run_speed * control * (CROUCH_SPEED if _crouching else 1.0)
		if is_on_floor():
			_set_facing(1 if move_dir > 0.0 else -1)
	elif low_attack and _current_attack_dir == AttackDir.LOW_DIAGONAL and is_on_floor() and _attack_state == AttackState.ACTIVE:
		velocity.x = float(_facing) * LOW_SLIDE_SPEED
	elif _attack_state == AttackState.ACTIVE and _current_move.dash_speed > 0.0:
		velocity.x = float(_facing) * _current_move.dash_speed
	elif attacking and not is_on_floor():
		velocity.x = move_toward(velocity.x, 0.0, KNOCKBACK_AIR_DRAG * 0.5 * delta)
	else:
		velocity.x = lerpf(velocity.x, 0.0, 0.2)

	if want_jump and _jumps_left > 0 and not (special.air_mode == &"footstool" and special.hops > 0 and not is_on_floor()):
		_jump(is_on_floor())
	elif _jump_cut_time > 0.0:
		_jump_cut_time = maxf(0.0, _jump_cut_time - delta)
		if not input.jump_held:
			velocity.y = minf(velocity.y, _jump_velocity * SHORT_HOP_IMPULSE)
			_jump_cut_time = 0.0

	# Gravity + fast-fall (reduced gravity during an air-dodge's float), clamped to terminal speed.
	var grav: float = GRAVITY
	if dodging and _dodge_kind == DodgeKind.AIR:
		grav *= AIR_DODGE_GRAVITY_SCALE
	velocity.y -= grav * delta
	if fast_fall:
		velocity.y -= FAST_FALL_BONUS * delta
	velocity.y = maxf(velocity.y, -MAX_FALL_SPEED)
	special.move(self, delta)

	# Each one-way slab decides eligibility from our feet, descent and deliberate drop target.
	collision_mask = IBStage.LAYER_SOLID | IBStage.LAYER_PASS_THROUGH
	if is_on_floor() and not dodging and not dropped and not want_jump and velocity.y <= 0.0:
		collision_mask |= IBStage.LAYER_FIGHTER
	if stage != null: stage.update_one_way_collisions(self, _movement.dropped_platform)
	var saved_snap := floor_snap_length
	if _movement.dropped_platform >= 0: floor_snap_length = 0.0
	var incoming := velocity
	var was_grounded := is_on_floor()
	var before_move := global_position
	move_and_slide()
	special.after_move(self, is_on_floor() and not was_grounded, before_move)
	if is_on_floor() and (not was_grounded or (want_jump and not _swing_grounded)):
		_enter_landing()
	floor_snap_length = saved_snap

	# Pin to the XY plane (z = 0) so nothing drifts in depth.
	global_position.z = 0.0
	if not live_hitbox.is_empty():
		live_hitbox["world_pos"] += global_position - before_move

	var recovered: bool = _movement.resolve(self, incoming)
	if defer_action and not recovered and not dropped and _free_for_recovery():
		var jump_after_move := deferred_jump and _jumps_left > 0
		_consume_buffer(jump_after_move and is_on_floor())
		if jump_after_move:
			_jump(is_on_floor())
	if _grab_hold != null:
		_grab_hold.follow()
	elif not recovered and _movement.wall_control_time <= 0.0:
		_try_grab_ledge()

	_update_facing_visual(delta)
	if _shield != null:
		_shield.tick(delta)
		if fighter_definition.get("ability") == "shield_regen" and not _shield_active and _shield._regen_cd <= 0:
			_shield.current_shield = minf(_shield.max_shield, _shield.current_shield + 3.0 * delta)
	if fighter_definition.get("ability") == "meter_flow": add_meter(2.0 * delta)
	_drive_animator(delta)
	_check_blast_ko()


func _jump(from_floor: bool) -> void:
	var boosted := from_floor and _recovery_used
	_jump_cut_time = SHORT_HOP_RELEASE if from_floor and is_human_controlled() and not boosted else 0.0
	velocity.y = maxf(velocity.y, _jump_velocity) if boosted else _jump_velocity
	_jumps_left -= 1


## Capture the latest action press into the input buffer each frame (called even while the fighter is locked
## out), so a press slightly early still fires when it frees up. Defensive options take priority, then attacks.
func _capture_buffer() -> void:
	if input == null:
		return
	var act: int = BufferAction.NONE
	if input.dodge_pressed:
		act = BufferAction.DODGE
	elif input.grab_pressed:
		act = BufferAction.GRAB
	elif input.weak_pressed:
		act = BufferAction.WEAK
	elif input.strong_pressed:
		act = BufferAction.STRONG
	elif input.special_pressed:
		act = BufferAction.SPECIAL
	if act != BufferAction.NONE:
		_buffered_action = act
		_buffered_dir = grab_direction() if act == BufferAction.GRAB else input.attack_direction()
		if act == BufferAction.WEAK and _buffered_dir == AttackDir.SIDE and _can_dash_attack():
			_buffered_dir = AttackDir.DASH
		_buffered_steer = input.move_x
		if act == BufferAction.SPECIAL:
			var aim: Vector2 = input.special_aim()
			_buffered_dir = int(aim.x)
			_buffered_steer = aim.y
		_buffer_time = BUFFER_WINDOW


## Fire the buffered action if it is still fresh (called when the fighter is free to act), then clear it.
func _consume_buffer(takeoff := false) -> void:
	if _buffer_time <= 0.0 or _buffered_action == BufferAction.NONE:
		return
	var grounded := is_on_floor() and not takeoff
	if is_on_floor() and absf(_buffered_steer) >= 0.2 and _buffered_action in [BufferAction.WEAK, BufferAction.STRONG, BufferAction.SPECIAL]:
		_set_facing(int(signf(_buffered_steer)))
	var direction := _buffered_attack_direction(grounded)
	match _buffered_action:
		BufferAction.DODGE:
			_begin_dodge()
		BufferAction.GRAB:
			_begin_grab(_buffered_dir)
		BufferAction.WEAK:
			_begin_attack(AttackKind.WEAK, direction, false, takeoff)
		BufferAction.STRONG:
			_begin_attack(AttackKind.STRONG, direction, false, takeoff)
		BufferAction.SPECIAL:
			_begin_attack(AttackKind.SPECIAL, direction, false, takeoff)
	_buffered_action = BufferAction.NONE
	_buffer_time = 0.0


## True when the fighter may begin a new attack: no committed swing in progress and not already charging a
## smash (the can_act gate handles hit-stun / other states before this is ever reached).
func _can_dash_attack() -> bool:
	return is_on_floor() and velocity.x * input.move_x > _run_speed * 0.72 and fighter_definition.is_empty() and not Identity.MAGE_SPEED.has(definition.id) 		and (match_ctrl == null or match_ctrl.get("_lan") != null or not IBMoveLibrary.has_card_move(definition.id, AttackKind.WEAK))


func _can_attack() -> bool:
	return _attack_state == AttackState.NONE and not _charging


# ---------------------------------------------------------------------------
# Attacks (the unified STARTUP → ACTIVE → RECOVERY frame-data state machine)
# ---------------------------------------------------------------------------

## Begin an attack of `kind` in `dir`: look up its frame data, play the swing clip across the whole move so
## the animation reads start-to-finish, and enter STARTUP. The hitbox does NOT land yet — it goes live when
## the state advances to ACTIVE (after the move's startup). Gated by _can_attack() (no spam, no double-start).
func _begin_attack(kind: int, dir: int, ground_override := false, takeoff := false) -> void:
	if not _can_attack():
		return
	var grounded := ground_override or (is_on_floor() and not takeoff)
	if dir == AttackDir.DASH and not grounded:
		dir = AttackDir.SIDE
	var move: IBAttackDef = IBMoveLibrary.get_dash_attack() if dir == AttackDir.DASH else resolved_move(kind, dir, ground_override, takeoff)
	if move == null:
		return
	if dir == AttackDir.LOW_DIAGONAL and not grounded:
		dir = AttackDir.DOWN
	if grounded and dir in [AttackDir.AIR_NEUTRAL, AttackDir.AIR_BACK]:
		dir = AttackDir.SIDE
	if not move.kit.is_empty() and not special.available(move):
		return
	# Generic Up-special still gives one recovery boost per airtime.
	if move.kit.is_empty() and kind == AttackKind.SPECIAL and dir == AttackDir.UP and not grounded and not _recovery_used:
		_recovery_used = true
		velocity.y = move.recovery_boost
		velocity.x += float(_facing) * RECOVERY_DRIFT
	if kind == AttackKind.SPECIAL:
		if _meter >= SPECIAL_COST:
			_meter -= SPECIAL_COST
			_special_power = 1.0
		elif not move.kit.is_empty():
			_special_power = 0.82
		elif not grounded and not _free_air_special_used:
			_free_air_special_used = true
			_special_power = UNPOWERED_AIR_SPECIAL
		else:
			return
	if not move.kit.is_empty():
		special.commit(move)
	# A chargeable move (the smash) winds up while its button stays held; everything else swings immediately.
	if move.chargeable:
		_begin_charge(move, dir)
	else:
		_start_swing(move, dir, 0.0, ground_override, takeoff)


## Wind up a chargeable smash: the fighter is rooted + vulnerable while the strong button is held, building
## charge toward full (then auto-swinging); releasing early swings at the current charge.
func _begin_charge(move: IBAttackDef, dir: int) -> void:
	_movement.launched = false
	_iframe_time = 0.0
	_charging = true
	_charge = 0.0
	_current_move = move
	_charge_dir = dir
	if move.delivery == &"projectile":
		_swing_grounded = is_on_floor()
		_set_charge_visual(0.0)
		if _animator != null:
			_request_pose(HumanoidClipMap.SPELL_ENTER, 0.16)
			_animator.set_loop_action(HumanoidClipMap.SPELL_CHARGE)


## Advance the smash charge while its button is held; release into the swing when let go (or at full charge).
func _update_charge(delta: float) -> void:
	if not _charging:
		return
	var held: bool = input != null and (input.special_held if _current_move.kind == AttackKind.SPECIAL else input.strong_held)
	if held and _charge < 1.0:
		var duration := 1.0 if _current_move.delivery == &"projectile" else SMASH_CHARGE_TIME
		_charge = minf(_charge + delta / duration, 1.0)
		if _current_move.delivery == &"projectile":
			_set_charge_visual(_charge)
		if _charge < 1.0:
			return
	_release_charge()


## End the charge and start the actual swing, carrying the accumulated charge level into the hit's strength.
func _release_charge() -> void:
	_charging = false
	_clear_charge_visual()
	var charge: float = _charge
	_charge = 0.0
	if _current_move != null:
		_start_swing(_current_move, _charge_dir, charge)


## Start an attack swing of `move` in `dir` at the given `charge` (0 = uncharged): play the clip across the
## whole move and enter STARTUP. The hitbox goes live in ACTIVE (see _refresh_live_hitbox).
func _chain_blade() -> void:
	if _attack_state != AttackState.RECOVERY or special.chain_left <= 0 or input == null or not input.special_pressed or input.up_held or input.down_held:
		return
	if _current_move.kit.get("action") != &"blade_chain":
		return
	special.chain_left -= 1
	_buffered_action = BufferAction.NONE
	_buffer_time = 0.0
	_start_swing(_current_move, _current_attack_dir, 0.0)


func _start_swing(move: IBAttackDef, dir: int, charge: float, ground_override := false, takeoff := false) -> void:
	_movement.launched = false
	_iframe_time = 0.0
	_current_move = move
	_pulse_time = 0.0
	_pulse_index = 0
	_current_attack_dir = dir
	_swing_grounded = ground_override or (is_on_floor() and not takeoff)
	_swing_charge = charge
	_swing_hit.clear()
	live_hitbox = {}
	_attack_motion = _attack_style(move, dir) if _animator != null else &""
	var startup_pose := Motion.attack(_attack_motion, false)
	_has_attack_motion = _animator != null and _animator.get_player().has_animation(startup_pose)
	if _has_attack_motion:
		_request_pose(startup_pose, move.startup)
	else:
		var anim: StringName
		match _attack_motion:
			&"jab": anim = HumanoidClipMap.PUNCH_JAB
			&"cross": anim = HumanoidClipMap.PUNCH_CROSS
			_: anim = _swing_animation(move, dir)
		if anim != &"":
			_request_pose(anim, move.total_time())
	if match_ctrl != null and match_ctrl.get("_audio") != null:
		if move.kind == AttackKind.SPECIAL and str(move.presentation.get("cast_sound", "")) == "":
			var ability := profile.get_special()
			if ability != null and ability.cast_sound_id not in [&"", &"__none__"]:
				match_ctrl.play_fighter_sound(ability.cast_sound_id)
		elif move.kind != AttackKind.SPECIAL and str(move.presentation.get("cast_sound", "")) == "":
			match_ctrl.play_fighter_sound(&"attack_miss")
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
			if _has_attack_motion:
				_request_pose(Motion.attack(_attack_motion, true), _current_move.active + _current_move.recovery)
			_refresh_live_hitbox()
			if not _current_move.kit.is_empty():
				special.activate(self, _current_move, _make_hitbox())
			if _current_move.dash_speed > 0.0: velocity.x = float(_facing) * _current_move.dash_speed
			if _current_move.delivery == &"projectile" and match_ctrl != null:
				match_ctrl.spawn_projectile(self, live_hitbox.duplicate(true))
				live_hitbox = {}
			if _current_move.kind == AttackKind.SPECIAL and _current_move.kit.get("action") != &"lightning":
				_spawn_special_cast_fx()
			elif not _current_move.presentation.is_empty() and match_ctrl != null:
				match_ctrl.present_cast(global_position + Vector3.UP * 0.9,Constants.ElementType.PHYSICAL,_current_move.presentation)
		AttackState.RECOVERY:
			_attack_state_time = _current_move.recovery
			live_hitbox = {}
			var rec_anim: StringName = _recovery_anim_for(_current_move.kind)
			if not _has_attack_motion and rec_anim != &"":
				_request_pose(rec_anim, _current_move.recovery)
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
		if _attack_state == AttackState.ACTIVE and _current_move.delivery != &"projectile":
			_pulse_time += delta
			var index := mini(_current_move.hit_count - 1, int(_pulse_time / (_current_move.active / float(_current_move.hit_count))))
			if index != _pulse_index:
				_pulse_index = index
				_swing_hit.clear()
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
func _enter_landing() -> void:
	_jump_cut_time = 0.0
	if _swing_grounded or _attack_state == AttackState.NONE or _current_move.kind == AttackKind.SPECIAL:
		return
	# Landing ends ordinary aerial contact. Late recovery may finish sooner.
	var lag := 0.13 if _current_move.kind == AttackKind.WEAK else 0.21
	if _attack_state == AttackState.RECOVERY:
		lag = minf(lag, _attack_state_time)
	_swing_grounded = true
	_attack_state = AttackState.RECOVERY
	_attack_state_time = lag
	live_hitbox = {}
	_request_brawl_pose(&"land", HumanoidClipMap.LAND, lag)


func _refresh_live_hitbox() -> void:
	if _current_move == null or _current_move.kit.get("action") in [&"ward", &"parry", &"lightning", &"mist", &"healing", &"barrier", &"dive", &"footstool"]:
		live_hitbox = {}
		return
	live_hitbox = _make_hitbox()


func _make_hitbox() -> Dictionary:
	var dir: int = _current_attack_dir
	# Strength = card attack × the move's multiplier × the staling factor (a repeated move hits softer) ×
	# the charge bonus (a fully-charged smash hits much harder).
	var charge_mult: float = 1.0 + _swing_charge * _current_move.charge_bonus
	var strength: float = _attack_strength * _current_move.damage_mult * _stale_factor(_current_move.kind) * charge_mult
	if _current_move.kind == AttackKind.SPECIAL:
		strength *= _special_power
	var element: int = _current_move.kit.get("element", _special_element) if _current_move.kind == AttackKind.SPECIAL else Constants.ElementType.PHYSICAL
	var offset := Vector3.UP * 0.82 if _current_move.delivery == &"spin" else _hitbox_offset(dir, _current_move.reach)
	if _current_move.kit.get("action") == &"slide" and _swing_grounded:
		offset.y = 0.45
	return {
		"world_pos": global_position + offset,
		"radius": _current_move.radius * (1.0 + _swing_charge * 1.4 if _current_move.delivery == &"projectile" else 1.0),
		"radial": _current_move.delivery == &"spin",
		"strength": strength,
		"element": element,
		"kind": _current_move.kind,
		"knock_dir": _knockback_direction(dir),
		"knock_scale": _current_move.knockback_scale,
		"priority": _current_move.priority,
		"presentation": _current_move.presentation.duplicate(true),
		"attack_source": &"projectile" if _current_move.delivery == &"projectile" else &"melee",
		"kit": _current_move.kit,
	}


## A cosmetic elemental flourish when a SPECIAL enters its ACTIVE frames: a short palette CONE from the
## fighter's chest toward the strike, tinted by the card special's element (a fire special sprays orange,
## a frost special cyan). Purely visual — the live hitbox still does the damage.
func _spawn_special_cast_fx() -> void:
	var world: Node = get_parent()
	if world == null or _current_move == null:
		return
	var chest: Vector3 = global_position + Vector3(0.0, 0.9, 0.0)
	var reach_off: Vector3 = _hitbox_offset(_current_attack_dir, maxf(_current_move.reach, 1.0))
	var element: int = _current_move.kit.get("element", _special_element)
	if not _current_move.presentation.is_empty() and match_ctrl != null:
		match_ctrl.present_cast(chest, element, _current_move.presentation)
		if str(_current_move.presentation.get("cast_particle", "")) != "": return
	ProjectileFx3D.spawn_cone(world, chest, global_position + reach_off, element, 0.6, 1.0, &"brawl")


## Clear the attack back to NONE (no committed move, no live hitbox, no swing-hit record). Called when an
## attack finishes its recovery, when a hit interrupts it, and on respawn.
func _end_attack() -> void:
	_attack_state = AttackState.NONE
	_attack_state_time = 0.0
	_charging = false
	_clear_charge_visual()
	_current_move = null
	_has_attack_motion = false
	_special_power = 1.0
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
	var front := float(_facing)
	match dir:
		AttackDir.UP:
			return Vector3(0.15 * front, 1.95, 0.0)
		AttackDir.DOWN:
			if _swing_grounded:
				return Vector3(front * reach * 0.55, 0.28, 0.0)
			return Vector3(front * 0.22, -0.24, 0.0)
		AttackDir.LOW_DIAGONAL:
			return Vector3(front * reach, 0.43, 0.0)
		AttackDir.AIR_NEUTRAL:
			return Vector3(front * reach * 0.32, 0.87, 0.0)
		AttackDir.AIR_BACK:
			return Vector3(-front * reach, 1.01, 0.0)
		_:
			return Vector3(front * reach, 0.9, 0.0)


func _knockback_direction(dir: int, for_throw := false) -> Vector3:
	var front := float(_facing)
	match dir:
		AttackDir.UP:
			return Vector3.UP
		AttackDir.DOWN:
			if _swing_grounded and not for_throw:
				return Vector3(front, 0.20, 0.0).normalized()
			return Vector3.DOWN
		AttackDir.LOW_DIAGONAL:
			return Vector3(front, 0.13, 0.0).normalized()
		AttackDir.AIR_BACK:
			return Vector3(-front, 0.3, 0.0).normalized()
		_:
			return Vector3(front, 0.45, 0.0).normalized()


func _attack_style(move: IBAttackDef, dir: int) -> StringName:
	if move.kit.get("action") == &"blade_chain":
		return [&"blade_c", &"blade_b", &"blade_a"][special.chain_left]
	if move.kit.get("action") == &"slide" and not _swing_grounded:
		return &"air_forward"
	if move.kit.has("pose"):
		return move.kit.pose
	if not identity_specials.is_empty() and definition.id == Identity.RIO and move.kind != AttackKind.SPECIAL:
		return &"blade_a" if move.kind == AttackKind.WEAK else &"blade_b"
	match move.delivery:
		&"projectile": return &"shot"
		&"spin": return &"spin"
	if move.id == &"breaker":
		return &"breaker"
	if move.kind == AttackKind.SPECIAL:
		return &"rise" if dir == AttackDir.UP else &"burst"
	if dir == AttackDir.DASH or move.dash_speed > 0.0:
		return &"dash"
	match dir:
		AttackDir.UP: return &"uppercut" if _swing_grounded else &"air_up"
		AttackDir.DOWN: return &"low" if _swing_grounded else &"air_down"
		AttackDir.LOW_DIAGONAL: return &"sweep"
		AttackDir.AIR_NEUTRAL: return &"air_neutral"
		AttackDir.AIR_BACK: return &"air_back"
	if not _swing_grounded:
		return &"air_forward"
	if move.kind == AttackKind.STRONG:
		return &"hook"
	return &"cross" if _next_weak_anim() == HumanoidClipMap.PUNCH_CROSS else &"jab"


func _swing_animation(move: IBAttackDef, dir: int) -> StringName:
	if move.delivery == &"projectile":
		return HumanoidClipMap.CAST
	if move.delivery == &"spin" or move.id == &"breaker":
		return HumanoidClipMap.MELEE_HOOK
	if dir in [AttackDir.DOWN, AttackDir.LOW_DIAGONAL, AttackDir.AIR_BACK] and move.kind != AttackKind.SPECIAL:
		return HumanoidClipMap.KICK
	return _anim_for(move.kind)


func _set_charge_visual(amount: float) -> void:
	if _charge_visual == null:
		# Same prefire orb → sized projectile handoff as the overworld staff.
		var element: int = _current_move.kit.get("element", _special_element) if _current_move != null else _special_element
		_charge_visual = ProjectileFx3D.build_core_mesh(element, ProjectileShape.Kind.BALL, 1.0)
		add_child(_charge_visual)
	_charge_visual.position = _hitbox_offset(_charge_dir, 1.25)
	_charge_visual.scale = Vector3.ONE * _shot_diameter(0.36 * (1.0 + amount * 1.4))


static func _shot_diameter(radius: float) -> float:
	return radius * 1.65


func cancel_charge() -> void:
	if _charging:
		_charge = 0.0
		_end_attack()


func present_pose(clip: StringName, duration: float) -> void:
	if _animator == null or not Motion.valid_pose(clip):
		return
	if String(clip).begins_with("brawl/"):
		_animator.request_named_action(clip, duration)
	else:
		_animator.request_action(clip, duration)


func _request_brawl_pose(style: StringName, fallback: StringName, duration: float) -> void:
	var clip := Motion.action(style)
	if _animator == null or not _animator.get_player().has_animation(clip):
		clip = fallback
	_request_pose(clip, duration)


func _request_pose(clip: StringName, duration: float) -> void:
	net_pose_sequence += 1
	net_pose = clip
	net_pose_duration = duration
	present_pose(clip, duration)


func _clear_charge_visual() -> void:
	if _charge_visual == null:
		return
	_charge_visual.hide()
	_charge_visual.queue_free()
	_charge_visual = null
	if _animator != null:
		_animator.clear_loop_action()


func _show_taunt(which: int, play_pose := true) -> void:
	if _taunt_label == null:
		_taunt_label = Label3D.new()
		_taunt_label.no_depth_test = true
		_taunt_label.font_size = 48
		_taunt_label.pixel_size = 0.012
		_taunt_label.position.y = 2.35
		add_child(_taunt_label)
	_taunt_label.text = TAUNT_NAMES[which]
	_taunt_label.visible = true
	_taunt_time = 0.65
	if play_pose:
		_request_brawl_pose(TAUNT_POSES[which], TAUNT_CLIPS[which], _taunt_time)


# ---------------------------------------------------------------------------
# Taking a hit (called by the IBCombatResolver when an opponent's hitbox lands)
# ---------------------------------------------------------------------------

## Receive a hit; returns a HitResult so the resolver can pick the FX / hit-stop. A raised shield BLOCKS a
## strike (drains the shield, locks the defender in shieldstun, shoves it back, no damage) — unless the hit
## overwhelms what's left, which BREAKS the shield (a long, very punishable daze). `ignore_shield` (a throw)
## skips all that, as does being mid-attack (the shield is down). An un-blocked hit accrues percent and
## launches with smooth percent-based knockback, modest weight and move knock_scale; caught mid-attack it is a
## **counter-hit** (+COUNTER_DAMAGE_MULT / +COUNTER_KNOCK_MULT, on top of the Hit Chest stagger). Any clean
## hit also applies hit-stun (locked out + knocked back). (Hit-stop is applied separately by the resolver.)
func take_hit(strength: float, knock_dir: Vector3, knock_scale: float = 1.0, ignore_shield: bool = false, warded := false) -> int:
	# Throws, footstools and counters can enter outside the strike resolver.
	if not warded and special.ward > 0:
		strength = special.absorb(strength, false).damage
		if strength <= 0.0:
			return HitResult.BLOCKED
		warded = true
	var mid_attack: bool = _attack_state != AttackState.NONE and not warded

	# Shield: blocks a strike only while actively raised (button held) and still charged, and never
	# mid-attack (a committed move keeps the shield down). A grab/throw passes `ignore_shield`.
	if not ignore_shield and not mid_attack and _shield_active and _shield != null and _shield.has_shield():
		if _timed_guard > 0.00001:
			_timed_guard = 0.0
			_request_brawl_pose(&"guard", HumanoidClipMap.BLOCK, 0.12)
			return HitResult.TIMED_GUARD
		var cost: float = _shield.block_cost(strength)
		if cost >= _shield.current_shield:
			# The hit overwhelms the remaining shield → shield break (drain to 0, long dazed stun).
			_shield.drain(_shield.current_shield)
			_shield_break()
			return HitResult.BROKEN
		# Blocked: drain the shield + shieldstun + pushback. No damage / launch.
		_shield.drain(cost)
		_apply_shieldstun(strength, knock_dir)
		return HitResult.BLOCKED

	break_grab_pair()
	# Counter-hit: caught mid-attack → more percent and more launch.
	var applied: float = strength
	var knock_mult: float = knock_scale
	if mid_attack:
		applied *= COUNTER_DAMAGE_MULT
		knock_mult *= COUNTER_KNOCK_MULT

	# Combo counter: a hit landed while already in hit-stun extends the combo; otherwise it starts fresh.
	if _hitstun_time > 0.0:
		_combo_count += 1
	else:
		_combo_count = 1

	damage_model.add_damage(applied)
	_meter = minf(_meter + applied * METER_PER_DAMAGE_TAKEN, METER_MAX)  # taking damage builds meter
	var magnitude: float = damage_model.knockback_for(strength) * maxf(knock_mult, 0.0)
	_launch(knock_dir, magnitude)
	_apply_hitstun(magnitude, mid_attack)
	return HitResult.HIT


## Put the fighter into hit-stun: interrupt any committed attack, lock out movement / attacks / shield for
## the computed duration, and play the matching hit reaction for exactly that long (so it is stunned for as
## long as the animation runs). A mid-attack punish uses the Hit Chest stagger and lasts at least
## ATTACK_INTERRUPT_STUN; the duration otherwise grows with the knockback taken (capped) so a big launch
## keeps the fighter stunned through its whole arc — it cannot recover and arrest the launch before flying off.
func _apply_hitstun(magnitude: float, mid_attack: bool) -> void:
	special.cancel_air()
	var stun: float = clampf(HIT_STUN_BASE + magnitude * HIT_STUN_PER_KNOCK, HIT_STUN_BASE, HIT_STUN_MAX)
	if mid_attack:
		stun = maxf(stun, ATTACK_INTERRUPT_STUN)
	_hitstun_time = stun
	_jump_cut_time = 0.0
	_timed_guard = 0.0
	# Being hit interrupts any committed action (attack / dodge / grab / smash charge), any shieldstun, and a
	# ledge hang (knocked off the ledge) — no clean beat.
	_shieldstun_time = 0.0
	_charging = false
	_charge = 0.0
	_end_attack()
	_end_dodge()
	_end_grab()
	_ledge_release()
	if _animator != null:
		_request_pose(HumanoidClipMap.HIT_CHEST if mid_attack else HumanoidClipMap.HIT, stun)


## Launch the body along `knock_dir` at `magnitude`, kept on the XY plane. Shared by every hit that gets
## through the shield (and the mid-attack punish).
func _launch(knock_dir: Vector3, magnitude: float) -> void:
	_movement.launched = magnitude > 0.0
	_movement.wall_control_time = 0.0
	velocity = knock_dir.normalized() * magnitude
	velocity.z = 0.0


## Lock the defender in shieldstun after a blocked hit (length scales with the hit, capped) and shove it
## back along the hit (a spacing reset). The shield stays raised through it (set in _physics_process).
func _apply_shieldstun(strength: float, knock_dir: Vector3) -> void:
	var s: float = clampf(SHIELDSTUN_BASE + strength * SHIELDSTUN_PER_STRENGTH, SHIELDSTUN_BASE, SHIELDSTUN_MAX)
	_shieldstun_time = maxf(_shieldstun_time, s)
	velocity.x = signf(knock_dir.x) * SHIELD_PUSH_DEFENDER
	if _animator != null:
		_request_pose(HumanoidClipMap.BLOCK, s)


## Shield break: the shield was overwhelmed → drop it and daze the fighter (a long, very punishable stun,
## routed through hit-stun so it's locked + vulnerable in place). Interrupts any committed action.
func _shield_break() -> void:
	_movement.launched = false
	_shieldstun_time = 0.0
	_hitstun_time = maxf(_hitstun_time, SHIELD_BREAK_STUN)
	_end_attack()
	_end_dodge()
	_end_grab()
	if _shield != null:
		_shield.set_raised(false)
	if _animator != null:
		_request_pose(HumanoidClipMap.HIT_CHEST, SHIELD_BREAK_STUN)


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
	if _ko_pending: return true
	return _hitstop_time > 0.0 or special.freeze > 0.0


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
	_movement.launched = false
	_end_attack()
	velocity.x = push_sign * CLASH_PUSHBACK
	velocity.y = CLASH_HOP
	_hitstun_time = maxf(_hitstun_time, CLASH_STUN)
	apply_hitstop(CLASH_HITSTOP)
	if _animator != null:
		_request_pose(HumanoidClipMap.HIT, CLASH_STUN)


# ---------------------------------------------------------------------------
# Dodge (roll / spot-dodge / air-dodge) with invulnerability frames
# ---------------------------------------------------------------------------

## Begin a dodge, picking the kind from the held direction + grounded state: airborne → an air-dodge (once
## per airtime, a stall + drift); a held direction on the ground → a roll that way; otherwise a spot-dodge
## in place. All three grant i-frames during their middle window (see is_invulnerable). Only called while free.
func _begin_dodge() -> void:
	if input == null:
		return
	if not is_on_floor():
		if _air_dodge_used:
			return  # only one air-dodge per airtime
		_air_dodge_used = true
		_dodge_kind = DodgeKind.AIR
		var vertical := float(input.up_held) - float(input.down_held)
		var aim := Vector2(input.move_x, vertical).limit_length()
		_dodge_dir = aim.x
		velocity = Vector3(aim.x, aim.y * 0.68, 0.0) * AIR_DODGE_SPEED
		_jump_cut_time = 0.0
	elif absf(input.move_x) > 0.1:
		_dodge_kind = DodgeKind.ROLL
		_dodge_dir = signf(input.move_x)
	else:
		_dodge_kind = DodgeKind.SPOT
		_dodge_dir = 0.0
	_movement.launched = false
	_dodge_time = DODGE_DURATION
	match _dodge_kind:
		DodgeKind.AIR: _request_brawl_pose(&"air_dodge", HumanoidClipMap.ROLL, DODGE_DURATION)
		DodgeKind.SPOT: _request_brawl_pose(&"spot_dodge", HumanoidClipMap.ROLL, DODGE_DURATION)
		_: _request_pose(HumanoidClipMap.ROLL, DODGE_DURATION)


## Advance the dodge timer and drive its movement (roll dash / spot stop / air drift). Ends when it lapses.
func _update_dodge(delta: float) -> void:
	if _dodge_time <= 0.0:
		return
	_dodge_time -= delta
	match _dodge_kind:
		DodgeKind.ROLL:
			velocity.x = _dodge_dir * ROLL_SPEED
		DodgeKind.AIR:
			velocity.x = _dodge_dir * AIR_DODGE_SPEED * 0.6
		_:  # SPOT — settle in place
			velocity.x = move_toward(velocity.x, 0.0, 40.0 * delta)
	if _dodge_time <= 0.0:
		_end_dodge()


## Clear the dodge (no longer dodging / invulnerable). Called when it finishes or a hit interrupts it.
func _end_dodge() -> void:
	_dodge_time = 0.0


## True while invulnerable: during the generic i-frame timer (ledge grab / tech getup) or a dodge's middle
## window (after its vulnerable startup, before its vulnerable recovery). The resolver lets a strike / grab
## pass through an invulnerable target, so a well-timed dodge / ledge grab / tech evades it.
func is_invulnerable() -> bool:
	if _ko_pending: return true
	if _iframe_time > 0.0:
		return true
	if _dodge_time <= 0.0:
		return false
	var elapsed: float = DODGE_DURATION - _dodge_time
	return elapsed >= DODGE_IFRAME_START and elapsed <= DODGE_IFRAME_END


# ---------------------------------------------------------------------------
# Grab / throw (beats shield, loses to a faster attack, evaded by i-frames)
# ---------------------------------------------------------------------------

## Begin a grab in `dir` (the throw direction): a committed catch with startup → active → recovery. The grab
## box goes live in ACTIVE; a connect establishes the hold. Only called while free.
func _begin_grab(dir: int) -> void:
	if _grab_state != GrabState.NONE or _attack_state != AttackState.NONE:
		return
	_iframe_time = 0.0
	_movement.launched = false
	_grab_throw_dir = dir
	live_grabbox = {}
	_request_brawl_pose(&"catch", HumanoidClipMap.THROW, GRAB_STARTUP + GRAB_ACTIVE)
	_enter_grab_state(GrabState.STARTUP)


## Enter a grab phase: set its timer and, for ACTIVE, publish the live grab box; RECOVERY drops it.
func _enter_grab_state(state: int) -> void:
	_grab_state = state
	match state:
		GrabState.STARTUP:
			_grab_state_time = GRAB_STARTUP
		GrabState.ACTIVE:
			_grab_state_time = GRAB_ACTIVE
			_refresh_grabbox()
		GrabState.RECOVERY:
			_grab_state_time = GRAB_RECOVERY
			live_grabbox = {}
		_:
			_end_grab()


## Advance the grab timer. STARTUP → ACTIVE → (whiffed) RECOVERY → done. A connect is handled by the resolver
## calling on_grab_connect, which enters HOLDING.
func _update_grab(delta: float) -> void:
	if _grab_state in [GrabState.NONE, GrabState.HOLDING]:
		return
	_grab_state_time -= delta
	if _grab_state_time > 0.0:
		if _grab_state == GrabState.ACTIVE:
			_refresh_grabbox()
		return
	match _grab_state:
		GrabState.STARTUP:
			_enter_grab_state(GrabState.ACTIVE)
		GrabState.ACTIVE:
			_enter_grab_state(GrabState.RECOVERY)  # whiffed — no one was caught
		_:
			_end_grab()


## Publish the live grab box in front of the fighter (read by the resolver during ACTIVE).
func _refresh_grabbox() -> void:
	live_grabbox = {
		"world_pos": global_position + Vector3(float(_facing) * GRAB_REACH * _grab_reach_scale, 0.9, 0.0),
		"radius": GRAB_RADIUS,
	}


## Clear the grab back to NONE (no live grab box). Called when it finishes or a hit interrupts it.
func _end_grab(keep_back_throw_collision := false) -> void:
	if is_instance_valid(_back_throw_target):
		remove_collision_exception_with(_back_throw_target)
		_back_throw_target.remove_collision_exception_with(self)
	_back_throw_target = null
	if _grab_hold != null:
		var hold = _grab_hold
		_grab_hold = null
		hold.detach(keep_back_throw_collision)
		if keep_back_throw_collision:
			_back_throw_target = hold.victim
	_grab_state = GrabState.NONE
	_grab_state_time = 0.0
	live_grabbox = {}


func grab_direction() -> int:
	var direction: int = input.attack_direction()
	if direction == AttackDir.SIDE and input.move_x * _facing < -0.55:
		return AttackDir.AIR_BACK
	return direction


## Contact establishes a hold. The resolver steps the pair after all fighters poll.
func on_grab_connect(victim: IBFighter) -> void:
	if not victim.is_grabbable():
		return
	victim._end_grab()
	victim._end_attack()
	victim._end_dodge()
	victim._shieldstun_time = 0.0
	victim._shield_active = false
	victim._shield.set_raised(false)
	victim.clear_buffered_input()
	victim._held_by = self
	victim.velocity = Vector3.ZERO
	victim._set_facing(-_facing)
	victim._request_brawl_pose(&"grabbed", HumanoidClipMap.HIT_CHEST, GrabHold.MAX_HOLD)
	_grab_state = GrabState.HOLDING
	_grab_hold = GrabHold.new(self, victim)
	show_grip_pose(GrabHold.MAX_HOLD)
	live_grabbox = {}
	velocity.x = 0.0


func show_grip_pose(duration: float) -> void:
	_request_brawl_pose(&"grab_hold", HumanoidClipMap.INTERACT, duration)


func tick_grab_hold(delta: float) -> void:
	if _grab_hold != null:
		_grab_hold.tick(delta)


func break_grab_pair() -> void:
	if is_instance_valid(_held_by):
		_held_by.release_grab()
	if _grab_hold != null:
		release_grab()


func release_grab() -> void:
	_end_grab()
	_request_pose(HumanoidClipMap.IDLE, 0.02)
	_enter_grab_state(GrabState.RECOVERY)


func throw_held(direction: int) -> void:
	if _grab_hold == null or not is_instance_valid(_grab_hold.victim):
		return
	var victim: IBFighter = _grab_hold.victim
	var backward := direction == AttackDir.AIR_BACK
	if backward:
		_grab_hold.place_behind()
	_end_grab(backward)
	_enter_grab_state(GrabState.RECOVERY)
	velocity.x = 0.0
	var strength := _attack_strength * THROW_STRENGTH_MULT * _throw_scale
	_request_brawl_pose(&"throw_back" if backward else &"throw", HumanoidClipMap.THROW, GRAB_RECOVERY)
	victim.take_hit(strength, _knockback_direction(direction, true), THROW_KNOCK_SCALE, true)
	apply_hitstop(GRAB_HITSTOP)
	victim.apply_hitstop(GRAB_HITSTOP)


func grab_status() -> int:
	if _held_by != null: return 1
	if _grab_hold != null: return 2
	return 0


## True while the grab box is live (its ACTIVE window) — read by the resolver before testing the grab.
func is_grabbing_active() -> bool:
	return _grab_state == GrabState.ACTIVE and not live_grabbox.is_empty()


## True when this fighter can be caught by a grab right now (not being launched, not hanging on a ledge).
## The resolver also checks i-frames separately. A shielding fighter IS grabbable — that is how a grab beats
## the shield.
func is_grabbable() -> bool:
	return _hitstun_time <= 0.0 and not _on_ledge and _held_by == null and _grab_hold == null and _regrab_grace <= 0.0


# ---------------------------------------------------------------------------
# Impact tech after stun — contact/input qualification lives in ib_movement_recovery.gd
# ---------------------------------------------------------------------------

func _free_for_recovery() -> bool:
	return not _ko_pending and _held_by == null and not _on_ledge and _hitstun_time <= 0.0 and _shieldstun_time <= 0.0 and _dodge_time <= 0.0 and _attack_state == AttackState.NONE and _grab_state == GrabState.NONE and not _charging


## Called only by the fresh-contact gate. Stun is never canceled by teching.
func _do_tech() -> void:
	if not _free_for_recovery(): return
	_combo_count = 0
	_buffered_action = BufferAction.NONE
	_buffer_time = 0.0
	_iframe_time = maxf(_iframe_time, TECH_IFRAME)
	velocity = Vector3.ZERO
	if _animator != null:
		_request_pose(HumanoidClipMap.ROLL, TECH_IFRAME)


# ---------------------------------------------------------------------------
# Ledge grab / hang / getup (recovery + edge play)
# ---------------------------------------------------------------------------

## While airborne and falling near a stage ledge from its open-air side, grab it. Skipped on the ground,
## while rising, on the post-drop re-grab cooldown, or already hanging.
func _try_grab_ledge() -> void:
	if _on_ledge or is_on_floor() or _ledge_regrab_cd > 0.0 or stage == null:
		return
	if velocity.y > 2.0:
		return  # only while falling / near the apex (not rising fast)
	if input != null and input.down_held and _hitstun_time <= 0.0:
		return  # holding down while in control = an intentional drop past the ledge (not while launched)
	for lp: Dictionary in stage.ledge_points():
		var lpos: Vector3 = lp["pos"]
		var ld: int = int(lp["dir"])
		var dx: float = global_position.x - lpos.x
		# Must be on the OPEN-AIR side of the ledge (beyond the edge) and within horizontal + vertical reach.
		if dx * float(ld) <= 0.0 or absf(dx) > LEDGE_GRAB_X:
			continue
		if absf(global_position.y - lpos.y) > LEDGE_GRAB_Y:
			continue
		_grab_ledge(lpos, ld)
		return


## Snap onto a grabbed ledge: lock to the hang spot, face the stage, refresh recovery / air-dodge, cancel
## any launch + action, and grant the grab i-frames.
func _grab_ledge(lpos: Vector3, ld: int) -> void:
	_movement.reset(self)
	_on_ledge = true
	_ledge_pos = lpos
	_ledge_dir = ld
	_ledge_hang_time = 0.0
	_iframe_time = maxf(_iframe_time, LEDGE_IFRAME)
	_recovery_used = false
	_air_dodge_used = false
	_hitstun_time = 0.0
	_combo_count = 0
	_end_attack()
	_end_dodge()
	_end_grab()
	velocity = Vector3.ZERO
	_set_facing(-ld)  # face toward the stage (the open air is on the +ld side)
	global_position = _ledge_hang_pos()


## The hang position: just below + outside the ledge corner, so the fighter dangles by its hands.
func _ledge_hang_pos() -> Vector3:
	return Vector3(_ledge_pos.x + float(_ledge_dir) * 0.3, _ledge_pos.y - 1.2, 0.0)


## Drive the ledge hang each frame: hold the position and read the getup options (player). With no input
## (the AI) or after a long hang, auto-climb up so no one dangles forever.
func _update_ledge(delta: float) -> void:
	_ledge_hang_time += delta
	velocity = Vector3.ZERO
	global_position = _ledge_hang_pos()
	var toward: int = -_ledge_dir  # the stage-ward horizontal direction
	if input != null:
		if input.jump_pressed:
			_ledge_jump()
			return
		if input.dodge_pressed:
			_ledge_roll()
			return
		if input.weak_pressed or input.strong_pressed:
			_ledge_getup(true)
			return
		if absf(input.move_x) > 0.1 and signf(input.move_x) == float(toward):
			_ledge_getup(false)
			return
		if input.down_held or (absf(input.move_x) > 0.1 and signf(input.move_x) == float(_ledge_dir)):
			_ledge_release()
			_ledge_regrab_cd = LEDGE_REGRAB_CD
			return
	if _ledge_hang_time >= LEDGE_HANG_MAX:
		_ledge_getup(false)


## Ledge jump: release and hop up + toward the stage, keeping one air jump in reserve.
func _ledge_jump() -> void:
	_ledge_release()
	velocity = Vector3(float(-_ledge_dir) * LEDGE_JUMP_X, _jump_velocity, 0.0)
	_jumps_left = _max_jumps - 1
	_ledge_regrab_cd = LEDGE_REGRAB_CD


## Ledge getup: release and stand on the platform just inside the edge, jumps refreshed, brief i-frames.
## With `with_attack`, throw a jab as you climb (a getup attack to clear an edge-guarder).
func _ledge_getup(with_attack: bool) -> void:
	_ledge_release()
	global_position = Vector3(_ledge_pos.x - float(_ledge_dir) * 0.6, _ledge_pos.y + 0.05, 0.0)
	velocity = Vector3.ZERO
	_jumps_left = _max_jumps
	_iframe_time = maxf(_iframe_time, LEDGE_GETUP_IFRAME)
	_ledge_regrab_cd = LEDGE_REGRAB_CD
	if with_attack:
		_begin_attack(AttackKind.WEAK, AttackDir.SIDE, true)
	else:
		_request_brawl_pose(&"climb", HumanoidClipMap.LAND, LEDGE_GETUP_IFRAME)


func _ledge_roll() -> void:
	_ledge_getup(false)
	_dodge_kind = DodgeKind.ROLL
	_dodge_dir = float(-_ledge_dir)
	_dodge_time = DODGE_DURATION
	_request_brawl_pose(&"ledge_roll", HumanoidClipMap.ROLL, DODGE_DURATION)


## Leave the ledge hang state (no longer hanging). Position / velocity are set by the caller (getup / jump /
## drop) or by a hit that knocked the fighter off.
func _ledge_release() -> void:
	if _on_ledge:
		_jump_buffer_time = 0.0
		_buffered_action = BufferAction.NONE
		_buffer_time = 0.0
	_on_ledge = false
	_ledge_hang_time = 0.0


# ---------------------------------------------------------------------------
# Damage staling + combo counter
# ---------------------------------------------------------------------------

## The staling factor for `kind`: 1.0 fresh, dropping per recent occurrence in the stale queue (down to
## STALE_MIN). Read when a hitbox publishes its strength, so a repeated move decays.
func _stale_factor(kind: int) -> float:
	var count: int = 0
	for k: int in _stale_queue:
		if k == kind:
			count += 1
	return clampf(1.0 - float(count) * STALE_PER_OCCURRENCE, STALE_MIN, 1.0)


## Record that a move of `kind` just landed (pushed by the resolver on a clean hit), aging the oldest entry
## out of the fixed-size queue. Varying moves keeps each one fresh; spamming one stales it.
func on_move_landed(kind: int) -> void:
	_stale_queue.append(kind)
	while _stale_queue.size() > STALE_QUEUE_SIZE:
		_stale_queue.pop_front()


## Consecutive hits this fighter has taken before recovering (0 = not being combo'd) — read by the HUD.
func combo_count() -> int:
	return _combo_count


## Add `amount` to the special meter (clamped). Building meter from both dealing and taking damage keeps the
## special available without being spammable.
func add_meter(amount: float) -> void:
	_meter = minf(_meter + maxf(amount, 0.0), METER_MAX)


## Build meter for landing a hit of `strength` (the resolver calls this on a clean connect).
func gain_meter_for_dealing(strength: float) -> void:
	add_meter(strength * METER_PER_DAMAGE_DEALT)


## The special meter as a 0..1 ratio — drives the HUD meter bar.
func meter_ratio() -> float:
	return clampf(_meter / METER_MAX, 0.0, 1.0)


## The current smash charge as a 0..1 ratio while charging (0 when not) — for a HUD / FX charge cue.
func charge_ratio() -> float:
	return _charge if _charging else 0.0


# ---------------------------------------------------------------------------
# KO / respawn
# ---------------------------------------------------------------------------

## KO when knocked past the stage blast bounds → respawn from the top platform, fresh percent + shield.
func _check_blast_ko() -> void:
	if stage == null:
		return
	if stage.is_out_of_bounds(global_position) and not _ko_pending:
		_ko_pending = true
		break_grab_pair()
		_movement.reset(self)
		live_hitbox = {}
		live_grabbox = {}
		if match_ctrl != null: match_ctrl.on_fighter_ko(self)


## Reset the fighter at the top respawn platform: zero velocity, refilled shield, cleared damage percent,
## and every attack / combo / shield state back to neutral.
func respawn() -> void:
	special.reset(self)
	break_grab_pair()
	_regrab_grace = 0.0
	_ko_pending = false
	_set_crouch(false)
	_jump_cut_time = 0.0
	_timed_guard = 0.0
	_guard_cooldown = 0.0
	_taunt_time = 0.0
	if _taunt_label != null: _taunt_label.hide()
	_jump_buffer_time = 0.0
	global_position = stage.respawn_point()
	if match_ctrl != null:
		global_position.x += spawn_offset if seat >= 0 else (-1.0 if is_player else 1.0)
	velocity = Vector3.ZERO
	_jumps_left = _max_jumps
	_air_dodge_used = false
	_recovery_used = false
	_end_attack()
	_end_dodge()
	_end_grab()
	_ledge_release()
	_hitstun_time = 0.0
	_hitstop_time = 0.0
	_shieldstun_time = 0.0
	_iframe_time = 0.0
	_movement.reset(self)
	_ledge_regrab_cd = 0.0
	_combo_count = 0
	_stale_queue.clear()
	_charging = false
	_charge = 0.0
	_meter = 0.0
	_buffered_action = BufferAction.NONE
	_buffer_time = 0.0
	_set_model_frozen(false)
	_weak_combo_step = 0
	_weak_chain_timer = 0.0
	_shield_active = false
	damage_model.reset()
	if _shield != null:
		_shield.configure(profile.shield_base)
		_shield.set_raised(false)
	# A short protected return prevents immediate spawn punishment. Attacking ends protection.
	_iframe_time = 1.5
	_free_air_special_used = false
	if input != null: input.reset()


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


## Turn the character's authored +Z front into the X axis for the side camera.
## The visible yaw eases toward this target so a turn never snaps a full 180° (which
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
	if _attack_state == AttackState.ACTIVE and _current_move != null and _current_move.delivery == &"spin":
		_model.rotation.y = _target_yaw + TAU * (1.0 - _attack_state_time / _current_move.active)
	else:
		_model.rotation.y = lerp_angle(_model.rotation.y, _target_yaw, clampf(FACE_TURN_SPEED * delta, 0.0, 1.0))


## Feed the humanoid animator this frame's locomotion (no-op when the model is a primitive / null rig).
func _drive_animator(delta: float) -> void:
	drive_pose(is_on_floor(), delta)


func drive_pose(grounded: bool, delta: float) -> void:
	if _animator == null:
		return
	var planar: float = absf(velocity.x)
	if _shield_active and not _charging:
		_animator.set_loop_action(HumanoidClipMap.BLOCK_IDLE)
	elif not _charging and _charge_visual == null:
		_animator.clear_loop_action()
	_animator.set_crouching(_crouching)
	_animator.tick(planar, grounded, velocity.y, delta)


# ---------------------------------------------------------------------------
# AI support — the opponent lookup, facing hook, and the state queries IBFighterAI reads
# ---------------------------------------------------------------------------

## The opposing fighter (via the match controller), or null — points the AI at its target.
func _foe():
	if match_ctrl != null and match_ctrl.has_method("opponent_of"):
		return match_ctrl.opponent_of(self)
	return null


## Let the AI face a direction (+1 right / -1 left) — only while free, so it can't flip mid-swing / -charge.
func ai_face(dir: int) -> void:
	if dir != 0 and _attack_state == AttackState.NONE and not _charging and _grab_state == GrabState.NONE:
		_set_facing(dir)


## Set the AI difficulty (1–4); a no-op on a player-controlled fighter (its input has no such method).
func is_human_controlled() -> bool:
	return is_player or remote_controlled or local_second_player


func set_ai_difficulty(d: int) -> void:
	if input != null and input.has_method("set_difficulty"):
		input.set_difficulty(d)


## --- state queries the AI keys its decisions off ---
func is_stunned() -> bool:
	return _hitstun_time > 0.0


func is_on_ledge() -> bool:
	return _on_ledge


func is_attack_active() -> bool:
	return _attack_state == AttackState.ACTIVE


func is_attack_recovering() -> bool:
	return _attack_state == AttackState.RECOVERY


func is_shielding() -> bool:
	return _shield_active


func can_double_jump() -> bool:
	return _jumps_left > 0


## True when knocked off the stage (airborne and below the main floor, or beyond its edges) — the AI's cue
## to stop fighting and recover.
func is_off_stage() -> bool:
	if stage == null or is_on_floor():
		return false
	var top: Vector3 = stage.main_floor_top()
	var half_w: float = stage.main_floor_half_width()
	return global_position.y < top.y - 0.5 or absf(global_position.x - top.x) > half_w + 1.0


func eliminate() -> void:
	special.reset(self)
	break_grab_pair()
	_ko_pending = true
	live_hitbox = {}
	live_grabbox = {}
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)
	hide()


func clear_buffered_input() -> void:
	_timed_guard = 0.0
	_jump_cut_time = 0.0
	_movement.clear_input(self)
	_jump_buffer_time = 0.0
	_buffered_action = BufferAction.NONE
	_buffer_time = 0.0


func _exit_tree() -> void:
	break_grab_pair()
