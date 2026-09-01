## PotionEffect — the single source of truth for what an equipped potion does PER TURN.
##
## A potion's CardDefinition Stats section (attack/defense/speed/hp) is a STATIC buff: applied once
## at equip by TCGCardInstance._apply_gear_stat_bonuses and reversed on expiry. Its gear ABILITY is
## the recurring half — it fires once at equip and once per tick that does not expire the potion, so
## a potion procs exactly Constants.POTION_DURATION_TURNS times over its life.
##
## The engine applies the effect and every preview describes it from per_turn_effect(), so the two
## cannot drift. Before this existed, six separate readers hand-mirrored gear values and the
## offensive-poison predicate was written out five times.
##
## SCOPING IS MANDATORY: these markers are reinterpreted ONLY for cards where
## TCGCardInstance.is_consumable_gear() is true. Permanent gear already uses the same element values
## for unrelated things — mg_heal_staff (Weapon, HEAL) drives the weapon element override in
## get_element_for_stance(), tf_jagged_armor and rs_mycorrhizal_armor carry POISON, and
## mg_mishas_amulet / nc_branded_apron use REGENERATE. Reinterpreting element globally would break
## them, so every function here checks is_consumable_gear() first.
##
## PERMANENT gear's per-turn payload therefore does NOT live here. The one that exists today is
## REGENERATE, keyed on the ability KEYWORD (never the element) — see
## TCGUpkeepResolver.gear_regen_per_turn(), which the same preview panels call alongside
## describe_per_turn() so both halves of "what does this gear do each turn" get displayed.
class_name PotionEffect

## Per-turn effect kinds returned by per_turn_effect().
const KIND_POISON: StringName = &"poison"
const KIND_HEAL: StringName = &"heal"
const KIND_MAX_HEAL: StringName = &"max_heal"

## What this potion does each turn it is equipped.
## Returns {} for non-potions, for potions with no gear ability, and for pure stat-block potions
## (Stamina Potion, Murkwater Wine) whose whole effect is the static Stats section.
## Returned shape: {kind: StringName, amount: int} — `amount` is the base value BEFORE any
## DOUBLE_HEALING doubling, which depends on the holder and is resolved at application time.
static func per_turn_effect(gear_def: CardDefinition) -> Dictionary:
	if not TCGCardInstance.is_consumable_gear(gear_def):
		return {}
	var ga: CardAbility = gear_def.get_gear_ability()
	if ga == null or ga.damage_modifier <= 0:
		return {}
	# POISON before MAX_HEAL, mirroring the order the equip-time arms used, so a card that somehow
	# carries both resolves the same way it always did.
	if ga.element == Constants.ElementType.POISON:
		return {"kind": KIND_POISON, "amount": ga.damage_modifier}
	if ga.keyword == &"MAX_HEAL":
		return {"kind": KIND_MAX_HEAL, "amount": ga.damage_modifier}
	if ga.element == Constants.ElementType.HEAL:
		return {"kind": KIND_HEAL, "amount": ga.damage_modifier}
	return {}

## True for an offensive POISON potion (Health Poison) — the only gear that may be aimed at an ENEMY
## creature. Every targeting path gates on this: the player's click handler and equip highlights, the
## gear hover preview, and both AI gear scorers.
static func is_offensive_poison(gear_def: CardDefinition) -> bool:
	return per_turn_effect(gear_def).get("kind", &"") == KIND_POISON

## Short player-facing summary of the per-turn effect, e.g. "2 HP healed per turn" — "" when the
## potion has no recurring effect. Used by the preview panels so the wording is written once.
static func describe_per_turn(gear_def: CardDefinition) -> String:
	var effect: Dictionary = per_turn_effect(gear_def)
	if effect.is_empty():
		return ""
	var amount: int = int(effect["amount"])
	match effect["kind"]:
		KIND_POISON:
			# Named through Constants.element_pip_label rather than spelling out "poison pip" — see
			# Constants.ELEMENT_PIP_NAMES for why no player-facing string says "pip".
			return "%s per turn" % Constants.element_pip_label(Constants.ElementType.POISON, amount)
		KIND_HEAL:
			return "%d HP healed per turn" % amount
		KIND_MAX_HEAL:
			return "%d HP max-healed per turn" % amount
	return ""
