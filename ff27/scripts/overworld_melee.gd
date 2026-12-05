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
## the DAMAGEABLE physics layer. Each hit is routed to one of three damage buckets: enemy (combat
## damage from weapon offense, 18–36 scale), wood harvestable (chop_power formula), or other-material
## harvestable (flat _damage, unchanged). See _do_hit_scan() for the routing logic.

# --- Damage constants ---
## FIST_BASE_DAMAGE is intentionally low (3) against the 18–36 weapon offense scale.
## It can be raised (~10) later if unarmed should stay viable; keep it here as a tuning knob.
const FIST_BASE_DAMAGE: int = 3
const WEAPON_BASE_DAMAGE: int = 5
const CHARGED_MULT: float = 2.0

# --- Weapon-stats combat gate (Phase 1E) ---
## Flip to false to restore flat WEAPON_BASE_DAMAGE combat (regression safety).
const WEAPON_STATS_COMBAT: bool = true

# --- DamagePacket combat gate (Phase 1H) ---
## true = the enemy/combat bucket builds a DamagePacket (combat_damage split across the blade profile)
## and calls apply_damage_packet(); false restores the flat-int apply_damage() enemy path. NAIVE this
## phase: the target sums the four portions back to combat_damage, so numbers are unchanged (the matrix
## that changes them is 1I). Harvest buckets are never packetised — they keep their int chop/flat amounts.
const WEAPON_DAMAGE_PACKET: bool = true

# --- Weapon-stats harvest gate (Phase 1D — activated in Phase 1E) ---
## true = chop-power-scaled wood harvest (baseline). false = flat WEAPON_BASE_DAMAGE fallback.
const WEAPON_STATS_HARVEST: bool = true
## Reference chop_power that maps to a 1.0× multiplier (Cutlass+Basic+Leather baseline).
const CHOP_REFERENCE: float = 11.2
## Minimum harvest multiplier (prevents zero-damage chops even with a pierce-only blade).
const WOOD_CHOP_FLOOR: float = 0.1
## Maximum harvest multiplier (caps burst-chopping from very high chop_power weapons).
const WOOD_CHOP_CEILING: float = 1.8

# --- Stone/ore harvest gate (Phase 1I — docs/systems/combat/damage.md §9) ---
## Symmetric to the wood/chop formula but driven by blunt_power: a maul mines stone fast, a blade barely.
## Reference blunt_power that maps to a 1.0× multiplier (tune so a baseline maul ≈ 1.0×).
const BLUNT_REFERENCE: float = 11.2
## Min/max stone harvest multipliers (mirror the wood clamp; prevent zero-damage + burst-mining).
const STONE_BLUNT_FLOOR: float = 0.1
const STONE_BLUNT_CEILING: float = 1.8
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

## Poison DoT per tick added by the Shadow "Venom Blade" perk (as a packet rider; see _build_combat_packet).
const POISON_PER_TICK: float = 2.0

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

# --- Speed + reach live consumers (Phase 1K) ---
## true = the equipped weapon's `speed` modulates swing timing and `reach` modulates hit distance (with a
## close-quarters falloff). false = the fixed FAST/CHARGED frame timing + reach (pre-1K, byte-identical).
const WEAPON_SPEED_REACH: bool = true
## speed → time multiplier: negative speed (heavy) slows the swing, positive (light) quickens it.
const SPEED_TIME_K: float = 0.01
## reach stat → metres of added hit distance.
const REACH_SCALE: float = 0.015
## Close-quarters dead zone: min effective range = (reach distance) * CLINCH_FRACTION.
const CLINCH_FRACTION: float = 0.35
## Damage multiplier applied to a combat hit that lands inside the dead zone (long weapon, point-blank).
const CLINCH_PENALTY: float = 0.40

# --- Weapon-geometry hitboxes + hit feedback (exploration) ---
## true = the swing's hit volumes FOLLOW the equipped weapon's striker geometry (the Part_blade /
## Part_head / Part_end holders of the assembled weapon), and damage is driven by those volumes — so a hit
## requires the actual blade/axe/bludgeon to overlap the target. false = the legacy single player-front
## sphere. Fists always fall back to the front sphere (no weapon geometry to follow).
const WEAPON_GEOMETRY_HITBOX: bool = true
## true = trace each weapon hit-volume with a faint red sphere every active frame, so the hitboxes are
## visible sweeping through space even when they miss (a debug aid for this exploration).
const HITBOX_DEBUG_DRAW: bool = true
## Hit-spheres sampled along each striker part's long axis (a coarse capsule following the blade/head).
const HITBOX_SAMPLES: int = 3
## Padding added to each sample sphere's radius — a little forgiveness around the raw weapon geometry.
const HITBOX_MARGIN: float = 0.06
## Solid-world physics layer, queried for gold-spark feedback when a swing strikes terrain / props.
const WORLD_MASK: int = 1 << 0   # physics layer 1 (the world body layer; see TargetDummy._ready)

## Hit-scan mask: the DAMAGEABLE physics layer (must match TargetDummy.DAMAGEABLE_LAYER).
const DAMAGEABLE_MASK: int = 1 << 2   # physics layer 3
# The ambient physical-capsule layer also answers player melee. Don't move
# those capsules to the damageable layer used by spells or projectile queries.
const AMBIENT_MELEE_MASK: int = 1 << 10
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
## Which hand this melee module swings (set per-hand by PlayerController). RIGHT reads [WEAPON, TWO_HANDED];
## LEFT (dual-wield) reads [OFFHAND]. Scopes the weapon-id resolution + the striker-geometry hitbox subtree.
var _hand_name: StringName = &"RightHand"
var _slots: Array[int] = [EquipmentData.Slot.WEAPON, EquipmentData.Slot.TWO_HANDED]

var _state: int = AttackState.NONE
var _state_time: float = 0.0
var _move: Dictionary = FAST_MOVE
var _damage: int = 0
var _rec_anim: StringName = &""

# Per-swing cached speed/reach derivation (Phase 1K) — computed once in _start_swing so _do_hit_scan
# (which runs every active frame) and _enter/_total_time never re-query get_stats. Defaults = no effect.
var _time_mult: float = 1.0    # multiplies windup + recovery (heavy >1.0 slower, light <1.0 faster)
var _reach_bonus: float = 0.0  # metres added to the hit-volume distance
var _reach_stat: int = 0       # raw reach stat, for the clinch dead-zone min_range

# Per-swing weapon-geometry hitbox state (set in _start_swing).
var _striker_cache: Array[Node3D] = []   # the equipped weapon's live Part_blade/head/end holders
var _sparked_this_swing: bool = false    # gold sparks fire at most once per swing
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


## Binds this module to a hand: the attachment point whose weapon geometry it swings and the ordered slot
## list it resolves its weapon from (right = [WEAPON, TWO_HANDED]; left = [OFFHAND]).
func set_hand(hand_name: StringName, slots: Array[int]) -> void:
	_hand_name = hand_name
	_slots = slots


## The item_id of this hand's equipped weapon (first non-empty of its slot list), or "" when unarmed.
func _equipped_weapon_id() -> String:
	for slot: int in _slots:
		var wid: String = EquipmentMgr.equipped_in_slot(slot)
		if wid != "":
			return wid
	return ""


## Updates the animator reference (the player rebuilds it when the chosen character changes).
func set_animator(animator: HumanoidAnimator) -> void:
	_animator = animator


## The aim pitch (radians, + = up) fed each frame by PlayerController from the camera pitch, so a swing
## lands where the player is looking (look down → strike low, look up → strike high). Consumed by the
## hit-scan forward vector; 0 keeps the legacy flat-forward swing.
var _aim_pitch: float = 0.0
func set_aim_pitch(pitch: float) -> void:
	_aim_pitch = pitch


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


## The wood-chop amount a SINGLE swing (or [E] auto-harvest tick) deals: WEAPON_BASE_DAMAGE scaled by the
## equipped weapon's chop_power (clamped), or the flat fist/weapon base when it has no chop profile. Static
## so the player's [E] auto-harvest loop (PlayerController._tick_auto_harvest) chops for the EXACT same
## amount as a fast attack — reads only the live global equipment, no swing state. Mirrors the WOOD bucket
## in _do_hit_scan; keep the two in sync.
static func wood_chop_amount() -> int:
	var wid: String = _equipped_weapon_id_static()
	var flat: int = WEAPON_BASE_DAMAGE if wid != "" else FIST_BASE_DAMAGE
	if WEAPON_STATS_HARVEST and wid != "":
		var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(wid))
		if bp != null:
			var chop_power: float = bp.get_stats().get("chop_power", 0.0)
			if chop_power > 0.0:
				var mult: float = clampf(chop_power / CHOP_REFERENCE, WOOD_CHOP_FLOOR, WOOD_CHOP_CEILING)
				return maxi(1, roundi(float(WEAPON_BASE_DAMAGE) * mult))
	return flat


## The equipped weapon id (WEAPON slot, else TWO_HANDED), or "" when unarmed. Static twin of the instance
## resolution the damage/harvest paths use, for wood_chop_amount().
static func _equipped_weapon_id_static() -> String:
	var wid: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON)
	if wid == "":
		wid = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED)
	return wid


## Returns the per-swing base attack value from the equipped weapon's offense stat (Phase 1E).
## Falls back to the flat constant when the gate is off, no weapon is equipped, or the blueprint
## has no offense data yet. CHARGED_MULT / SWORD_FINISHER_DMG_MULT are applied on top by callers.
func _base_attack_damage() -> int:
	if WEAPON_STATS_COMBAT and _is_weapon_equipped():
		var weapon_id: String = _equipped_weapon_id()
		if weapon_id != "":
			var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(weapon_id))
			if bp != null:
				var off: int = int(bp.get_stats().get("offense", 0))
				if off > 0:
					return off
	if not _is_weapon_equipped():
		return FIST_BASE_DAMAGE
	return WEAPON_BASE_DAMAGE


func _start_swing(charged: bool) -> void:
	# Spend stamina up front (strong attacks cost more); a dry pool skips the swing entirely.
	# Wrath "Cheap Shots" scales the swing's stamina cost (ATTACK_STAMINA; ×1.0 with no perk).
	var stam_cost: int = STAMINA_COST_CHARGED if charged else STAMINA_COST_FAST
	stam_cost = maxi(0, int(round(stam_cost * SkillEffects.get_mult(SkillEffectDef.Channel.ATTACK_STAMINA))))
	if not PlayerVitals.spend_stamina(stam_cost):
		return
	var weapon: bool = _is_weapon_equipped()
	_hit_this_swing.clear()
	_rec_anim = &""
	# Phase 1K: derive this swing's speed/reach effects ONCE (the weapon can't change mid-swing). Defaults
	# leave timing + reach + clinch untouched when the gate is off or no weapon is held.
	_time_mult = 1.0
	_reach_bonus = 0.0
	_reach_stat = 0
	if WEAPON_SPEED_REACH and weapon:
		var stats: Dictionary = _equipped_stats()
		_time_mult = _speed_time_mult()
		_reach_stat = int(stats.get("reach", 0))
		_reach_bonus = float(_reach_stat) * REACH_SCALE
		push_warning("[WEAPON] speed=%d time_mult=%.2f reach=%d reach_bonus=%.2f" \
			% [int(stats.get("speed", 0)), _time_mult, _reach_stat, _reach_bonus])
	# Cache this swing's weapon striker holders (blade / head / end) for the geometry hitbox, and reset the
	# once-per-swing gold-spark latch. The holders don't change mid-swing; their world AABBs are re-measured
	# each active frame (the weapon moves with the hand) in _strike_volumes().
	# Wrath "Quick Hands" scales windup+recovery for faster swings (ATTACK_SPEED; ×1.0 with no perk). Folded
	# into _time_mult so it stacks with the weapon speed stat and applies unarmed too.
	_time_mult *= SkillEffects.get_mult(SkillEffectDef.Channel.ATTACK_SPEED)
	_striker_cache.clear()
	_sparked_this_swing = false
	if WEAPON_GEOMETRY_HITBOX and weapon and _model != null:
		# Scope the striker search to THIS hand's attachment subtree so a dual-wield swing hits only with its
		# own blade (not both hands' geometry). Falls back to the whole model if the hand node isn't found.
		var hand_node: Node = _model.find_child(String(_hand_name), true, false)
		var scope: Node = hand_node if hand_node != null else _model
		for nm: String in ["Part_blade", "Part_head", "Part_end"]:
			for n: Node in scope.find_children(nm, "Node3D", true, false):
				_striker_cache.append(n as Node3D)
	var anim: StringName = &""
	if charged:
		_move = CHARGED_MOVE
		var base: int = _base_attack_damage()
		_damage = int(round(float(base) * (CHARGED_MULT + SkillEffects.get_add(SkillEffectDef.Channel.CHARGED_MULT))))
		push_warning("[WEAPON] swing base=%d charged=true finisher=false combat_damage=%d" \
			% [base, _damage])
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
			push_warning("[WEAPON] swing base=%d charged=false finisher=false combat_damage=%d" \
				% [FIST_BASE_DAMAGE, FIST_BASE_DAMAGE])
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
			# Wrath "Executioner" adds to the finisher multiplier (0.0 with no perk).
			dmg_mult = SWORD_FINISHER_DMG_MULT + SkillEffects.get_add(SkillEffectDef.Channel.FINISHER_MULT)
	# Reuse the fast move's reach / radius / startup / active, overriding only the per-step recovery.
	_move = {
		"startup": FAST_MOVE["startup"],
		"active": FAST_MOVE["active"],
		"recovery": recovery,
		"reach": FAST_MOVE["reach"],
		"radius": FAST_MOVE["radius"],
	}
	var base: int = _base_attack_damage()
	_damage = int(round(float(base) * dmg_mult))
	var is_fin: bool = (step == 2)
	push_warning("[WEAPON] swing base=%d charged=false finisher=%s combat_damage=%d" \
		% [base, str(is_fin), _damage])
	return anim


func _enter(state: int) -> void:
	_state = state
	# Phase 1K: speed scales windup + recovery (not the live/active window); _time_mult is 1.0 when the
	# gate is off or no weapon is held, so timing is byte-identical then.
	match state:
		AttackState.STARTUP:
			_state_time = _move["startup"] * _time_mult
		AttackState.ACTIVE:
			_state_time = _move["active"]
			_hit_this_swing.clear()
		AttackState.RECOVERY:
			var rec: float = _move["recovery"] * _time_mult
			_state_time = rec
			if _animator != null and _rec_anim != &"":
				_animator.request_action(_rec_anim, rec)


func _end_swing() -> void:
	_state = AttackState.NONE
	_state_time = 0.0


func _total_time() -> float:
	# windup + recovery scale with speed (Phase 1K); the live/active window does not. _time_mult is 1.0
	# when the gate is off / no weapon, so this is byte-identical then.
	return (_move["startup"] + _move["recovery"]) * _time_mult + _move["active"]


## Sweeps this active frame's hit volume(s) — the equipped weapon's blade/head/end geometry (or the legacy
## player-front sphere for fists / flag off) — and routes each damageable hit to its bucket:
##   • Enemy/combatant (apply_damage, not a HarvestableStructure) → combat_damage (offense-scaled).
##   • WOOD harvestable (apply_damage OR scattered WorldHarvest.chop) → harvest_amount (chop_power, 1D).
##   • Other-material harvestable (stone/rock/ore) → stone_amount (blunt_power, 1I) or flat fallback.
## The buckets are DECOUPLED (offense never leaks into harvest). Health-bar targets get a RED confirm
## marker; a strike on non-damageable world geometry emits one GOLD spark per swing. See _apply_hit_to.
func _do_hit_scan() -> void:
	if _body == null or _model == null:
		return
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	if space == null:
		return
	# The model faces -Z at yaw 0, so its forward is (sin y, 0, cos y) — same convention the controller
	# uses for the dodge-roll heading. The aim pitch tilts it up/down (spherical forward, + = up) so the
	# swing's capture volume follows where the player is looking.
	var yaw: float = _model.rotation.y
	var cp: float = cos(_aim_pitch)
	var fwd: Vector3 = Vector3(sin(yaw) * cp, sin(_aim_pitch), cos(yaw) * cp)
	var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	params.shape = _sphere
	params.collide_with_bodies = true
	params.collide_with_areas = false

	# Pre-compute the harvest amounts once per hit-scan call (all independent of combat_damage):
	#   harvest_amount — chop_power formula (WOOD bucket, Phase 1D).
	#   stone_amount   — blunt_power formula (STONE/ORE bucket, Phase 1I §9; symmetric to wood).
	#   flat_hit_damage — the pre-Phase-1E flat constant (any OTHER material stays on the flat fallback).
	# combat_damage (_damage) is already stored from _start_swing / _next_sword_combo.
	var flat_hit_damage: int = WEAPON_BASE_DAMAGE if _is_weapon_equipped() else FIST_BASE_DAMAGE
	# WOOD bucket: the shared chop-power formula (identical to the [E] auto-harvest — see wood_chop_amount).
	var harvest_amount: int = wood_chop_amount()
	var stone_amount: int = flat_hit_damage
	var harvest_blunt_power: float = 0.0
	if WEAPON_STATS_HARVEST:
		var harvest_weapon_id: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON)
		if harvest_weapon_id == "":
			harvest_weapon_id = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED)
		if harvest_weapon_id != "":
			var harvest_bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(harvest_weapon_id))
			if harvest_bp != null:
				var harvest_stats: Dictionary = harvest_bp.get_stats()
				# STONE/ORE bucket: same shape as wood, driven by blunt_power (§9).
				harvest_blunt_power = harvest_stats.get("blunt_power", 0.0)
				if harvest_blunt_power > 0.0:
					var smult: float = clampf(harvest_blunt_power / BLUNT_REFERENCE, STONE_BLUNT_FLOOR, STONE_BLUNT_CEILING)
					stone_amount = maxi(1, roundi(float(WEAPON_BASE_DAMAGE) * smult))

	# Phase: the swing's hit volume(s) follow the equipped weapon's blade/head/end geometry (or the legacy
	# player-front sphere for fists / flag off). Each volume queries the DAMAGEABLE layer (route damage +
	# red confirm marker) and — for armed swings — the WORLD layer (one gold spark on terrain/prop contact).
	var fx_world: Node = _fx_world()
	for vol: Dictionary in _strike_volumes(fwd):
		var center: Vector3 = vol["center"]
		var radius: float = vol["radius"]
		# A "world_spark" volume follows the actual weapon geometry; the forgiving front capture sphere is
		# tagged false so it neither traces a debug blob nor sparks on the ground/terrain every swing.
		var is_geom: bool = bool(vol.get("world_spark", true))
		_sphere.radius = radius
		params.transform = Transform3D(Basis(), center)
		if HITBOX_DEBUG_DRAW and WEAPON_GEOMETRY_HITBOX and _is_weapon_equipped() and is_geom:
			OverworldHitFx.spawn_marker(fx_world, center, OverworldHitFx.HITBOX_FAINT, radius, 0.06)
		# Damageable layer (enemies + harvestables = the "has a health bar" set).
		params.collision_mask = DAMAGEABLE_MASK | AMBIENT_MELEE_MASK
		for hit: Dictionary in space.intersect_shape(params, 8):
			var col: Object = hit.get("collider")
			if col == null or not is_instance_valid(col):
				continue
			if _hit_this_swing.has(col.get_instance_id()):
				continue
			if col.has_method(&"can_receive_overworld_melee") and not col.can_receive_overworld_melee(_body,fwd):
				continue
			_apply_hit_to(col, center, fwd, flat_hit_damage, harvest_amount, stone_amount,
				harvest_blunt_power, fx_world)
		# World layer (terrain / props = no health bar): one gold-spark burst per swing, armed swings only.
		# Damageables also sit on the world layer (e.g. TargetDummy is on layer 1 + 3), so skip them here —
		# they get the red marker via the damageable pass; only genuine non-damageable geometry sparks gold.
		# Only the blade-geometry volumes spark (the forgiving capture sphere would spark on the ground).
		if WEAPON_GEOMETRY_HITBOX and _is_weapon_equipped() and is_geom and not _sparked_this_swing:
			params.collision_mask = WORLD_MASK
			for whit: Dictionary in space.intersect_shape(params, 4):
				var wc: Object = whit.get("collider")
				if wc == null or not is_instance_valid(wc) or _is_damageable(wc):
					continue
				OverworldHitFx.spawn_sparks(fx_world, center)
				_sparked_this_swing = true
				break


## Routes a single damageable hit to its bucket (enemy combat / wood / stone / other) — the Phase 1D–1K
## logic, unchanged — and drops a RED confirm marker at the contact (a health-bar target was struck).
## `col` must already be deduped against _hit_this_swing by the caller.
func _apply_hit_to(col: Object, contact: Vector3, fwd: Vector3, flat_hit_damage: int, harvest_amount: int,
		stone_amount: int, harvest_blunt_power: float, fx_world: Node) -> void:
	var id: int = col.get_instance_id()
	if col.has_method("apply_damage"):
		_hit_this_swing[id] = true
		if col is HarvestableStructure:
			# Scripted harvestable (TreeHarvestable, BushHarvestable, RockHarvestable, OreVeinHarvestable).
			var hs_kind: StringName = StringName((col as Node3D).get_meta(
					SceneAssetRegistry.HARVEST_KIND_META, &""))
			if hs_kind == SceneAssetRegistry.HARVEST_WOOD:
				push_warning("[HARVEST] wood path (scripted) amount=%d" % harvest_amount)
				col.apply_damage(harvest_amount, _body)
			elif hs_kind == SceneAssetRegistry.HARVEST_STONE:
				push_warning("[HARVEST] stone path (scripted) blunt_power=%.1f amount=%d" \
					% [harvest_blunt_power, stone_amount])
				col.apply_damage(stone_amount, _body)
			else:
				col.apply_damage(flat_hit_damage, _body)
		else:
			# ENEMY bucket: offense-scaled combat_damage with the Phase 1K clinch penalty + the 1H packet.
			# Fold the Wrath melee-damage perks (MELEE_DAMAGE + Berserker LOW_HP) into the clinch factor so
			# every downstream path (packet portions + the flat int) scales by them. 1.0 with no perks.
			var clinch: float = _clinch_mult(col as Node3D) * _combat_damage_mult()
			if WEAPON_DAMAGE_PACKET and _is_weapon_equipped() and col.has_method("apply_damage_packet"):
				var packet: DamagePacket = _build_combat_packet(col as Node3D, fwd)
				if packet != null:
					if clinch != 1.0:
						packet.slash *= clinch
						packet.pierce *= clinch
						packet.chop *= clinch
						packet.blunt *= clinch
					col.apply_damage_packet(packet, _body)
				else:
					col.apply_damage(_damage if clinch == 1.0 else int(round(float(_damage) * clinch)), _body)
			else:
				col.apply_damage(_damage if clinch == 1.0 else int(round(float(_damage) * clinch)), _body)
		OverworldHitFx.spawn_marker(fx_world, contact)   # red: a health-bar target was hit.
	elif WorldHarvest.is_harvestable(col):
		# Path A scattered nodes (plain GLBs — no apply_damage seam). HARVEST_KIND_META is stamped at spawn.
		_hit_this_swing[id] = true
		var wa_kind: StringName = StringName((col as Node3D).get_meta(
				SceneAssetRegistry.HARVEST_KIND_META, &""))
		if wa_kind == SceneAssetRegistry.HARVEST_WOOD:
			push_warning("[HARVEST] wood path (scattered) amount=%d" % harvest_amount)
			WorldHarvest.chop(col as Node3D, harvest_amount, _body)
		elif wa_kind == SceneAssetRegistry.HARVEST_STONE:
			push_warning("[HARVEST] stone path (scattered) blunt_power=%.1f amount=%d" \
				% [harvest_blunt_power, stone_amount])
			WorldHarvest.chop(col as Node3D, stone_amount, _body)
		else:
			WorldHarvest.chop(col as Node3D, flat_hit_damage, _body)
		OverworldHitFx.spawn_marker(fx_world, contact)   # red: a scattered harvestable (combat bar) was hit.


## The hit-volume sample spheres for this active frame. When armed with the geometry hitbox on, samples a
## coarse capsule along each cached striker part's CURRENT world AABB (so the volumes follow the swinging
## blade/head/end). Falls back to the single legacy player-front sphere for fists / flag off / no striker
## geometry — preserving the old reach (incl. the Phase 1K reach bonus). Returns [{center, radius}, …].
func _strike_volumes(fwd: Vector3) -> Array:
	var vols: Array = []
	if WEAPON_GEOMETRY_HITBOX and _is_weapon_equipped():
		for holder: Node3D in _striker_cache:
			if holder == null or not is_instance_valid(holder):
				continue
			var ab: AABB = _world_aabb(holder)
			if ab.size.length() < 0.0001:
				continue
			var size: Vector3 = ab.size
			var axis: int = _longest_axis(size)
			var radius: float = _other_axes_max(size, axis) * 0.5 + HITBOX_MARGIN
			var mid: Vector3 = ab.position + size * 0.5
			for k: int in range(HITBOX_SAMPLES):
				var t: float = (float(k) + 0.5) / float(HITBOX_SAMPLES)
				vols.append({"center": _set_axis(mid, axis, ab.position[axis] + size[axis] * t),
					"radius": radius, "world_spark": true})
	# ALWAYS include the forgiving player-front capture sphere — not just as a fallback. The thin
	# blade-geometry spheres sweep only where the actual blade is, across the few active frames, so they
	# can slip past a target between frames (a palm trunk, an enemy at the arc edge), leaving the hit
	# unregistered. This generous sphere guarantees a swing connects with whatever is in front of the
	# player; the per-swing dedup (_hit_this_swing) stops it double-hitting a target a blade sphere also
	# caught. Tagged world_spark:false so it doesn't trace a debug blob or spark on the ground each swing.
	var center: Vector3 = _body.global_position + fwd * (float(_move["reach"]) + _reach_bonus) \
		+ Vector3(0.0, HIT_HEIGHT, 0.0)
	vols.append({"center": center, "radius": float(_move["radius"]), "world_spark": false})
	return vols


## The world-space AABB enclosing every MeshInstance3D under `node` (the live, animated weapon part).
static func _world_aabb(node: Node3D) -> AABB:
	var out: AABB = AABB()
	var have: bool = false
	for n: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var wb: AABB = mi.global_transform * mi.get_aabb()
		out = out.merge(wb) if have else wb
		have = true
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var wb: AABB = (node as MeshInstance3D).global_transform * (node as MeshInstance3D).get_aabb()
		out = out.merge(wb) if have else wb
	return out


## Index (0/1/2) of the largest component of `size`.
static func _longest_axis(size: Vector3) -> int:
	if size.x >= size.y and size.x >= size.z:
		return 0
	return 1 if size.y >= size.z else 2


## The larger of the two components of `size` NOT on `axis` (the part's girth, for the sample radius).
static func _other_axes_max(size: Vector3, axis: int) -> float:
	var m: float = 0.0
	for i: int in range(3):
		if i != axis:
			m = maxf(m, size[i])
	return m


## `v` with component `axis` set to `val` (Vector3 has no indexed write).
static func _set_axis(v: Vector3, axis: int, val: float) -> Vector3:
	match axis:
		0: v.x = val
		1: v.y = val
		_: v.z = val
	return v


## The world node to parent transient hit FX under (the player's parent / level root).
func _fx_world() -> Node:
	return _body.get_parent() if _body != null else null


## True when `col` is a health-bar target (enemy / scripted or scattered harvestable) — i.e. it should
## get a RED marker, not gold sparks, even though it may also sit on the solid world layer.
func _is_damageable(col: Object) -> bool:
	return col.has_method("apply_damage") or WorldHarvest.is_harvestable(col)


## Builds the enemy-bucket DamagePacket (Phase 1H): splits the already-computed combat_damage (_damage)
## across the equipped blade's profile percentages. Because the four percentages sum to 100, the float
## portions sum back to exactly _damage — so the target's naive resolver deals identical damage to the
## old flat-int path. Returns null when no weapon/blueprint resolves or the equipped weapon has no blade
## profile (e.g. an axe/bow head, pct sum 0); the caller then uses the identical legacy int path.
## stagger_power (= weapon weight) and hit_dir (attacker → target) are carried for 1I; unused now.
func _build_combat_packet(target: Node3D, fwd: Vector3) -> DamagePacket:
	var weapon_id: String = _equipped_weapon_id()
	if weapon_id == "":
		return null
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(weapon_id))
	if bp == null:
		return null
	var stats: Dictionary = bp.get_stats()
	var s_pct: int = int(stats.get("slash_pct", 0))
	var p_pct: int = int(stats.get("pierce_pct", 0))
	var c_pct: int = int(stats.get("chop_pct", 0))
	var b_pct: int = int(stats.get("blunt_pct", 0))
	if s_pct + p_pct + c_pct + b_pct <= 0:
		return null   # no blade profile → caller uses the identical legacy int path
	var dmg: float = float(_damage)
	var packet: DamagePacket = DamagePacket.new()
	packet.slash  = dmg * float(s_pct) / 100.0
	packet.pierce = dmg * float(p_pct) / 100.0
	packet.chop   = dmg * float(c_pct) / 100.0
	packet.blunt  = dmg * float(b_pct) / 100.0
	packet.stagger_power = float(stats.get("weight", 0))   # placeholder; consumed in 1I (§7)
	packet.source = _body
	var to_target: Vector3 = target.global_position - _body.global_position
	to_target.y = 0.0
	packet.hit_dir = to_target.normalized() if to_target.length() > 0.001 else fwd
	# Shadow "Venom Blade" perk: a poison DoT rider the target's resolver applies alongside its four portions.
	if SkillEffects.has_flag(SkillEffectDef.Channel.POISON):
		packet.riders.append({&"kind": &"poison", &"per_tick": POISON_PER_TICK})
	push_warning("[COMBAT] packet s/p/c/b=%.1f/%.1f/%.1f/%.1f total=%.1f (naive)" \
		% [packet.slash, packet.pierce, packet.chop, packet.blunt, packet.total()])
	return packet


## The equipped weapon blueprint's aggregated stats ({} when nothing/no blueprint is held). Reuses the
## WEAPON-then-TWO_HANDED resolution the damage/harvest paths use.
func _equipped_stats() -> Dictionary:
	var wid: String = _equipped_weapon_id()
	if wid == "":
		return {}
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(wid))
	return bp.get_stats() if bp != null else {}


## Swing-timing multiplier from the equipped weapon's `speed` (Phase 1K). Negative speed (heavy) → > 1.0
## (slower); positive (light) → < 1.0 (faster). 1.0 when the gate is off or no weapon is held.
func _speed_time_mult() -> float:
	if not WEAPON_SPEED_REACH or not _is_weapon_equipped():
		return 1.0
	var spd: int = int(_equipped_stats().get("speed", 0))
	return clampf(1.0 - spd * SPEED_TIME_K, 0.6, 1.8)


## Close-quarters damage multiplier for a combat hit on `target` (Phase 1K). A long weapon (high reach)
## is helpless once the target is inside its point: when the target is closer than the dead-zone
## min_range it returns CLINCH_PENALTY; otherwise 1.0. Short weapons (small _reach_bonus) have a
## negligible dead zone. Uses the per-swing cached _reach_bonus, so it's gate/weapon-aware for free.
func _clinch_mult(target: Node3D) -> float:
	if not WEAPON_SPEED_REACH or _reach_bonus <= 0.0 or target == null:
		return 1.0
	var min_range: float = _reach_bonus * CLINCH_FRACTION
	var d: Vector3 = target.global_position - _body.global_position
	d.y = 0.0
	var dist: float = d.length()
	if dist < min_range:
		push_warning("[WEAPON] clinch: dist=%.2f < min=%.2f → x%.2f" % [dist, min_range, CLINCH_PENALTY])
		return CLINCH_PENALTY
	return 1.0


## Combined melee-damage multiplier from Wrath skill perks: MELEE_DAMAGE always, plus the Berserker
## LOW_HP_DAMAGE bonus while below half health. 1.0 with nothing invested. Applied to the ENEMY bucket
## only (harvest yields are a decoupled bucket and must not pick this up).
func _combat_damage_mult() -> float:
	var m: float = SkillEffects.get_mult(SkillEffectDef.Channel.MELEE_DAMAGE)
	if PlayerVitals.current_health * 2 < PlayerVitals.max_health:
		m *= SkillEffects.get_mult(SkillEffectDef.Channel.LOW_HP_DAMAGE)
	return m


## True when this hand holds a weapon (one-handed or two-handed). Treated as a sword for now.
func _is_weapon_equipped() -> bool:
	return _equipped_weapon_id() != ""
