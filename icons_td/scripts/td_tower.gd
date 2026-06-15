## TDTower — a placed Icon acting as a tower.
##
## This is the translation layer between the shared Icons & Minions card model and
## tower-defense mechanics. It derives ALL of its behaviour from the card's existing
## CardDefinition / CardAbility data so IconsTD reuses the card design wholesale:
##
##   * Attack stats come from the card's ATTACK ability (attack_ability):
##       - range tier  ← attack_type   (MELEE = short, RANGED = long, SPELL = longest)
##       - damage      ← card.attack + attack_ability.damage_modifier
##       - element     ← attack_ability.element        (drives DoT / procs in the engine)
##       - proc/stacks ← elemental_chance / stack_count (reused by EffectElements)
##       - splash      ← card.splash_radius / SPELL attacks gain inherent AoE
##     e.g. Arch Mage Mara → Stormbolt is a SPELL ability with STORM element and
##     stacks, so she becomes a long-range storm tower with splash, exactly as designed.
##
##   * The DEFENSE ability ("ward") is repurposed: towers are never attacked in a tower
##     defense, so ward becomes a SLOW BUBBLE — an aura that slows creeps passing nearby.
##       - slow strength ← resist_percent (fallback: scaled shield_modifier)
##       - bubble radius ← scaled shield_modifier
##
## Pure data + helpers (no scene-tree dependency); the engine owns targeting and firing.
class_name TDTower
extends RefCounted

## Range tiers in grid cells, keyed off the attack ability's AttackType. Melee towers
## reach short, ranged towers reach far, spell towers reach the farthest.
const RANGE_MELEE_CELLS: float = 2.0
const RANGE_RANGED_CELLS: float = 3.5
const RANGE_SPELL_CELLS: float = 5.0

## Base fire cooldown (seconds) at speed 1, before the per-type and speed adjustments.
const BASE_COOLDOWN: float = 1.3
## Per-type cadence multipliers: short-range melee swings fastest, spells slowest.
const COOLDOWN_MULT: Dictionary = {
	Constants.AttackType.MELEE: 0.8,
	Constants.AttackType.RANGED: 1.0,
	Constants.AttackType.SPELL: 1.3,
}

## Secondary splash targets take this fraction of the primary hit's damage.
const SPLASH_FRACTION: float = 0.5
## SPELL-type attacks gain this inherent AoE radius (cells) when the card itself defines
## no splash_radius — matching the design intent that spell Icons hit an area.
const SPELL_INHERENT_SPLASH_CELLS: int = 1

## Slow-bubble tuning: bubble radius in cells = SLOW_RADIUS_BASE + scaled shield_modifier.
const SLOW_RADIUS_BASE_CELLS: float = 1.5
const SLOW_RADIUS_PER_SHIELD: float = 0.15
const SLOW_RADIUS_MAX_CELLS: float = 4.0
## Fallback slow strength derived from shield_modifier when resist_percent is unset.
const SLOW_PCT_PER_SHIELD: float = 0.05
const SLOW_PCT_MAX: float = 0.6

## Placement cost in Essence (the in-match currency), by card rarity.
const COST_BY_RARITY: Dictionary = {
	Constants.Rarity.COMMON: 2,
	Constants.Rarity.ODD: 3,
	Constants.Rarity.RARE: 4,
	Constants.Rarity.EXOTIC: 5,
}

var definition: CardDefinition = null
var cell: Vector2i = Vector2i.ZERO
var world_pos: Vector2 = Vector2.ZERO
var cooldown_remaining: float = 0.0
## Lifetime kills, for a little post-match flavour / scoring.
var kills: int = 0

## Current stance, mirroring the card game's ATTACK/DEFENSE split: only the active stance's
## ability is live. ATTACK = the tower fires at creeps using its attack ability; DEFENSE = the
## tower holds and projects its ward as a slowing bubble instead of firing. Towers spawn in
## ATTACK (a tower should shoot the moment it's placed); right-clicking the tower toggles it.
var stance: Constants.Stance = Constants.Stance.ATTACK

func _init(card_def: CardDefinition) -> void:
	definition = card_def

# ---------------------------------------------------------------------------
# Stance
# ---------------------------------------------------------------------------

## Flips ATTACK ⇄ DEFENSE. In ATTACK the tower fires; in DEFENSE it projects its slow bubble.
func toggle_stance() -> void:
	stance = Constants.Stance.DEFENSE if stance == Constants.Stance.ATTACK else Constants.Stance.ATTACK

## True when the tower is in ATTACK stance and should fire on creeps in range.
func is_attacking() -> bool:
	return stance == Constants.Stance.ATTACK

# ---------------------------------------------------------------------------
# Attack derivation (from the card's ATTACK ability)
# ---------------------------------------------------------------------------

## The card's attack ability, or null for the rare card with none.
func _attack_ability() -> CardAbility:
	if definition != null:
		return definition.attack_ability
	return null

func get_attack_type() -> Constants.AttackType:
	var ab: CardAbility = _attack_ability()
	if ab != null:
		return ab.attack_type
	return Constants.AttackType.MELEE

## Range in grid cells, by the attack type tier (melee short, ranged far, spell farthest).
func get_range_cells() -> float:
	match get_attack_type():
		Constants.AttackType.MELEE:
			return RANGE_MELEE_CELLS
		Constants.AttackType.SPELL:
			return RANGE_SPELL_CELLS
		_:
			return RANGE_RANGED_CELLS

## Range in pixels, derived from the attack type tier and the field's cell size.
func get_range_px(cell_size: float) -> float:
	return get_range_cells() * cell_size

## Per-hit damage = base card attack + the attack ability's damage modifier. Floored at 1.
func get_damage() -> int:
	var dmg: int = 0
	if definition != null:
		dmg += definition.attack
	var ab: CardAbility = _attack_ability()
	if ab != null:
		dmg += ab.damage_modifier
	return maxi(dmg, 1)

func get_element() -> Constants.ElementType:
	var ab: CardAbility = _attack_ability()
	if ab != null:
		return ab.element
	return Constants.ElementType.PHYSICAL

func get_proc_chance() -> int:
	var ab: CardAbility = _attack_ability()
	if ab != null:
		return ab.elemental_chance
	return 0

func get_stack_count() -> int:
	var ab: CardAbility = _attack_ability()
	if ab != null:
		return maxi(ab.stack_count, 1)
	return 1

func is_melee() -> bool:
	return get_attack_type() == Constants.AttackType.MELEE

## Splash radius in cells. Uses the card's authored splash_radius; spell attacks that
## define none still gain an inherent small AoE (design: spell Icons hit an area).
func get_splash_radius_cells() -> int:
	if definition != null and definition.splash_radius > 0:
		return definition.splash_radius
	if get_attack_type() == Constants.AttackType.SPELL:
		return SPELL_INHERENT_SPLASH_CELLS
	return 0

func has_splash() -> bool:
	return get_splash_radius_cells() > 0

func get_splash_radius_px(cell_size: float) -> float:
	return float(get_splash_radius_cells()) * cell_size

## Fire cooldown in seconds, from the base cadence scaled by attack type and card speed.
func get_cooldown() -> float:
	var mult: float = COOLDOWN_MULT.get(get_attack_type(), 1.0)
	var spd: int = maxi(definition.speed if definition != null else 1, 1)
	return BASE_COOLDOWN * mult / float(spd)

# ---------------------------------------------------------------------------
# Ward → slow bubble (from the card's DEFENSE ability)
# ---------------------------------------------------------------------------

func _defense_ability() -> CardAbility:
	if definition != null:
		return definition.defense_ability
	return null

## True when this tower projects a slowing ward bubble. The slow bubble is the DEFENSE-stance
## ability (the ward), so it is only live while the tower holds in DEFENSE stance — exactly
## like the card game, where only the active stance's ability applies.
func has_slow() -> bool:
	return stance == Constants.Stance.DEFENSE and get_slow_pct() > 0.0

## Slow strength (0..1) applied to creeps inside the bubble. Prefers the ward's
## resist_percent; otherwise scales off its shield_modifier.
func get_slow_pct() -> float:
	var ab: CardAbility = _defense_ability()
	if ab == null:
		return 0.0
	if ab.resist_percent > 0.0:
		return minf(ab.resist_percent, SLOW_PCT_MAX)
	if ab.shield_modifier > 0:
		return minf(float(ab.shield_modifier) * SLOW_PCT_PER_SHIELD, SLOW_PCT_MAX)
	return 0.0

func get_slow_radius_px(cell_size: float) -> float:
	var ab: CardAbility = _defense_ability()
	var shield: int = ab.shield_modifier if ab != null else 0
	var cells: float = minf(
		SLOW_RADIUS_BASE_CELLS + float(maxi(shield, 0)) * SLOW_RADIUS_PER_SHIELD,
		SLOW_RADIUS_MAX_CELLS)
	return cells * cell_size

# ---------------------------------------------------------------------------
# Economy / cooldown
# ---------------------------------------------------------------------------

## Essence cost to place this Icon, by rarity.
func get_cost() -> int:
	if definition == null:
		return 3
	return int(COST_BY_RARITY.get(definition.rarity, 3))

## Static cost lookup so menus can price an Icon without instancing a tower.
static func cost_for(card_def: CardDefinition) -> int:
	if card_def == null:
		return 3
	return int(COST_BY_RARITY.get(card_def.rarity, 3))

func can_fire() -> bool:
	return cooldown_remaining <= 0.0

func tick_cooldown(delta: float) -> void:
	if cooldown_remaining > 0.0:
		cooldown_remaining -= delta

func reset_cooldown() -> void:
	cooldown_remaining = get_cooldown()
