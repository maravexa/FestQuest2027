## TDEnemy — a creep walking the path toward the player's base.
##
## Wraps a TCGCardInstance built from a shared CardDefinition, so all of the creep's
## durability and damage interactions reuse the Icons & Minions combat model:
##   * HP / shield / living-type come from the card (via create_from_definition)
##   * incoming tower hits run through TCGCardInstance.resolve_incoming_damage (RESIST,
##     undead physical resist, ANTIDOTE, immunities) then take_damage (shield → HP)
##   * element procs/stacks use EffectElements.apply_element_on_hit
##   * damage-over-time (burn/poison/sanguine), freeze, and shock reuse
##     EffectElements.resolve_element_ticks / resolve_poison_tick on a real-time tick
##
## STORM shock (stun) and FROST freeze are repurposed for TD: a stunned/frozen creep
## halts on the path until the status clears on the next element tick.
class_name TDEnemy
extends RefCounted

var inst: TCGCardInstance = null
## Movement speed along the path, in grid cells per second.
var speed_cells: float = 1.6
var world_pos: Vector2 = Vector2.ZERO

## Path traversal: world-space centre points of each path cell, and the next one to reach.
var _path_points: Array[Vector2] = []
var _target_index: int = 1

## Base HP this creep subtracts if it reaches the end (bosses leak more).
var leak_damage: int = 1

## True when this creep is an ICON (a boss creep) rather than a minion — it leaks more and pays the
## higher icon kill-essence bounty. Set by TDEngine at spawn from the wave group's `boss` flag.
var is_boss: bool = false

var _tick_accum: float = 0.0
var _reached_end: bool = false

## Shield capacity captured at spawn. Shields only deplete in TD (they never reset mid-match like
## the card game's per-turn reset), so the shield bar reads current_shield / this fixed maximum.
var _max_shield: int = 0

func _init(card_def: CardDefinition, path_points: Array[Vector2], move_speed_cells: float, hp_mult: float) -> void:
	inst = TCGCardInstance.create_from_definition(card_def, false)
	# Creeps are never "summoning sick" in TD — they march immediately.
	inst.creature_state = Constants.CreatureState.AWAKE
	inst.turns_until_active = 0
	# Creeps fight from DEFENSE stance — they lead with the card's ward, so their stats are the
	# DEFENSE-stance effective stats: the shield gains the defense_ability's shield_modifier, any
	# DEFENSE health_modifier raises max HP, and the defense-ability keyword is the active stance one.
	# create_from_definition already spawns in DEFENSE; we re-assert it so the TD layer never depends on
	# that shared default, then re-derive HP + shield from the DEFENSE-stance effective stats.
	inst.stance = Constants.Stance.DEFENSE
	inst.max_hp = inst.get_effective_max_hp()
	inst.current_hp = inst.max_hp
	inst.current_shield = inst.get_effective_shield()
	# Scale durability for wave difficulty — BOTH HP and the defense shield grow each block, so the
	# creeps get tankier and tougher as the waves climb (the wave's hp_mult carries that scalar).
	if hp_mult != 1.0:
		inst.max_hp = maxi(1, int(round(float(inst.max_hp) * hp_mult)))
		inst.current_hp = inst.max_hp
		inst.current_shield = int(round(float(inst.current_shield) * hp_mult))
	# Capture the (scaled) defense shield as the bar's maximum — shields only deplete from here in TD
	# (they never reset mid-match like the card game's per-turn reset).
	_max_shield = inst.current_shield
	_path_points = path_points
	speed_cells = move_speed_cells
	if not _path_points.is_empty():
		world_pos = _path_points[0]
	_target_index = 1

# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

func is_alive() -> bool:
	return inst != null and inst.is_alive()

func reached_end() -> bool:
	return _reached_end

## Monotonic progress along the path (higher = closer to the base). Used by towers to
## pick the "first" (most advanced) creep in range.
func get_path_progress() -> float:
	return float(_target_index)

func hp_fraction() -> float:
	if inst == null or inst.max_hp <= 0:
		return 0.0
	return clampf(float(inst.current_hp) / float(inst.max_hp), 0.0, 1.0)

## True when this creep spawned with any shield (so the field draws a shield bar above its HP bar).
func has_shield() -> bool:
	return _max_shield > 0

## Remaining shield as a fraction of spawn capacity (0..1). 0 when the creep never had shields.
func shield_fraction() -> float:
	if _max_shield <= 0 or inst == null:
		return 0.0
	return clampf(float(inst.current_shield) / float(_max_shield), 0.0, 1.0)

## The shield capacity captured at spawn (the DEFENSE-stance shield, scaled by the wave's durability
## mult). The info popup reads it for the creep's "current / max" shield line.
func shield_max() -> int:
	return _max_shield

func is_halted() -> bool:
	return inst != null and (inst.is_stunned or inst.is_frozen)

## The element this creep attacks WITH — the same get_active_element() the card game asks, resolved
## from the card's active (DEFENSE) stance so gear/ward overrides are honoured. Creeps never attack a
## tower, so this only surfaces when one reaches the base: TDEngine._leak carries it on base_leaked so
## the leak sounds like the creep that caused it. PHYSICAL for a creep with no instance.
func get_element() -> Constants.ElementType:
	return inst.get_active_element() if inst != null else Constants.ElementType.PHYSICAL

## True if the creep currently carries any element stacks (drives a small status tint).
func dominant_status_color(fallback: Color) -> Color:
	if inst == null or inst.element_stacks.is_empty():
		return fallback
	var best_el: int = -1
	var best_n: int = 0
	for el: int in inst.element_stacks:
		if int(inst.element_stacks[el]) > best_n:
			best_n = int(inst.element_stacks[el])
			best_el = el
	if best_el < 0:
		return fallback
	return Constants.ELEMENT_COLORS.get(best_el, fallback)

# ---------------------------------------------------------------------------
# Movement
# ---------------------------------------------------------------------------

## Advances the creep along the path. Returns true the frame it reaches the end.
## cell_size converts the cells/sec speed to pixels/sec.
func advance(delta: float, cell_size: float) -> bool:
	if _reached_end or not is_alive():
		return false
	# Stunned (STORM shock) or frozen (FROST) creeps hold position until the status clears.
	if is_halted():
		return false
	if _target_index >= _path_points.size():
		_reached_end = true
		return true
	var step: float = speed_cells * cell_size * delta
	var to_target: Vector2 = _path_points[_target_index] - world_pos
	while step > 0.0 and _target_index < _path_points.size():
		var dist: float = to_target.length()
		if dist <= step:
			world_pos = _path_points[_target_index]
			step -= dist
			_target_index += 1
			if _target_index >= _path_points.size():
				_reached_end = true
				return true
			to_target = _path_points[_target_index] - world_pos
		else:
			world_pos += to_target.normalized() * step
			step = 0.0
	return false

# ---------------------------------------------------------------------------
# Combat (reuses the shared damage + element pipeline)
# ---------------------------------------------------------------------------

## Applies one tower hit and reports exactly what happened so the field can surface it as floating
## combat text (the player asked to see why a tracer sometimes lands no damage). Mirrors the Icons &
## Minions damage pipeline: DODGE roll → resistance chain (resolve_incoming_damage) → shields-then-HP
## (take_damage) → element procs → damage-triangle stun roll. `stun_chance` is the tower's
## stance-dependent melee stun chance (0 for ranged/spell, which crit instead — the engine applies the
## crit multiplier to `damage` before calling this). Returns:
##   {dodged, immune, heal, damage, shield_absorbed, hp_lost, resisted, killed, stunned}
## where `damage` is the post-resistance amount the tracer thickness reflects, `resisted` is the
## amount the creep's defences prevented, `heal` is ROTBORN transmuting a poison hit, and `stunned`
## is whether this hit halted the creep.
func apply_hit(damage: int, element: Constants.ElementType, is_melee: bool, proc_chance: int, stacks: int, stun_chance: float) -> Dictionary:
	if not is_alive():
		return _hit_result()
	# DODGE — the creep is a real card instance, so it dodges exactly like a card-game creature
	# (parameterized DODGE ability + any dodge buff). A dodged shot still draws its tracer; the field
	# floats "DODGE" so the no-damage tracer reads clearly.
	var dodge_chance: float = inst.get_dodge_chance()
	if dodge_chance > 0.0 and randf() < dodge_chance:
		return _hit_result(false, true)
	var resolved: Dictionary = inst.resolve_incoming_damage(element, damage, is_melee)
	if resolved.get("immune", false):
		# Negated entirely (e.g. undead vs poison). ROTBORN transmutes it to healing.
		var heal_amt: int = 0
		if resolved.has("heal"):
			heal_amt = mini(int(resolved["heal"]), maxi(0, inst.max_hp - inst.current_hp))
			if heal_amt > 0:
				inst.current_hp += heal_amt
		# No heal → the hit was fully prevented; report it as resisted so the field can show it.
		return _hit_result(false, false, true, heal_amt, 0, 0, 0, (0 if heal_amt > 0 else maxi(damage, 0)))
	var dmg: int = int(resolved["damage"])
	var resisted: int = maxi(0, damage - dmg)
	var result: Dictionary = inst.take_damage(dmg)
	# Element stacks (burn/poison/frost/storm/hex/shred) apply on hit, independent of the
	# shield-absorbed amount, exactly like the card game.
	if proc_chance > 0:
		EffectElements.apply_element_on_hit(null, inst, element, proc_chance, stacks)
	# Damage-triangle stun (melee only): roll the tower's stance-dependent stun chance to halt the
	# creep on the path. Independent of element procs; rolled after damage so a killed creep can't stun.
	var stunned: bool = _roll_stun(stun_chance)
	return _hit_result(bool(result["killed"]), false, false, 0, dmg,
		int(result.get("shield_absorbed", 0)), int(result.get("hp_lost", 0)), resisted, stunned)

## Rolls a connecting hit's stun chance and applies it. The chance is the tower's stance-dependent
## melee stun (Constants.TD_MELEE_STUN_CHANCE_ATTACK / _DEFENSE; 0 for ranged/spell towers, which crit
## instead). Skipped for a dead or status-immune (Mech) creep. On success sets inst.is_stunned so the
## creep halts until the next element tick clears it (the same transient halt STORM shock uses).
func _roll_stun(chance: float) -> bool:
	if inst == null or not inst.is_alive():
		return false
	if inst.get_effective_living_type() == Constants.LivingType.MECH:
		return false  # Mech is immune to status effects.
	if chance > 0.0 and randf() < chance:
		inst.is_stunned = true
		return true
	return false

## Builds the apply_hit result dict (all fields defaulted) so every return path has the same shape.
func _hit_result(killed: bool = false, dodged: bool = false, immune: bool = false, heal: int = 0,
		damage: int = 0, shield_absorbed: int = 0, hp_lost: int = 0, resisted: int = 0,
		stunned: bool = false) -> Dictionary:
	return {
		"killed": killed,
		"dodged": dodged,
		"immune": immune,
		"heal": heal,
		"damage": damage,
		"shield_absorbed": shield_absorbed,
		"hp_lost": hp_lost,
		"resisted": resisted,
		"stunned": stunned,
	}

## Resolves damage-over-time, freeze, and shock on a real-time tick. Returns true if the
## creep died from a tick (so the engine can credit/clean it up).
func tick_elements(delta: float) -> bool:
	if not is_alive():
		return false
	_tick_accum += delta
	if _tick_accum < Constants.TD_TICK_INTERVAL:
		return false
	_tick_accum -= Constants.TD_TICK_INTERVAL
	var was_alive: bool = inst.is_alive()
	# Clear last tick's transient halt before re-rolling shock/freeze this tick.
	inst.is_stunned = false
	inst.is_frozen = false
	EffectElements.resolve_element_ticks(inst)   # fire/sanguine/frost/storm
	EffectElements.resolve_poison_tick(inst)     # true damage (bypasses shields)
	EffectElements.decay_all_stacks(inst)
	# Report a death caused by this tick so the engine credits the kill exactly once.
	return was_alive and not inst.is_alive()
