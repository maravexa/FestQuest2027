## TDEnemy — a creep walking the path toward the player's base.
##
## Wraps a TCGCardInstance built from a shared CardDefinition, so all of the creep's
## durability and damage interactions reuse the Icons & Minions combat model:
##   * HP / shield / living-type come from the card (via create_from_definition)
##   * incoming tower hits run through TCGCardInstance.resolve_incoming_damage (RESIST,
##     ANTIDOTE, immunities) then take_damage (shield → HP)
##   * element procs/stacks use EffectElements.apply_element_on_hit
##   * damage-over-time (burn/poison/sanguine), freeze, and shock reuse
##     EffectElements.resolve_element_ticks / resolve_poison_tick on a real-time tick
##
## FROST freeze halts movement; Storm uses the shared legacy damage tick.
## Melee interruption has its own duration/recovery, independent of element ticks.
class_name TDEnemy
extends RefCounted

## The visible creep body is also its targetable footprint, in grid cells.
const BODY_RADIUS_CELLS: float = 0.32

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
var stun_remaining: float = 0.0
var triangle_stun_remaining: float = 0.0
var triangle_recovery_remaining: float = 0.0
var positive_effects: Array[Dictionary] = []
var bounty_bonus_remaining: float = 0.0
var dot_cast_by_element: Dictionary = {}
var last_dot_cast_id: int = 0

## Shield capacity captured at spawn. Shields only deplete in TD (they never reset mid-match like
## the card game's per-turn reset), so the shield bar reads current_shield / this fixed maximum.
var _max_shield: int = 0

func _init(card_def: CardDefinition, path_points: Array[Vector2], move_speed_cells: float, hp_mult: float, rng: RandomNumberGenerator = null) -> void:
	inst = TCGCardInstance.create_from_definition(card_def, false)
	inst.match_rng = rng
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
	# The wave multiplier scales both HP and defense shield, preserving typed defenses.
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

static func body_radius_px(cell_size: float) -> float:
	return BODY_RADIUS_CELLS * cell_size

## A range circle reaches a creep when it touches the creep's body, not only its centre.
func overlaps_circle(center: Vector2, radius: float, cell_size: float) -> bool:
	var reach: float = radius + body_radius_px(cell_size)
	return world_pos.distance_squared_to(center) <= reach * reach

func is_alive() -> bool:
	return inst != null and inst.is_alive()

func reached_end() -> bool:
	return _reached_end

## Monotonic progress along the path (higher = closer to the base). Used by towers to
## pick the "first" (most advanced) creep in range.
func get_path_progress() -> float:
	if _path_points.size() < 2:
		return 0.0
	if _reached_end:
		return float(_path_points.size() - 1)
	var before: int = clampi(_target_index - 1, 0, _path_points.size() - 2)
	var length: float = _path_points[before].distance_to(_path_points[before + 1])
	var fraction: float = _path_points[before].distance_to(world_pos) / length if length > 0.0 else 0.0
	return float(before) + clampf(fraction, 0.0, 1.0)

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
	return inst != null and (stun_remaining > 0.000001 or triangle_stun_remaining > 0.000001 or inst.is_stunned or inst.is_frozen)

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
	# Timed interruptions and Frost hold position until their respective timers clear.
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
func apply_hit(damage: int, element: Constants.ElementType, is_melee: bool, proc_chance: int, stacks: int, stun_chance: float, attack_type: int = -1, true_damage: bool = false, cast_id: int = 0, stun_seconds: float = Constants.TD_MELEE_STUN_SECONDS_ATTACK) -> Dictionary:
	if not is_alive():
		return _hit_result()
	if element == Constants.ElementType.HEAL:
		return apply_heal(damage, true_damage, attack_type, is_melee)
	# DODGE — the creep is a real card instance, so it dodges exactly like a card-game creature
	# (parameterized DODGE ability + any dodge buff). A dodged shot still draws its tracer; the field
	# floats "DODGE" so the no-damage tracer reads clearly.
	var dodge_chance: float = inst.get_dodge_chance()
	if dodge_chance > 0.0 and inst.random_float() < dodge_chance:
		return _hit_result(false, true)
	var resolved: Dictionary = {"damage": damage, "immune": false} if true_damage else inst.resolve_incoming_damage(element, damage, is_melee, attack_type)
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
	var result: Dictionary = inst.take_true_damage(dmg) if true_damage else inst.take_damage(dmg)
	_consume_temporary_shield(int(result.get("shield_absorbed", 0)))
	# Element stacks (burn/poison/frost/storm/hex/shred) apply on hit, independent of the
	# shield-absorbed amount, exactly like the card game.
	if proc_chance > 0 and inst.is_alive():
		var before_stacks: int = int(inst.element_stacks.get(element, 0))
		EffectElements.apply_element_on_hit(null, inst, element, proc_chance, stacks)
		if int(inst.element_stacks.get(element, 0)) > before_stacks:
			dot_cast_by_element[element] = cast_id
	# Damage-triangle stun (melee only): roll the tower's stance-dependent stun chance to halt the
	# creep on the path. Independent of element procs; rolled after damage so a killed creep can't stun.
	var stunned: bool = _roll_stun(stun_chance, stun_seconds)
	return _hit_result(bool(result["killed"]), false, false, 0, dmg,
		int(result.get("shield_absorbed", 0)), int(result.get("hp_lost", 0)), resisted, stunned)

## Triangle interruption cannot refresh itself or bypass another tower's recovery window.
func _roll_stun(chance: float, seconds: float = Constants.TD_MELEE_STUN_SECONDS_ATTACK) -> bool:
	if inst == null or not inst.is_alive():
		return false
	if inst.get_effective_living_type() == Constants.LivingType.MECH:
		return false
	if triangle_stun_remaining > 0.000001 or triangle_recovery_remaining > 0.000001:
		return false
	if chance > 0.0 and seconds > 0.0 and inst.random_float() < chance:
		triangle_stun_remaining = seconds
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
	stun_remaining = maxf(0.0, stun_remaining - delta)
	# Apply any overshoot to recovery so a large update has the same elapsed-time result.
	var recovery_delta := delta
	if triangle_stun_remaining > 0.0:
		recovery_delta = maxf(0.0, delta - triangle_stun_remaining)
		triangle_stun_remaining = maxf(0.0, triangle_stun_remaining - delta)
		if triangle_stun_remaining <= 0.000001:
			triangle_stun_remaining = 0.0
			triangle_recovery_remaining = Constants.TD_MELEE_STUN_RECOVERY_SECONDS
	triangle_recovery_remaining = maxf(0.0, triangle_recovery_remaining - recovery_delta)
	bounty_bonus_remaining = maxf(0.0, bounty_bonus_remaining - delta)
	for index: int in range(positive_effects.size() - 1, -1, -1):
		positive_effects[index]["remaining"] -= delta
		if float(positive_effects[index]["remaining"]) <= 0.000001:
			_remove_positive_effect(index)
	_tick_accum += delta
	while _tick_accum + 0.000001 >= Constants.TD_TICK_INTERVAL and is_alive():
		_tick_accum -= Constants.TD_TICK_INTERVAL
		inst.is_stunned = false
		inst.is_frozen = false
		inst.reset_heal_suppression()
		var shield_before: int = inst.current_shield
		var ticks: Dictionary = EffectElements.resolve_element_ticks(inst)
		for element_name: String in ["fire", "storm"]:
			if ticks.get(element_name, {}).get("killed", false):
				last_dot_cast_id = int(dot_cast_by_element.get(Constants.ElementType.FIRE if element_name == "fire" else Constants.ElementType.STORM, 0))
				break
		if inst.is_alive():
			var poison: Dictionary = EffectElements.resolve_poison_tick(inst)
			if poison.get("killed", false): last_dot_cast_id = int(dot_cast_by_element.get(Constants.ElementType.POISON, 0))
		_consume_temporary_shield(maxi(0, shield_before - inst.current_shield))
		EffectElements.decay_all_stacks(inst)
	return not is_alive()

## Preserve segment and fractional progress when the viewport changes size.
func reproject_path(points: Array[Vector2]) -> void:
	var progress: float = get_path_progress()
	_path_points = points.duplicate()
	if points.is_empty():
		return
	var segment: int = clampi(int(floorf(progress)), 0, points.size() - 1)
	if segment >= points.size() - 1:
		world_pos = points[-1]
	else:
		world_pos = points[segment].lerp(points[segment + 1], progress - float(segment))

func apply_timed_stun(seconds: float) -> bool:
	if not is_alive() or inst.get_effective_living_type() == Constants.LivingType.MECH:
		return false
	stun_remaining = maxf(stun_remaining, seconds)
	return true

## HEAL retains the shared Living/Undead/Mech matrix. Tower attacks use shielded
## Undead damage; Feast explicitly uses true damage, matching its authored contract.
func apply_heal(amount: int, undead_true_damage: bool = false, attack_type: int = Constants.AttackType.SPELL, is_melee: bool = false) -> Dictionary:
	if not is_alive():
		return _hit_result()
	var effective: int = HealResolver.resolve_heal(amount, inst.get_effective_living_type())
	if effective > 0:
		return _hit_result(false, false, false, inst.heal_up_to_max(effective))
	if effective == 0:
		return _hit_result(false, false, true)
	var raw_damage: int = -effective
	var damage: int = raw_damage
	if not undead_true_damage:
		damage = int(inst.resolve_incoming_damage(Constants.ElementType.HEAL, damage, is_melee, attack_type).damage)
	var result: Dictionary = inst.take_true_damage(damage) if undead_true_damage else inst.take_damage(damage)
	_consume_temporary_shield(int(result.get("shield_absorbed", 0)))
	return _hit_result(bool(result.killed), false, false, 0, damage, int(result.get("shield_absorbed", 0)), int(result.get("hp_lost", 0)), maxi(0, raw_damage - damage))

func add_positive_effect(shield: int, leak_bonus: int, seconds: float) -> void:
	positive_effects.append({"shield": shield, "capacity": shield, "leak": leak_bonus, "remaining": seconds})
	inst.current_shield += shield
	_max_shield += shield

func dispel_positive_effects() -> void:
	for index: int in range(positive_effects.size() - 1, -1, -1):
		_remove_positive_effect(index)

func _remove_positive_effect(index: int) -> void:
	var shield: int = int(positive_effects[index].shield)
	inst.current_shield = maxi(0, inst.current_shield - shield)
	_max_shield = maxi(inst.current_shield, _max_shield - int(positive_effects[index].capacity))
	positive_effects.remove_at(index)

func _consume_temporary_shield(amount: int) -> void:
	for effect: Dictionary in positive_effects:
		var spent: int = mini(amount, int(effect.shield))
		effect.shield -= spent
		amount -= spent

func effective_leak_damage() -> int:
	var damage: int = leak_damage
	for effect: Dictionary in positive_effects:
		damage += int(effect.leak)
	return damage

func force_attack_stance() -> void:
	inst.switch_stance(Constants.Stance.ATTACK)
	_max_shield = maxi(_max_shield, inst.current_shield)
