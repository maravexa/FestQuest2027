class_name OverworldMelee
extends Node3D

## Overworld melee combat for the player. Ports Icon Brawl's attack model (a STARTUP → ACTIVE →
## RECOVERY state machine with frame-data timings) to the open-world player controller.
##
## Input model (driven by PlayerController): a quick tap of the left mouse button is a FAST attack;
## holding it past CHARGE_THRESHOLD auto-fires a CHARGED (strong) attack. Attacks queue into a small
## buffer, so rapid clicks chain — each swing starts only once the previous one fully completes.
##
## Animation set switches with what's equipped:
##   - Unarmed: fast = alternating Jab / Cross combo, charged = committed Hook (Icon Brawl clips).
##   - Sword (any equipped weapon — "everything is a sword for now"): fast = a chaining A → B → C
##     combo (each hit with its own recovery clip; the C finisher hits harder and recovers slower),
##     charged = a committed slash. Clip logical names resolve per-rig via HumanoidClipMap, falling
##     back to the generic ATTACK when a rig lacks the specific clip.
##
## Hit detection: during the ACTIVE window a sphere is swept in front of the player and queried against
## the DAMAGEABLE physics layer. Anything with an `apply_damage(amount, source)` method takes the
## swing's damage once per swing. Weapons have no damage data yet, so every weapon deals a flat base.

# --- Damage (flat for now; weapon stats are stubbed in WeaponBlueprint) ---
const FIST_BASE_DAMAGE: int = 3
const WEAPON_BASE_DAMAGE: int = 5
const CHARGED_MULT: float = 2.0
## Sword combo: the third hit (C) is a finisher — it hits harder and commits to a longer recovery,
## so a full A→B→C chain reads as building to a heavier blow.
const SWORD_FINISHER_DMG_MULT: float = 1.6
const SWORD_HIT_RECOVERY: float = 0.18       # recovery window for the A and B combo hits
const SWORD_FINISHER_RECOVERY: float = 0.40  # longer recovery on the C finisher

# --- Stamina cost (mirrors the spell magic costs) ---
## Every swing spends stamina: a fast (tap) attack costs STAMINA_COST_FAST, a charged (strong) attack
## costs STAMINA_COST_CHARGED. Spent at the start of the swing; if the pool can't cover it the swing is
## skipped (the queued attack is dropped), so combat is gated on stamina just like casting is on magic.
const STAMINA_COST_FAST: int = 4
const STAMINA_COST_CHARGED: int = 20

# --- Charge timing ---
## Holding the button continuously for this long auto-commits a charged attack (with immediate,
## consistent feedback). Releasing before this is always a fast attack — so quick taps and rapid
## clicks are reliably fast, and only a deliberate hold charges.
const CHARGE_THRESHOLD: float = 0.4

# --- Input buffer ---
## Queued attack kinds (KIND_FAST / KIND_CHARGED). Each press/charge appends one; the scheduler
## starts the next only once the previous swing fully completes — so rapid clicks chain cleanly.
const KIND_FAST: int = 0
const KIND_CHARGED: int = 1
## How many attacks may wait in the queue (beyond the one currently swinging). Extra inputs are
## dropped rather than piling up an unbounded backlog.
const MAX_BUFFER: int = 3

# --- Combo chaining ---
## Within this window after a fast attack, the next fast attack continues the combo (Jab → Cross,
## slash A → slash B). Past it, the combo resets to the opener.
const CHAIN_WINDOW: float = 1.0

## Hit-scan mask: the DAMAGEABLE physics layer (must match TargetDummy.DAMAGEABLE_LAYER).
const DAMAGEABLE_MASK: int = 1 << 2   # physics layer 3
## Torso height the hit-sphere centres on, above the player's feet.
const HIT_HEIGHT: float = 0.9

enum AttackState { NONE, STARTUP, ACTIVE, RECOVERY }

## Frame data per swing kind: windup / live / cooldown seconds, plus hit-sphere reach and radius.
const FAST_MOVE: Dictionary = {
	"startup": 0.05, "active": 0.09, "recovery": 0.17, "reach": 1.4, "radius": 1.1,
}
const CHARGED_MOVE: Dictionary = {
	"startup": 0.16, "active": 0.12, "recovery": 0.40, "reach": 1.6, "radius": 1.35,
}

var _body: CharacterBody3D = null
var _model: Node3D = null
var _animator: HumanoidAnimator = null

var _state: int = AttackState.NONE
var _state_time: float = 0.0
var _move: Dictionary = FAST_MOVE
var _damage: int = 0
var _rec_anim: StringName = &""
var _hit_this_swing: Dictionary = {}
var _sphere: SphereShape3D = SphereShape3D.new()

# Queued attacks waiting to swing, and the held-button charge tracking.
var _buffer: Array[int] = []
var _holding: bool = false
var _hold_time: float = 0.0
var _charge_queued: bool = false   # this hold already committed its charged attack

# Combo step toggles (0 = opener, 1 = follow-up) and the chain window countdown.
var _fist_step: int = 0
var _sword_step: int = 0
var _chain_timer: float = 0.0


## Wires the controller's body + visible model. Call once after the player is built.
func setup(body: CharacterBody3D, model: Node3D) -> void:
	_body = body
	_model = model


## Updates the animator reference (the player rebuilds it when the chosen character changes).
func set_animator(animator: HumanoidAnimator) -> void:
	_animator = animator


## True while a swing owns the body — the controller roots movement during this.
func is_attacking() -> bool:
	return _state != AttackState.NONE


## Left button pressed: start tracking the hold. The attack itself is decided on release (fast) or
## when the hold crosses CHARGE_THRESHOLD (charged) — see tick().
func on_press() -> void:
	_holding = true
	_hold_time = 0.0
	_charge_queued = false


## Left button released. If the hold never reached the charge threshold, it was a tap → queue a fast
## attack. (A charged attack was already queued mid-hold the instant the threshold was crossed.)
func on_release() -> void:
	if not _holding:
		return
	_holding = false
	if not _charge_queued:
		_enqueue(KIND_FAST)
	_charge_queued = false


## Aborts any held charge, queued attacks, and the active swing (player rolls / swims / boats / flies
## or a menu takes input).
func cancel() -> void:
	_holding = false
	_hold_time = 0.0
	_charge_queued = false
	_buffer.clear()
	if _state != AttackState.NONE:
		_end_swing()


## Appends an attack to the queue, dropping it if the queue is already full.
func _enqueue(kind: int) -> void:
	if _buffer.size() < MAX_BUFFER:
		_buffer.append(kind)


## Per-frame advance: accrue the hold (auto-queueing a charged attack once it's held long enough),
## run the active swing's FSM + hit scans, then start the next queued attack once idle.
func tick(delta: float) -> void:
	if _holding:
		_hold_time += delta
		if not _charge_queued and _hold_time >= CHARGE_THRESHOLD:
			# Held long enough: commit the charged attack now (auto-fires for clear, consistent feel).
			_charge_queued = true
			_enqueue(KIND_CHARGED)
	if _chain_timer > 0.0:
		_chain_timer -= delta

	# Advance the swing in flight.
	if _state != AttackState.NONE:
		_state_time -= delta
		if _state == AttackState.ACTIVE:
			_do_hit_scan()
		if _state_time <= 0.0:
			match _state:
				AttackState.STARTUP:
					_enter(AttackState.ACTIVE)
				AttackState.ACTIVE:
					_enter(AttackState.RECOVERY)
				_:
					_end_swing()

	# Pull the next queued attack the moment the body is free, so buffered clicks chain back-to-back.
	if _state == AttackState.NONE and not _buffer.is_empty():
		var kind: int = _buffer.pop_front()
		_start_swing(kind == KIND_CHARGED)


func _start_swing(charged: bool) -> void:
	# Spend stamina up front (strong attacks cost more); a dry pool skips the swing entirely.
	if not PlayerVitals.spend_stamina(STAMINA_COST_CHARGED if charged else STAMINA_COST_FAST):
		return
	var weapon: bool = _is_weapon_equipped()
	_hit_this_swing.clear()
	_rec_anim = &""
	var anim: StringName = &""
	if charged:
		_move = CHARGED_MOVE
		var base: int = WEAPON_BASE_DAMAGE if weapon else FIST_BASE_DAMAGE
		_damage = int(round(float(base) * CHARGED_MULT))
		if weapon:
			anim = HumanoidClipMap.ATTACK            # committed slash
		else:
			anim = HumanoidClipMap.MELEE_HOOK        # committed hook
			_rec_anim = HumanoidClipMap.MELEE_HOOK_REC
	else:
		# Fast attack: continue the running combo, resetting to the opener if the chain window lapsed.
		if _chain_timer <= 0.0:
			_fist_step = 0
			_sword_step = 0
		_chain_timer = CHAIN_WINDOW
		if weapon:
			anim = _next_sword_combo()               # sets _move + _damage + _rec_anim per combo step
		else:
			_move = FAST_MOVE
			_damage = FIST_BASE_DAMAGE
			anim = HumanoidClipMap.PUNCH_JAB if _fist_step == 0 else HumanoidClipMap.PUNCH_CROSS
			_fist_step = 1 - _fist_step
	if _animator != null and anim != &"":
		_animator.request_action(anim, _total_time())
	_enter(AttackState.STARTUP)


## Advances the A → B → C sword combo: returns this hit's clip and sets the matching recovery clip,
## per-step recovery time, and damage (the C finisher hits harder and recovers slower). Wraps C → A.
func _next_sword_combo() -> StringName:
	var step: int = _sword_step
	_sword_step = (step + 1) % 3
	var anim: StringName
	var recovery: float = SWORD_HIT_RECOVERY
	var dmg_mult: float = 1.0
	match step:
		0:
			anim = HumanoidClipMap.SWORD_A
			_rec_anim = HumanoidClipMap.SWORD_A_REC
		1:
			anim = HumanoidClipMap.SWORD_B
			_rec_anim = HumanoidClipMap.SWORD_B_REC
		_:
			anim = HumanoidClipMap.SWORD_C           # finisher — no dedicated recovery clip
			recovery = SWORD_FINISHER_RECOVERY
			dmg_mult = SWORD_FINISHER_DMG_MULT
	# Reuse the fast move's reach / radius / startup / active, overriding only the per-step recovery.
	_move = {
		"startup": FAST_MOVE["startup"],
		"active": FAST_MOVE["active"],
		"recovery": recovery,
		"reach": FAST_MOVE["reach"],
		"radius": FAST_MOVE["radius"],
	}
	_damage = int(round(float(WEAPON_BASE_DAMAGE) * dmg_mult))
	return anim


func _enter(state: int) -> void:
	_state = state
	match state:
		AttackState.STARTUP:
			_state_time = _move["startup"]
		AttackState.ACTIVE:
			_state_time = _move["active"]
			_hit_this_swing.clear()
		AttackState.RECOVERY:
			_state_time = _move["recovery"]
			if _animator != null and _rec_anim != &"":
				_animator.request_action(_rec_anim, _move["recovery"])


func _end_swing() -> void:
	_state = AttackState.NONE
	_state_time = 0.0


func _total_time() -> float:
	return _move["startup"] + _move["active"] + _move["recovery"]


## Sweeps the hit-sphere in front of the player and damages any new damageable it overlaps.
func _do_hit_scan() -> void:
	if _body == null or _model == null:
		return
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	if space == null:
		return
	# The model faces -Z at yaw 0, so its forward is (sin y, 0, cos y) — same convention the
	# controller uses for the dodge-roll heading.
	var fwd: Vector3 = Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	var center: Vector3 = _body.global_position + fwd * float(_move["reach"]) + Vector3(0.0, HIT_HEIGHT, 0.0)
	_sphere.radius = _move["radius"]
	var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	params.shape = _sphere
	params.transform = Transform3D(Basis(), center)
	params.collision_mask = DAMAGEABLE_MASK
	params.collide_with_bodies = true
	params.collide_with_areas = false
	for hit: Dictionary in space.intersect_shape(params, 8):
		var col: Object = hit.get("collider")
		if col == null or not is_instance_valid(col):
			continue
		var id: int = col.get_instance_id()
		if _hit_this_swing.has(id):
			continue
		if col.has_method("apply_damage"):
			_hit_this_swing[id] = true
			col.apply_damage(_damage, _body)


## True when the player holds a weapon (one-handed or two-handed). Treated as a sword for now.
func _is_weapon_equipped() -> bool:
	return EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON) != "" \
		or EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED) != ""
