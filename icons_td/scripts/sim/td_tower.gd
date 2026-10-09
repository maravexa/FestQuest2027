## TD tower stats derive from shared card definitions, with TD range, cadence,
## leveling and temporary buffs. Both stances fire; a non-Physical defense ability
## replaces the attack element while defending. Towers are not attacked.
class_name TDTower
extends RefCounted

const TDPresentation = preload("res://icons_td/scripts/render/td_authored_presentation.gd")

## All tuning (range tiers, fire cadence, splash, stun/crit, and placement cost) lives in the
## Constants facade as Constants.TD_* (autoloads/constants/tower_defense_constants.gd) so a
## balance pass / mod can find every IconsTD number in one place.

var definition: CardDefinition = null
var cell: Vector2i = Vector2i.ZERO
var world_pos: Vector2 = Vector2.ZERO
var cooldown_remaining: float = 0.0
## Lifetime kills, for a little post-match flavour / scoring.
var kills: int = 0
## Essence actually paid to place this tower, banked at placement (the price escalates with how many
## towers are already on the field — see TDEngine.next_tower_cost), so the sell refund + the info
## popup's Cost row reflect what THIS tower cost rather than a flat number. 0 until placed.
var paid_cost: int = 0
## Temporary support is separate from the permanent Icon roster.
var is_support: bool = false
var remaining_lifetime: float = -1.0
var timed_buffs: Array[Dictionary] = []

## Per-tower progression (1→4 on the rarity ladder), mirroring Empire Icon's unit levels. A tower
## EARNS XP in the field — dealing damage + landing killing blows — and each level above 1 multiplies
## its per-hit damage by Constants.TD_TOWER_LEVEL_DAMAGE_BONUS. Surfaced via the shared RarityXPBar in
## the tower's info popup. `_xp_accum` banks fractional damage XP so sub-whole awards aren't lost.
var level: int = 1
var xp: int = 0
var _xp_accum: float = 0.0

## Current stance, mirroring the card game's ATTACK/DEFENSE split. The tower FIRES in both stances;
## the stance only reshapes its profile (ATTACK = more damage / weaker control; DEFENSE = base damage
## / doubled control). Towers spawn in ATTACK (a tower should shoot the moment it's placed);
## right-clicking the tower toggles it.
var stance: Constants.Stance = Constants.Stance.ATTACK

func _init(card_def: CardDefinition) -> void:
	definition = card_def

# ---------------------------------------------------------------------------
# Stance
# ---------------------------------------------------------------------------

## Flips ATTACK ⇄ DEFENSE. Both stances fire; the stance reshapes damage/shield/speed and the
## damage-triangle special (see the per-stance helpers below).
func toggle_stance() -> void:
	stance = Constants.Stance.DEFENSE if stance == Constants.Stance.ATTACK else Constants.Stance.ATTACK

## True when the tower is in ATTACK stance. (Both stances fire — this is just the stance query.)
func is_attacking() -> bool:
	return stance == Constants.Stance.ATTACK

func get_living_type() -> Constants.LivingType:
	return Constants.LivingType.UNDEAD if is_support else definition.living_type

# ---------------------------------------------------------------------------
# Abilities
# ---------------------------------------------------------------------------

## The card's attack ability, or null for the rare card with none.
func _attack_ability() -> CardAbility:
	if definition != null:
		return definition.attack_ability
	return null

## The card's defense ability ("ward"), or null when the card defines none.
func _defense_ability() -> CardAbility:
	if definition != null:
		return definition.defense_ability
	return null

## The attack ability's authored name (e.g. "Stormbolt"), or "" when the card defines no attack.
func get_attack_name() -> String:
	var ab: CardAbility = _attack_ability()
	return ab.ability_name if ab != null else ""

## The defense ability's authored name (e.g. "Greater Ward"), or "" when the card defines none.
func get_defense_name() -> String:
	var ab: CardAbility = _defense_ability()
	return ab.ability_name if ab != null else ""

# ---------------------------------------------------------------------------
# Attack type / range / element (fixed from the ATTACK ability — the tower's weapon)
# ---------------------------------------------------------------------------

func get_attack_type() -> Constants.AttackType:
	return CardStatProfile.attack_type(definition)

## Range in grid cells in the tower's current stance (DEFENSE covers only half — see range_mult).
func get_range_cells() -> float:
	return range_cells_for_stance(stance)

## Range multiplier for a stance: full in ATTACK, halved in DEFENSE (trades reach for control).
func range_mult_for_stance(s: Constants.Stance) -> float:
	return Constants.TD_DEFENSE_RANGE_MULT if s == Constants.Stance.DEFENSE else 1.0

## Range in grid cells for a given stance: the attack-type tier scaled by the stance's range multiplier.
func range_cells_for_stance(s: Constants.Stance) -> float:
	return range_cells_for(definition) * range_mult_for_stance(s)


## Range tier for a card without building a tower — used by the placement-preview range ring, which
## ran every frame while a card is armed and previously allocated a throwaway TDTower just to read this.
static func range_cells_for(card_def: CardDefinition) -> float:
	match CardStatProfile.attack_type(card_def):
		Constants.AttackType.MELEE:
			return Constants.TD_RANGE_MELEE_CELLS
		Constants.AttackType.SPELL:
			return Constants.TD_RANGE_SPELL_CELLS
		_:
			return Constants.TD_RANGE_RANGED_CELLS


static func range_px_for(card_def: CardDefinition, cell_size: float) -> float:
	return range_cells_for(card_def) * cell_size

## Range in pixels in the tower's current stance (DEFENSE halves it), from the field's cell size.
func get_range_px(cell_size: float) -> float:
	return get_range_cells() * cell_size

## The ability the tower FIRES WITH in a given stance — its element + proc drive the on-hit effects.
## ATTACK uses the attack ability (the weapon). DEFENSE uses the defense ability's element ONLY when
## the ward declares a real (non-PHYSICAL) element — e.g. a frost/fire ward fires that element while
## defending; a plain ward keeps the attack ability's element, so a defending tower never silently
## loses its weapon's element. Mirrors TCGCardInstance.get_active_element's non-PHYSICAL override,
## completing the per-stance model for the element the same way damage/shield/speed already vary.
func _firing_ability_for_stance(s: Constants.Stance) -> CardAbility:
	if s == Constants.Stance.DEFENSE:
		var dfn: CardAbility = _defense_ability()
		if dfn != null and dfn.element != Constants.ElementType.PHYSICAL:
			return dfn
	return _attack_ability()

## On-hit element for a stance (see _firing_ability_for_stance). PHYSICAL when the tower has no attack.
func element_for_stance(s: Constants.Stance) -> Constants.ElementType:
	var ab: CardAbility = _firing_ability_for_stance(s)
	return ab.element if ab != null else Constants.ElementType.PHYSICAL

## Element proc percentage for a stance; values above 100% can apply multiple stacks.
func proc_chance_for_stance(s: Constants.Stance) -> int:
	var ab: CardAbility = _firing_ability_for_stance(s)
	return (definition.proc_chance_for(ab) if ab != null else 0) + _buff_total("proc", element_for_stance(s))

## Element stacks applied per proc (≥1) for a stance.
func stack_count_for_stance(s: Constants.Stance) -> int:
	var ab: CardAbility = _firing_ability_for_stance(s)
	return maxi(ab.stack_count, 1) if ab != null else 1

## Element / proc / stacks in the tower's CURRENT stance (what the engine fires with).
func get_element() -> Constants.ElementType:
	return element_for_stance(stance)

func get_proc_chance() -> int:
	return proc_chance_for_stance(stance)

func get_stack_count() -> int:
	return stack_count_for_stance(stance)

func is_melee() -> bool:
	return get_attack_type() == Constants.AttackType.MELEE

## The authored unified projectile SHAPE (ProjectileShape.Kind) for the current stance's firing
## ability, driving the 2D tracer look on the field overlay. Returns the RAW authored value: AUTO
## (0) renders as the classic arrow (BOLT) in the overlay, so existing towers are unchanged; only a
## card that explicitly picked BALL/CONE/etc. reads differently.
func get_projectile_shape() -> int:
	return AbilityFx.shape_2d_for_ability(_firing_ability_for_stance(stance))

## The authored VFX size multiplier for the current stance's firing ability, sizing the tracer's 2D
## palette particles. Defaults to 1.0 when the stance has no ability. Cosmetic only.
func get_vfx_scale() -> float:
	var ability: CardAbility = _firing_ability_for_stance(stance)
	return ability.vfx_scale if ability != null else 1.0

## Presentation metadata travels with the resolved hit, but never participates in its rules.
func get_authored_presentation() -> Dictionary:
	return TDPresentation.from_ability(_firing_ability_for_stance(stance))

## Splash radius in cells. SPELL has a TD minimum; larger authored splash is preserved.
func get_splash_radius_cells() -> int:
	var authored: int = definition.splash_radius if definition != null else 0
	if get_attack_type() == Constants.AttackType.SPELL:
		return maxi(authored, Constants.TD_SPELL_INHERENT_SPLASH_CELLS)
	return authored

func has_splash() -> bool:
	return get_splash_radius_cells() > 0

func get_splash_radius_px(cell_size: float) -> float:
	return float(get_splash_radius_cells()) * cell_size

# ---------------------------------------------------------------------------
# Per-stance stats (mirror TCGCardInstance's effective-stat model)
# ---------------------------------------------------------------------------

## Per-hit damage for a given stance. ATTACK adds the attack ability's damage_modifier (the offensive
## bonus is attack-stance-only, like the card game); DEFENSE fires for base attack only. The tower's
## level multiplier is folded in last (so leveling scales whichever stance is active), floored at 1.
func damage_for_stance(s: Constants.Stance) -> int:
	var base: int = CardStatProfile.attack_for_stance(definition, s) + _buff_total("attack", element_for_stance(s))
	return maxi(1, int(round(float(base) * level_damage_mult())))

## Per-hit damage in the tower's current stance.
func get_damage() -> int:
	return damage_for_stance(stance)

## Shield for a given stance. DEFENSE adds the defense ability's shield_modifier (the ward), like the
## card game. Towers are never attacked, so shield is informational (surfaced in the hover popup).
func shield_for_stance(s: Constants.Stance) -> int:
	return CardStatProfile.shield_for_stance(definition, s)

## Shield in the tower's current stance.
func get_shield() -> int:
	return shield_for_stance(stance)

## Effective speed for a given stance = base speed + the active stance ability's speed_modifier
## (floored at 1). Drives the fire cadence and the popup's per-stance fire-rate readout.
func speed_for_stance(s: Constants.Stance) -> int:
	return maxi(1, CardStatProfile.speed_for_stance(definition, s) + _buff_total("speed"))

## Effective speed in the tower's current stance.
func get_effective_speed() -> int:
	return speed_for_stance(stance)

# ---------------------------------------------------------------------------
# Damage triangle: per-stance stun (melee) / crit (ranged)
# ---------------------------------------------------------------------------

## Chance (0..1) a connecting hit STUNS the creep, for a given stance. Melee only; 0 otherwise.
func stun_chance_for_stance(s: Constants.Stance) -> float:
	if get_attack_type() != Constants.AttackType.MELEE:
		return 0.0
	return Constants.TD_MELEE_STUN_CHANCE_DEFENSE if s == Constants.Stance.DEFENSE \
		else Constants.TD_MELEE_STUN_CHANCE_ATTACK

## Stun chance in the tower's current stance.
func get_stun_chance() -> float:
	return stun_chance_for_stance(stance)

## Chance (0..1) a shot CRITS (+CRIT_DAMAGE_MULT damage), for a given stance. Ranged only; 0 otherwise.
func crit_chance_for_stance(s: Constants.Stance) -> float:
	if get_attack_type() != Constants.AttackType.RANGED:
		return 0.0
	return Constants.TD_RANGED_CRIT_CHANCE_DEFENSE if s == Constants.Stance.DEFENSE \
		else Constants.TD_RANGED_CRIT_CHANCE_ATTACK

## Crit chance in the tower's current stance.
func get_crit_chance() -> float:
	return crit_chance_for_stance(stance)

# ---------------------------------------------------------------------------
# Fire cadence
# ---------------------------------------------------------------------------

## Fire cooldown (seconds) for a given stance: base cadence × attack-type multiplier ÷ effective speed.
func cooldown_for_stance(s: Constants.Stance) -> float:
	var mult: float = Constants.TD_COOLDOWN_MULT.get(get_attack_type(), 1.0)
	var spd: int = maxi(speed_for_stance(s), 1)
	return Constants.TD_BASE_COOLDOWN * mult / float(spd)

## Fire cooldown in the tower's current stance.
func get_cooldown() -> float:
	return cooldown_for_stance(stance)

# ---------------------------------------------------------------------------
# Economy / cooldown
# ---------------------------------------------------------------------------

## Essence paid to place this Icon (banked at placement; 0 until placed). The cost escalates with the
## board, so it lives on the engine (TDEngine.next_tower_cost) — this just reports what THIS tower cost.
func get_cost() -> int:
	return paid_cost

func can_fire() -> bool:
	return cooldown_remaining <= 0.0

func tick_cooldown(delta: float) -> void:
	if cooldown_remaining > 0.0:
		cooldown_remaining -= delta

func reset_cooldown() -> void:
	cooldown_remaining += get_cooldown()

# ---------------------------------------------------------------------------
# Leveling (per-tower XP progression; the engine credits XP, the popup reads it)
# ---------------------------------------------------------------------------

## Damage multiplier from the tower's level: +Constants.TD_TOWER_LEVEL_DAMAGE_BONUS per level above 1.
func level_damage_mult() -> float:
	return 1.0 + float(level - 1) * Constants.TD_TOWER_LEVEL_DAMAGE_BONUS

## True once the tower has reached the max level (no further XP is banked).
func is_max_level() -> bool:
	return level >= Constants.TD_TOWER_MAX_LEVEL

## XP needed to advance from the current level (0 at the cap, so callers treat 0 as "maxed").
func xp_to_next() -> int:
	if is_max_level():
		return 0
	return int(Constants.TD_TOWER_XP_TO_NEXT.get(level, 0))

## Banks XP for damage inflicted (1 per Constants.TD_TOWER_XP_PER_DAMAGE⁻¹ via a fractional
## accumulator so sub-whole awards aren't lost). Returns the number of levels gained this call.
func add_damage_xp(damage_dealt: int) -> int:
	if damage_dealt <= 0 or is_max_level():
		return 0
	_xp_accum += float(damage_dealt) * Constants.TD_TOWER_XP_PER_DAMAGE
	var whole: int = int(_xp_accum)
	if whole <= 0:
		return 0
	_xp_accum -= float(whole)
	return _gain_xp(whole)

## Banks the XP for landing a killing blow (a "last hit"). Returns the number of levels gained.
func add_kill_xp() -> int:
	if is_max_level():
		return 0
	return _gain_xp(Constants.TD_TOWER_XP_PER_KILL)

## Adds `amount` XP, advancing through as many levels as it covers (the remainder carries). Returns
## how many levels were gained (0 if none / already maxed).
func _gain_xp(amount: int) -> int:
	var gained: int = 0
	xp += amount
	while not is_max_level() and xp >= xp_to_next():
		xp -= xp_to_next()
		level += 1
		gained += 1
	if is_max_level():
		xp = 0
		_xp_accum = 0.0
	return gained


func add_timed_buff(values: Dictionary, duration: float) -> void:
	var entry: Dictionary = values.duplicate(true)
	entry["remaining"] = duration
	timed_buffs.append(entry)

func tick_effects(delta: float) -> void:
	for index: int in range(timed_buffs.size() - 1, -1, -1):
		timed_buffs[index]["remaining"] -= delta
		if float(timed_buffs[index]["remaining"]) <= 0.000001:
			timed_buffs.remove_at(index)
	if is_support:
		remaining_lifetime -= delta

func _buff_total(stat: String, element: int = -1) -> int:
	var total: int = 0
	for entry: Dictionary in timed_buffs:
		if entry.has("element") and int(entry.element) != element:
			continue
		total += int(entry.get(stat, 0))
	return total

func heal_power() -> int:
	var power: int = get_damage()
	if definition.passive_ability != null and definition.passive_ability.keyword == &"DOUBLE_HEALING":
		power *= Constants.CHEF_MASTERY_HEAL_MULT
	return power

## Towers have no personal HP; active Lifesteal restores the base's normal HP.
func lifesteal_amount() -> int:
	var amount: int = 0
	var active: CardAbility = _attack_ability() if is_attacking() else _defense_ability()
	for ability: CardAbility in [active, definition.passive_ability]:
		if ability != null and ability.keyword == &"LIFESTEAL":
			amount = maxi(amount, ability.get_keyword_count(Constants.keyword_default(&"LIFESTEAL")))
	var multiplier: int = 1
	for buff: Dictionary in timed_buffs:
		multiplier = maxi(multiplier, int(buff.get("lifesteal_multiplier", 1)))
	return amount * multiplier
