## TDTower — a placed Icon acting as a tower.
##
## This is the translation layer between the shared Icons & Minions card model and
## tower-defense mechanics. It derives ALL of its behaviour from the card's existing
## CardDefinition / CardAbility data so IconsTD reuses the card design wholesale.
##
## A tower FIRES in BOTH stances (the card game's ATTACK ⇄ DEFENSE split); the active stance
## reshapes its combat profile exactly like a card-game creature's effective stats:
##
##   * Attack TYPE is fixed from the ATTACK ability (the tower's "weapon") and never changes with
##     stance — it sets the range tier (MELEE short, RANGED long, SPELL longest), the fire cadence,
##     and which damage-triangle special the tower rolls on each connecting hit:
##       - MELEE  → STUN chance   (50% ATTACK, 100% DEFENSE) — halts the creep
##       - RANGED → CRIT chance   (25% ATTACK,  50% DEFENSE) — a crit deals +50% damage
##       - SPELL  → no special    (trades the control for the longest range + inherent splash)
##   * Per-stance stats mirror TCGCardInstance's effective-stat model:
##       - damage ← base attack (+ attack_ability.damage_modifier in ATTACK stance only)
##       - shield ← base defense (+ defense_ability.shield_modifier in DEFENSE stance only)
##       - speed  ← base speed (+ the active stance ability's speed_modifier) → fire rate
##     so ATTACK trades control for raw damage, DEFENSE trades damage for control.
##   * Element / proc / stacks come from the ATTACK ability (the weapon), in both stances.
##
## Pure data + helpers (no scene-tree dependency); the engine owns targeting and firing.
class_name TDTower
extends RefCounted

## All tuning (range tiers, fire cadence, splash, stun/crit, and placement cost) lives in the
## Constants facade as Constants.TD_* (autoloads/constants/tower_defense_constants.gd) so a
## balance pass / mod can find every IconsTD number in one place.

var definition: CardDefinition = null
var cell: Vector2i = Vector2i.ZERO
var world_pos: Vector2 = Vector2.ZERO
var cooldown_remaining: float = 0.0
## Lifetime kills, for a little post-match flavour / scoring.
var kills: int = 0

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
	var ab: CardAbility = _attack_ability()
	if ab != null:
		return ab.attack_type
	return Constants.AttackType.MELEE

## Range in grid cells, by the attack type tier (melee short, ranged far, spell farthest).
func get_range_cells() -> float:
	match get_attack_type():
		Constants.AttackType.MELEE:
			return Constants.TD_RANGE_MELEE_CELLS
		Constants.AttackType.SPELL:
			return Constants.TD_RANGE_SPELL_CELLS
		_:
			return Constants.TD_RANGE_RANGED_CELLS

## Range in pixels, derived from the attack type tier and the field's cell size.
func get_range_px(cell_size: float) -> float:
	return get_range_cells() * cell_size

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
		return Constants.TD_SPELL_INHERENT_SPLASH_CELLS
	return 0

func has_splash() -> bool:
	return get_splash_radius_cells() > 0

func get_splash_radius_px(cell_size: float) -> float:
	return float(get_splash_radius_cells()) * cell_size

# ---------------------------------------------------------------------------
# Per-stance stats (mirror TCGCardInstance's effective-stat model)
# ---------------------------------------------------------------------------

## Per-hit damage for a given stance. ATTACK adds the attack ability's damage_modifier (the offensive
## bonus is attack-stance-only, like the card game); DEFENSE fires for base attack only. Floored at 1.
func damage_for_stance(s: Constants.Stance) -> int:
	var dmg: int = definition.attack if definition != null else 0
	if s == Constants.Stance.ATTACK:
		var ab: CardAbility = _attack_ability()
		if ab != null:
			dmg += ab.damage_modifier
	return maxi(dmg, 1)

## Per-hit damage in the tower's current stance.
func get_damage() -> int:
	return damage_for_stance(stance)

## Shield for a given stance. DEFENSE adds the defense ability's shield_modifier (the ward), like the
## card game. Towers are never attacked, so shield is informational (surfaced in the hover popup).
func shield_for_stance(s: Constants.Stance) -> int:
	var shield: int = definition.defense if definition != null else 0
	if s == Constants.Stance.DEFENSE:
		var ab: CardAbility = _defense_ability()
		if ab != null:
			shield += ab.shield_modifier
	return maxi(shield, 0)

## Shield in the tower's current stance.
func get_shield() -> int:
	return shield_for_stance(stance)

## Effective speed for a given stance = base speed + the active stance ability's speed_modifier
## (floored at 1). Drives the fire cadence and the popup's per-stance fire-rate readout.
func speed_for_stance(s: Constants.Stance) -> int:
	var spd: int = definition.speed if definition != null else 1
	var ab: CardAbility = _attack_ability() if s == Constants.Stance.ATTACK else _defense_ability()
	if ab != null:
		spd += ab.speed_modifier
	return maxi(spd, 1)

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

## Essence cost to place this Icon. Flat for every Icon now (see Constants.TD_TOWER_COST).
func get_cost() -> int:
	return Constants.TD_TOWER_COST

## Static cost lookup so menus can price an Icon without instancing a tower. The card is accepted
## for API symmetry (and a future per-card cost) but every Icon currently costs the same.
static func cost_for(_card_def: CardDefinition) -> int:
	return Constants.TD_TOWER_COST

func can_fire() -> bool:
	return cooldown_remaining <= 0.0

func tick_cooldown(delta: float) -> void:
	if cooldown_remaining > 0.0:
		cooldown_remaining -= delta

func reset_cooldown() -> void:
	cooldown_remaining = get_cooldown()
