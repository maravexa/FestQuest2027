class_name TargetDummy
extends CharacterBody3D

## A simple practice target for the overworld melee combat: a plain white capsule with 20 HP and a
## floating health bar. It implements the overworld "damageable" seam — any attacker that finds it via
## a physics query and calls `apply_damage(amount, source)` chips its health. At 0 HP it tips over and
## despawns.
##
## Collision: it sits on the solid body layer (so the player bumps into it) AND a dedicated DAMAGEABLE
## layer that melee hit-scans mask against, and it collides with the world (layer 1) so gravity rests
## it on the terrain. See OverworldMelee.DAMAGEABLE_MASK — the two must agree.

## Physics layer (1-based, as the set_collision_*_value API expects) marking a body as damageable by
## melee. OverworldMelee.DAMAGEABLE_MASK is the matching bitmask (1 << (DAMAGEABLE_LAYER - 1)).
const DAMAGEABLE_LAYER: int = 3
## Starting / maximum health.
const MAX_HP: int = 20
## Fall acceleration while not yet resting on the ground (mirrors the player's take-off gravity).
const GRAVITY: float = 18.0
## Capsule dimensions — origin sits at the FEET, so spawners can drop it straight onto the terrain.
const BODY_RADIUS: float = 0.4
const BODY_HEIGHT: float = 1.8

# --- Combat matrix (docs/systems/combat/damage.md §11 — starting values) -------------------------------------
## true = full per-portion matrix resolution (shield → armor → flesh, bleed, stagger, regen).
## false = Phase 1H naive sum (flesh = packet.total()), byte-identical to pre-1I.
const WEAPON_MATRIX: bool = true

## true = apply composable packet riders (silver vs-creature-type flesh multiplier, fire burn DoT) AFTER
## the core four-type resolution (ranged spec §5). Inert until a ranged source emits riders — melee packets
## carry none — so this is byte-identical to pre-ranged today.
const RIDERS_ENABLED: bool = true

## Flesh damage multiplier per portion (§3/§11).
const FLESH_MULT: Dictionary = {"slash": 1.30, "pierce": 0.95, "chop": 1.15, "blunt": 1.05}
## Per-portion contribution to stagger/poise (§7/§11).
const STAGGER_WEIGHT: Dictionary = {"slash": 0.3, "pierce": 0.2, "chop": 0.6, "blunt": 1.0}
## Shield integrity damage multiplier per portion (§4/§11).
const SHIELD_DMG: Dictionary = {"slash": 0.25, "pierce": 0.20, "chop": 2.0, "blunt": 0.30}
## Fraction of a blocked portion that leaks to flesh through the shield (§4/§11).
const FLESH_LEAK: Dictionary = {"slash": 0.0, "pierce": 0.0, "chop": 0.25, "blunt": 0.40}
## Chance a pierce portion bypasses the shield entirely (§4/§11).
const PIERCE_BYPASS_CHANCE: float = 0.35
## Armor effectiveness multiplier per portion (§5/§11).
const ARMOR_EFFECT: Dictionary = {"slash": 1.30, "pierce": 0.60, "chop": 1.0, "blunt": 0.50}
## Flat armor-integrity damage per portion that reaches armor (chop/blunt only; §5/§11).
const ARMOR_INTEGRITY_DMG: Dictionary = {"slash": 0.0, "pierce": 0.0, "chop": 1.5, "blunt": 0.8}
## Bleed (§6/§11).
const BLEED_FRACTION: float = 0.15
const BLEED_TICK_INTERVAL: float = 1.0
const BLEED_DURATION: int = 5
const BLEED_MAX_STACKS: int = 5
## Burn rider DoT (ranged spec §5/§9) — mirrors bleed's shape on a SEPARATE accumulator so they coexist.
const BURN_TICK_INTERVAL: float = 1.0
const BURN_DURATION: int = 4
const BURN_MAX_STACKS: int = 6
## Poison rider DoT (Shadow "Venom Blade" perk) — same shape as burn on its own accumulator.
const POISON_TICK_INTERVAL: float = 1.0
const POISON_DURATION: int = 5
const POISON_MAX_STACKS: int = 5
## Stagger / poise (§7/§11).
const POISE_WEIGHT_K: float = 0.02
const STAGGER_WINDOW: float = 1.2
const RESTAGGER_IMMUNITY: float = 2.0
const POISE_REGEN_DELAY: float = 1.5
## Integrity regen (§2/§11). Armor integrity is PERMANENT (never regens).
const SHIELD_REGEN_DELAY: float = 4.0
## Regen RATES — named in §2 but not given a value in §11; 1I starting picks (flat points/sec).
const SHIELD_REGEN_RATE: float = 15.0
const POISE_REGEN_RATE: float = 12.0

## Emitted once when the dummy's health hits zero (before its corpse tween + despawn), so a spawner
## can schedule a respawn at the same spot.
signal died

var _hp: int = MAX_HP
var _dead: bool = false
var _mesh: MeshInstance3D = null
var _mat: StandardMaterial3D = null
var _bar: WorldHealthBar = null

# --- Damageable defensive block (docs/systems/combat/damage.md §2) -------------------------------------------
# All fields default to a FLESH-ONLY target: no shield, no armor, no stagger threshold consumed yet, so
# existing dummies are unchanged. The layered resolver (shield → armor → flesh, bleed, stagger) and the
# regen timers arrive in Phase 1I; this phase only declares the block and sums portions to flesh.
var shield_integrity: float = 0.0
var shield_max: float = 0.0
var shield_arc_deg: float = 120.0   # front-arc width a shield would cover (dormant: shield_max == 0)
var shield_facing: Vector3 = Vector3.FORWARD
var armor_value: float = 0.0
var armor_integrity: float = 0.0
var armor_max: float = 0.0
var poise: float = 0.0
var poise_max: float = 0.0
var bleed_stacks: int = 0
## Creature type for vs-creature-type riders (silver). Default LIVING; set per-enemy when a roster lands.
var living_type: int = Constants.LivingType.LIVING

# --- Matrix runtime state (Phase 1I) ------------------------------------------------------------------
## Bleed DoT: accrues from slash-that-reaches-flesh, ticks on _physics_process.
var _bleed_per_tick: float = 0.0     # hp lost per bleed tick (sum of capped applications)
var _bleed_ticks_left: int = 0       # remaining ticks (refreshed on reapply)
var _bleed_tick_accum: float = 0.0   # time accumulated toward the next tick
## Burn DoT (fire rider) — a SEPARATE accumulator from bleed so the two coexist (ranged spec §5).
var burn_stacks: int = 0
var _burn_per_tick: float = 0.0
var _burn_ticks_left: int = 0
var _burn_tick_accum: float = 0.0
## Poison DoT (Shadow "Venom Blade" rider) — its own accumulator, coexisting with bleed + burn.
var poison_stacks: int = 0
var _poison_per_tick: float = 0.0
var _poison_ticks_left: int = 0
var _poison_tick_accum: float = 0.0
## Stagger: vulnerability window + post-stagger immunity (anti stun-lock).
var _staggered: bool = false
var _stagger_timer: float = 0.0
var _restagger_immunity: float = 0.0
## Seconds since the last hit — gates shield/poise regen (armor never regens).
var _time_since_hit: float = 999.0
## Pierce bypass roll (§4).
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	# Solid on the world body layer (player bumps it) + tagged damageable; collides with the world so
	# gravity settles it onto the terrain.
	collision_layer = 0
	collision_mask = 0
	set_collision_layer_value(1, true)
	set_collision_layer_value(DAMAGEABLE_LAYER, true)
	set_collision_mask_value(1, true)
	_rng.randomize()
	_build_body()
	_build_bar()


func _build_body() -> void:
	var cap_shape: CapsuleShape3D = CapsuleShape3D.new()
	cap_shape.radius = BODY_RADIUS
	cap_shape.height = BODY_HEIGHT
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = cap_shape
	shape.position.y = BODY_HEIGHT * 0.5
	add_child(shape)

	_mesh = MeshInstance3D.new()
	var cap_mesh: CapsuleMesh = CapsuleMesh.new()
	cap_mesh.radius = BODY_RADIUS
	cap_mesh.height = BODY_HEIGHT
	cap_mesh.radial_segments = 10   # budget: keep the practice prop cheap
	cap_mesh.rings = 4
	_mesh.mesh = cap_mesh
	_mesh.position.y = BODY_HEIGHT * 0.5
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.95, 0.95, 0.95)
	_mat.roughness = 1.0
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)


func _build_bar() -> void:
	_bar = WorldHealthBar.new()
	_bar.position.y = BODY_HEIGHT + 0.4   # float just above the head
	add_child(_bar)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	if WEAPON_MATRIX:
		_tick_matrix(delta)
		if _dead:
			return   # a bleed tick may have killed us this frame
	# Settle onto the ground; the dummy never walks, so horizontal velocity stays zero.
	velocity.x = 0.0
	velocity.z = 0.0
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()


## The overworld damageable seam. Subtracts `amount`, updates the bar, flashes red, and dies at 0.
## `source` is the attacker (unused for now; here so future knockback / aggro can read it).
func apply_damage(amount: int, _source: Node = null) -> void:
	if _dead or amount <= 0:
		return
	_hp = maxi(_hp - amount, 0)
	if _bar != null:
		_bar.set_fraction(float(_hp) / float(MAX_HP))
	FloatingDamageText.spawn_above(self, amount, BODY_HEIGHT + 0.7)
	_flash()
	if _hp <= 0:
		_die()


## The packet damage seam. With WEAPON_MATRIX on, runs the full §8 per-portion pipeline (shield → armor →
## flesh, + bleed + stagger); with it off, falls back to the Phase 1H naive sum (byte-identical to pre-1I:
## flesh = packet.total()). Returns the §8 output dict.
func apply_damage_packet(packet: DamagePacket, source: Node = null) -> Dictionary:
	if _dead:
		return {"flesh_dmg": 0, "shield_broke": false, "armor_remaining": armor_integrity,
			"staggered": false, "bleed_applied": 0.0}
	if not WEAPON_MATRIX:
		# Phase 1H naive fallback — byte-identical behaviour.
		var naive: int = int(round(packet.total()))
		apply_damage(naive, source)
		return {"flesh_dmg": naive, "shield_broke": false, "staggered": false}
	return _resolve_matrix(packet, source)


## Full per-portion resolution (docs/systems/combat/damage.md §8). Resolves each of the four portions
## independently through the target's own layers — this is what makes hybrid component builds feel hybrid.
func _resolve_matrix(packet: DamagePacket, source: Node) -> Dictionary:
	_time_since_hit = 0.0
	# 1. SPLIT — portions as authored by the attacker (already offense × profile%, post-mults).
	var portion: Dictionary = {"slash": packet.slash, "pierce": packet.pierce,
			"chop": packet.chop, "blunt": packet.blunt}
	var survivor: Dictionary = {"slash": 0.0, "pierce": 0.0, "chop": 0.0, "blunt": 0.0}
	# Force transmitted to the body for stagger purposes (blunt transmits full stagger even when blocked).
	var stagger_portion: Dictionary = portion.duplicate()
	var shield_broke: bool = false

	# 2. SHIELD — front-arc only; flank/rear/no-shield skips this layer entirely.
	var shield_engaged: bool = shield_integrity > 0.0 and _hit_in_shield_arc(packet.hit_dir)
	if shield_engaged:
		for t: String in portion:
			var amt: float = portion[t]
			if amt <= 0.0:
				survivor[t] = 0.0
				stagger_portion[t] = 0.0
				continue
			match t:
				"slash":
					shield_integrity -= amt * float(SHIELD_DMG["slash"])
					survivor[t] = 0.0                                    # blocked, no leak
					stagger_portion[t] = 0.0
				"chop":
					shield_integrity -= amt * float(SHIELD_DMG["chop"])  # destroys integrity fast
					survivor[t] = amt * float(FLESH_LEAK["chop"])        # small leak through
					stagger_portion[t] = survivor[t]
				"pierce":
					var roll: float = _rng.randf()
					if roll < PIERCE_BYPASS_CHANCE:
						survivor[t] = amt                                # slips past, full magnitude
						stagger_portion[t] = amt
						push_warning("[COMBAT] pierce bypass roll=%.2f < %.2f SUCCESS" % [roll, PIERCE_BYPASS_CHANCE])
					else:
						shield_integrity -= amt * float(SHIELD_DMG["pierce"])
						survivor[t] = 0.0
						stagger_portion[t] = 0.0
						push_warning("[COMBAT] pierce bypass roll=%.2f >= %.2f FAIL" % [roll, PIERCE_BYPASS_CHANCE])
				"blunt":
					shield_integrity -= amt * float(SHIELD_DMG["blunt"])
					survivor[t] = amt * float(FLESH_LEAK["blunt"])       # transmits a fraction
					stagger_portion[t] = amt                             # FULL stagger even when blocked
		if shield_integrity <= 0.0:
			shield_integrity = 0.0
			shield_broke = true
	else:
		survivor = portion.duplicate()   # no shield engaged → every portion survives intact

	# 3. ARMOR — non-directional reduction scaled by remaining integrity; chop/blunt degrade it.
	if armor_max > 0.0 and armor_integrity > 0.0:
		var integ_loss: float = 0.0
		for t: String in survivor:
			var amt: float = survivor[t]
			if amt <= 0.0:
				continue
			var reduction: float = armor_value * (armor_integrity / armor_max) * float(ARMOR_EFFECT[t])
			survivor[t] = maxf(0.0, amt - reduction)
			integ_loss += float(ARMOR_INTEGRITY_DMG[t])   # flat per-type (chop 1.5 / blunt 0.8; else 0)
		armor_integrity = maxf(0.0, armor_integrity - integ_loss)

	# 4. FLESH — per-type multiplier; slash-to-flesh feeds bleed.
	var flesh_dmg_f: float = 0.0
	for t: String in survivor:
		flesh_dmg_f += survivor[t] * float(FLESH_MULT[t])
	# Rider: silver (and any vs-creature-type multiplier) scales flesh by the target's living_type (§5).
	if RIDERS_ENABLED and not packet.riders.is_empty():
		flesh_dmg_f *= _riders_flesh_mult(packet.riders)
	var flesh_dmg: int = int(round(flesh_dmg_f))
	var slash_to_flesh: float = float(survivor["slash"])
	if flesh_dmg > 0:
		apply_damage(flesh_dmg, source)   # reuses bar / flash / death

	# 4b. BLEED — slash-that-reached-flesh only; capped stacks, duration refreshed on reapply (§6).
	var bleed_applied: float = 0.0
	if slash_to_flesh > 0.0:
		bleed_applied = slash_to_flesh * BLEED_FRACTION
		if bleed_stacks < BLEED_MAX_STACKS:
			bleed_stacks += 1
			_bleed_per_tick += bleed_applied
		_bleed_ticks_left = BLEED_DURATION
		push_warning("[COMBAT] bleed +%.2f stacks=%d" % [bleed_applied, bleed_stacks])

	# 4c. BURN — fire rider DoT; a SEPARATE accumulator from bleed so the two coexist (§5).
	var burn_applied: float = 0.0
	if RIDERS_ENABLED and not packet.riders.is_empty():
		burn_applied = _apply_burn_riders(packet.riders)
		# 4d. POISON — Shadow "Venom Blade" rider DoT; its own accumulator alongside bleed + burn.
		_apply_poison_riders(packet.riders)

	# 5. STAGGER — weighted by portion + weapon weight; blunt's transmitted force counts in full (§7).
	var staggered_now: bool = _accumulate_stagger(stagger_portion, packet.stagger_power)

	push_warning("[COMBAT] packet s/p/c/b=%.1f/%.1f/%.1f/%.1f → shield(%s) → armor(%.1f) → flesh=%d stagger=%s bleed=%.2f burn=%.2f" \
		% [packet.slash, packet.pierce, packet.chop, packet.blunt,
			("brk" if shield_broke else ("up" if shield_engaged else "none")),
			armor_integrity, flesh_dmg, str(staggered_now), bleed_applied, burn_applied])
	return {
		"flesh_dmg": flesh_dmg,
		"shield_broke": shield_broke,
		"armor_remaining": armor_integrity,
		"staggered": staggered_now,
		"bleed_applied": bleed_applied,
		"burn_applied": burn_applied,
	}


## True when an incoming hit_dir (attacker → target) lands within the shield's front arc. A front hit
## comes FROM the front: target → attacker (= -hit_dir) aligns with shield_facing. A degenerate hit_dir
## is treated as a front hit (conservative). Flank/rear → false → shield layer skipped.
func _hit_in_shield_arc(hit_dir: Vector3) -> bool:
	var to_attacker: Vector3 = -hit_dir
	to_attacker.y = 0.0
	if to_attacker.length() < 0.001:
		return true
	var facing: Vector3 = shield_facing
	facing.y = 0.0
	if facing.length() < 0.001:
		facing = Vector3.FORWARD
	var ang: float = to_attacker.normalized().angle_to(facing.normalized())
	return ang <= deg_to_rad(shield_arc_deg * 0.5)


## Adds this hit's weighted stagger to poise and triggers a stagger when poise fills. Weapon weight
## (carried in packet.stagger_power) scales the whole contribution. Returns true if a stagger fired.
## No-op for poise_max == 0 (a target with no stagger threshold), during the immunity window, or while
## already staggered — so there is no stun-lock.
func _accumulate_stagger(stagger_portion: Dictionary, weapon_weight: float) -> bool:
	if poise_max <= 0.0 or _restagger_immunity > 0.0 or _staggered:
		return false
	var stagger_sum: float = 0.0
	for t: String in stagger_portion:
		stagger_sum += float(stagger_portion[t]) * float(STAGGER_WEIGHT[t])
	var stagger_applied: float = stagger_sum * (1.0 + weapon_weight * POISE_WEIGHT_K)
	poise += stagger_applied
	if poise >= poise_max:
		_staggered = true
		_stagger_timer = STAGGER_WINDOW
		_restagger_immunity = RESTAGGER_IMMUNITY
		poise = 0.0
		push_warning("[COMBAT] STAGGER! window=%.1fs immunity=%.1fs" % [STAGGER_WINDOW, RESTAGGER_IMMUNITY])
		return true
	return false


## Composite vs-creature-type flesh multiplier from any "silver"-style riders, selected by this target's
## living_type (UNDEAD → vs_undead, LIVING → vs_living, MECH → neutral). Composes if several are present.
func _riders_flesh_mult(riders: Array[Dictionary]) -> float:
	var m: float = 1.0
	for r: Dictionary in riders:
		if r.get(&"kind", &"") != &"silver":
			continue
		match living_type:
			Constants.LivingType.UNDEAD:
				m *= float(r.get(&"vs_undead", 1.0))
			Constants.LivingType.LIVING:
				m *= float(r.get(&"vs_living", 1.0))
			_:
				pass   # MECH (or unknown): silver is neutral
	return m


## Applies any "burn" (fire) riders: pushes a stack onto the burn accumulator (separate from bleed),
## capped + duration-refreshed like bleed. Returns the burn-per-tick added this hit (0.0 if none).
func _apply_burn_riders(riders: Array[Dictionary]) -> float:
	var applied: float = 0.0
	for r: Dictionary in riders:
		if r.get(&"kind", &"") != &"burn":
			continue
		var per_tick: float = float(r.get(&"per_tick", 0.0))
		if per_tick <= 0.0:
			continue
		applied += per_tick
		if burn_stacks < BURN_MAX_STACKS:
			burn_stacks += 1
			_burn_per_tick += per_tick
		_burn_ticks_left = BURN_DURATION
	if applied > 0.0:
		push_warning("[COMBAT] burn +%.2f stacks=%d" % [applied, burn_stacks])
	return applied


## Applies any "poison" riders (Shadow "Venom Blade"): pushes a stack onto the poison accumulator,
## capped + duration-refreshed like burn/bleed. Returns the poison-per-tick added this hit (0.0 if none).
func _apply_poison_riders(riders: Array[Dictionary]) -> float:
	var applied: float = 0.0
	for r: Dictionary in riders:
		if r.get(&"kind", &"") != &"poison":
			continue
		var per_tick: float = float(r.get(&"per_tick", 0.0))
		if per_tick <= 0.0:
			continue
		applied += per_tick
		if poison_stacks < POISON_MAX_STACKS:
			poison_stacks += 1
			_poison_per_tick += per_tick
		_poison_ticks_left = POISON_DURATION
	if applied > 0.0:
		push_warning("[COMBAT] poison +%.2f stacks=%d" % [applied, poison_stacks])
	return applied


## Per-frame matrix upkeep (bleed ticks, stagger window/immunity countdowns, shield + poise regen). Only
## runs when WEAPON_MATRIX is on; armor integrity is permanent and is never regenerated here.
func _tick_matrix(delta: float) -> void:
	_time_since_hit += delta
	# Stagger window then post-stagger immunity countdowns.
	if _stagger_timer > 0.0:
		_stagger_timer -= delta
		if _stagger_timer <= 0.0:
			_staggered = false
	if _restagger_immunity > 0.0:
		_restagger_immunity -= delta
	# Bleed DoT — fixed-interval ticks; clears when the duration runs out.
	if _bleed_ticks_left > 0 and _bleed_per_tick > 0.0:
		_bleed_tick_accum += delta
		while _bleed_tick_accum >= BLEED_TICK_INTERVAL and _bleed_ticks_left > 0:
			_bleed_tick_accum -= BLEED_TICK_INTERVAL
			_bleed_ticks_left -= 1
			var tick_dmg: int = maxi(1, int(round(_bleed_per_tick)))
			push_warning("[COMBAT] bleed tick stacks=%d hp_dmg=%d ticks_left=%d" % [bleed_stacks, tick_dmg, _bleed_ticks_left])
			apply_damage(tick_dmg, null)
			if _dead:
				return
			if _bleed_ticks_left <= 0:
				_bleed_per_tick = 0.0
				bleed_stacks = 0
	# Burn DoT — same fixed-interval shape as bleed, on its own accumulator (ranged spec §5).
	if _burn_ticks_left > 0 and _burn_per_tick > 0.0:
		_burn_tick_accum += delta
		while _burn_tick_accum >= BURN_TICK_INTERVAL and _burn_ticks_left > 0:
			_burn_tick_accum -= BURN_TICK_INTERVAL
			_burn_ticks_left -= 1
			var burn_tick_dmg: int = maxi(1, int(round(_burn_per_tick)))
			push_warning("[COMBAT] burn tick stacks=%d hp_dmg=%d ticks_left=%d" % [burn_stacks, burn_tick_dmg, _burn_ticks_left])
			apply_damage(burn_tick_dmg, null)
			if _dead:
				return
			if _burn_ticks_left <= 0:
				_burn_per_tick = 0.0
				burn_stacks = 0
	# Poison DoT — same fixed-interval shape as burn/bleed, on its own accumulator (Shadow "Venom Blade").
	if _poison_ticks_left > 0 and _poison_per_tick > 0.0:
		_poison_tick_accum += delta
		while _poison_tick_accum >= POISON_TICK_INTERVAL and _poison_ticks_left > 0:
			_poison_tick_accum -= POISON_TICK_INTERVAL
			_poison_ticks_left -= 1
			var poison_tick_dmg: int = maxi(1, int(round(_poison_per_tick)))
			push_warning("[COMBAT] poison tick stacks=%d hp_dmg=%d ticks_left=%d" % [poison_stacks, poison_tick_dmg, _poison_ticks_left])
			apply_damage(poison_tick_dmg, null)
			if _dead:
				return
			if _poison_ticks_left <= 0:
				_poison_per_tick = 0.0
				poison_stacks = 0
	# Shield integrity regen after the disengage delay (armor never regens; poise below).
	if shield_max > 0.0 and shield_integrity < shield_max and _time_since_hit >= SHIELD_REGEN_DELAY:
		shield_integrity = minf(shield_max, shield_integrity + SHIELD_REGEN_RATE * delta)
	# Poise regen after its delay (not while staggered).
	if poise > 0.0 and not _staggered and _time_since_hit >= POISE_REGEN_DELAY:
		poise = maxf(0.0, poise - POISE_REGEN_RATE * delta)


## A brief red hit-flash for feedback.
func _flash() -> void:
	if _mat == null:
		return
	_mat.albedo_color = Color(1.0, 0.35, 0.35)
	var tw: Tween = create_tween()
	tw.tween_property(_mat, "albedo_color", Color(0.95, 0.95, 0.95), 0.18)


## Tip over, sink, and despawn. Collision is cleared first so a corpse mid-fall blocks nothing and
## can't be hit again.
func _die() -> void:
	_dead = true
	collision_layer = 0
	collision_mask = 0
	if _bar != null:
		_bar.visible = false
	died.emit()
	var tw: Tween = create_tween()
	tw.tween_property(_mesh, "rotation:z", PI * 0.5, 0.45)
	tw.parallel().tween_property(self, "position:y", position.y - 0.4, 0.45)
	tw.tween_callback(queue_free)
