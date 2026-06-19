## CardStatProfile — the gear/aura/status-free kernel that turns a CardDefinition (+ stance) into
## base combat stats. This is the shared core of the "card → gameplay entity" translation that
## every layer does: the IconsTD tower (TDTower.*_for_stance), the Empire Icon unit (EIUnit.setup),
## and — as the canonical reference — the Icons & Minions creature.
##
## Scope on purpose: these are PURE functions of the card data + stance only. They deliberately do
## NOT know about gear, auras, element stacks (HEX/SHRED), kill-trigger bonuses, or keyword buffs.
## TCGCardInstance.get_effective_attack/shield/speed layer all of that match-state math ON TOP of
## this same base + stance-ability formula, so it stays the canonical (and intentionally separate)
## consumer; the gear/aura-free layers (TD towers, EI units) share this kernel directly instead of
## re-deriving the formula. Mirrors the per-stance model documented on TDTower.
##
## Stance semantics (matching the card game): the attack ability's damage_modifier applies only in
## ATTACK stance; the defense ability's shield_modifier only in DEFENSE stance; the active stance's
## ability contributes its speed_modifier. All stat results are clamped (attack/speed ≥ 1, shield ≥ 0).
class_name CardStatProfile
extends RefCounted

## The attack type that fixes range tier / projectile behaviour. MELEE when the card has no attack
## ability (the card game's default).
static func attack_type(def: CardDefinition) -> Constants.AttackType:
	if def != null and def.attack_ability != null:
		return def.attack_ability.attack_type
	return Constants.AttackType.MELEE

## The on-hit element carried by the attack ability (the "weapon"), or PHYSICAL when there is none.
static func element(def: CardDefinition) -> Constants.ElementType:
	if def != null and def.attack_ability != null:
		return def.attack_ability.element
	return Constants.ElementType.PHYSICAL

## Proc chance (0–100) of the attack ability's element, or 0 when there is no attack ability.
static func proc_chance(def: CardDefinition) -> int:
	if def != null and def.attack_ability != null:
		return def.attack_ability.elemental_chance
	return 0

## Element stacks applied per proc (floored at 1), or 1 when there is no attack ability.
static func stack_count(def: CardDefinition) -> int:
	if def != null and def.attack_ability != null:
		return maxi(def.attack_ability.stack_count, 1)
	return 1

## Per-hit damage for a stance: base attack (+ attack ability's damage_modifier in ATTACK stance
## only). Floored at 1.
static func attack_for_stance(def: CardDefinition, stance: Constants.Stance) -> int:
	var dmg: int = def.attack if def != null else 0
	if stance == Constants.Stance.ATTACK and def != null and def.attack_ability != null:
		dmg += def.attack_ability.damage_modifier
	return maxi(dmg, 1)

## Shield for a stance: base defense (+ defense ability's shield_modifier in DEFENSE stance only).
## Floored at 0.
static func shield_for_stance(def: CardDefinition, stance: Constants.Stance) -> int:
	var shield: int = def.defense if def != null else 0
	if stance == Constants.Stance.DEFENSE and def != null and def.defense_ability != null:
		shield += def.defense_ability.shield_modifier
	return maxi(shield, 0)

## Effective speed for a stance: base speed + the active stance ability's speed_modifier. Floored at 1.
static func speed_for_stance(def: CardDefinition, stance: Constants.Stance) -> int:
	var spd: int = def.speed if def != null else 1
	var ab: CardAbility = null
	if def != null:
		ab = def.attack_ability if stance == Constants.Stance.ATTACK else def.defense_ability
	if ab != null:
		spd += ab.speed_modifier
	return maxi(spd, 1)
