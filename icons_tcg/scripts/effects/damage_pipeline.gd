## Pure offense and defense calculations shared by committed attacks and previews.
## Fractional reductions use _reduce() so nonimmune positive hits retain at least one damage;
## explicit immunities and conversions are handled separately.

class_name DamagePipeline
extends RefCounted


## The canonical S25 Novices always brace for at most one damage. This TCG-only
## rule follows offensive bonuses; shared card data and other games keep their formulas.
static func authored_attack_damage(definition: CardDefinition, stance: int, damage: int) -> int:
	if definition != null and stance == Constants.Stance.DEFENSE and definition.id in [
			&"mg_novice_flame_mage", &"mg_novice_frost_mage", &"mg_novice_storm_mage"]:
		return mini(maxi(damage, 0), 1)
	return damage


## Does a RESIST authored for `resist_element` cover this hit?
##
## RESIST is strictly elemental: PHYSICAL covers PHYSICAL damage, MAGIC covers MAGIC damage, and so
## on, regardless of the attack's MELEE/RANGED/SPELL type. The dedicated RESIST_MELEE,
## RESIST_RANGED, and RESIST_SPELL keywords handle attack-type coverage.
static func resist_covers(resist_element: Constants.ElementType, attack_element: Constants.ElementType, _attack_type: int) -> bool:
	return resist_element == attack_element

## The elements one RESIST ability wards: its `elemental_resistances` when authored, else the
## ability's own element. The list is what lets a resist sit on an ability that ATTACKS with a
## different element — Headmistress Mara's SANGUINE strike broadcasts a FIRE ward — and it is
## what the retired HIGH_HEAT keyword (a fixed 50% FIRE resist) became: RESIST @ FIRE.
static func resist_elements(ability: CardAbility) -> Array[Constants.ElementType]:
	if not ability.elemental_resistances.is_empty():
		return ability.elemental_resistances
	var own: Array[Constants.ElementType] = [ability.element]
	return own

## Does this RESIST ability cover the hit? See resist_covers for the element rule.
static func ability_resists(ability: CardAbility, attack_element: Constants.ElementType, attack_type: int) -> bool:
	for element: Constants.ElementType in resist_elements(ability):
		if resist_covers(element, attack_element, attack_type):
			return true
	return false


## One step of the defensive chain: `damage` scaled by `mult`, rounded UP.
## The single place the defensive rounding rule lives — see the class comment.
## mult == 0.0 (a 100% resist) still yields 0; every other multiplier keeps a
## positive hit positive.
static func _reduce(damage: int, mult: float) -> int:
	if damage <= 0 or mult <= 0.0:
		return 0
	return int(ceil(float(damage) * mult))


## HEAL-element heal amount after DOUBLE_HEALING (Healing Mastery), which doubles all healing this
## attacker does. Shared by the live heal path (_resolve_attack) and the hover preview
## (preview_attack) so the two can never drift.
static func heal_amount(attacker: TCGCardInstance, base: int) -> int:
	if attacker.has_keyword(&"DOUBLE_HEALING"):
		return base * Constants.CHEF_MASTERY_HEAL_MULT
	return base

## HEAL element vs an UNDEAD target: a heal reverses into 150% damage.
## The direct-attack path still applies resistance and spends shields before HP. DOUBLE_HEALING doubles
## the base FIRST, then the 1.5x is applied and rounded up — the operation order matters, so the
## formula lives in exactly one place. Shared by the live and preview paths.
static func heal_vs_undead_damage(attacker: TCGCardInstance, base: int) -> int:
	return authored_attack_damage(attacker.definition, attacker.stance, int(ceil(float(heal_amount(attacker, base)) * Constants.HEAL_VS_UNDEAD_MULT)))


## Creature-vs-creature damage modifiers, applied in pipeline order
## (UNDEAD_BANE → BEAST_BANE → BOUNTY_HUNTER → source-scoped resists). Appends the commit
## path's keyword event strings to `events`.
static func offense_modifiers(
	attacker: TCGCardInstance,
	target: TCGCardInstance,
	base_damage: int,
	events: Array[Dictionary]
) -> int:
	if attacker.environment_protected:
		return 0
	var dmg: int = base_damage

	# UNDEAD_BANE — +50% damage to undead
	if attacker.has_keyword(&"UNDEAD_BANE") and target.is_undead():
		var bane_pct: int = attacker.get_keyword_pct(&"UNDEAD_BANE")
		dmg = int(ceil(float(dmg) * (1.0 + float(bane_pct) / 100.0)))
		events.append({"keyword": "UNDEAD_BANE", "text": "UNDEAD_BANE: %s deals +%d%% damage to undead!" % [attacker.definition.card_name, bane_pct]})

	# BEAST_BANE — +50% damage to Beasts
	if attacker.has_keyword(&"BEAST_BANE") and target.definition.subclass.to_lower() == "beast":
		var bane_pct: int = attacker.get_keyword_pct(&"BEAST_BANE")
		dmg = int(ceil(float(dmg) * (1.0 + float(bane_pct) / 100.0)))
		events.append({"keyword": "BEAST_BANE", "text": "BEAST_BANE: %s deals +%d%% damage to Beasts!" % [attacker.definition.card_name, bane_pct]})

	# BOUNTY_HUNTER — authored flat damage to Icons.
	if attacker.has_keyword(&"BOUNTY_HUNTER") and target.definition.card_class == Constants.CardClass.ICON:
		var bounty: int = attacker.get_keyword_count(&"BOUNTY_HUNTER")
		dmg += bounty
		events.append({"keyword": "BOUNTY_HUNTER", "text": "BOUNTY_HUNTER: %s deals +%d to Icon!" % [attacker.definition.card_name, bounty]})

	# Blood in the Water checks HP before this hit; shield loss and lost overheal do not count.
	if attacker.has_keyword(&"BLOOD_IN_THE_WATER") \
			and attacker.controller_is_player != target.controller_is_player \
			and target.current_hp < target.max_hp \
			and (attacker.get_active_element() != Constants.ElementType.HEAL or target.is_undead()):
		var blood_bonus: int = attacker.get_keyword_count(&"BLOOD_IN_THE_WATER")
		dmg += blood_bonus
		events.append({"keyword": "BLOOD_IN_THE_WATER", "text": "Blood in the Water: %s deals +%d damage to a wounded enemy!" % [attacker.definition.card_name, blood_bonus]})

	# Beast Whisperer no longer makes the carrier untargetable. Beast attacks land normally, then
	# this passive halves their damage. It intentionally composes with the carrier's stance resist:
	# Jason bracing against a PHYSICAL Beast has invested in two independently authored defenses.
	var beast_resist: CardAbility = target.find_active_ability_with_keyword(&"RESIST_BEAST")
	if attacker.definition.subclass.to_lower() == "beast" and beast_resist != null and dmg > 0:
		var reduced: int = _reduce(dmg, 1.0 - beast_resist.get_resist_fraction())
		events.append({"keyword": "RESIST_BEAST", "text": "BEAST WHISPERER: %s resists %d%% of Beast damage (%d → %d)!" % [
			target.definition.card_name, beast_resist.get_resist_pct(), dmg, reduced,
		]})
		dmg = reduced

	# RESIST_UNDEAD is the source-type mirror of RESIST_BEAST. Runtime living-type overrides count:
	# a creature raised as Undead is an Undead source even when its printed card began Living.
	var undead_resist: CardAbility = target.find_active_ability_with_keyword(&"RESIST_UNDEAD")
	if attacker.is_undead() and undead_resist != null and dmg > 0:
		var undead_reduced: int = _reduce(dmg, 1.0 - undead_resist.get_resist_fraction())
		events.append({"keyword": "RESIST_UNDEAD", "text": "RESIST_UNDEAD: %s resists %d%% of Undead damage (%d → %d)!" % [
			target.definition.card_name, undead_resist.get_resist_pct(), dmg, undead_reduced,
		]})
		dmg = undead_reduced

	return authored_attack_damage(attacker.definition, attacker.stance, dmg)


## Target-side resistance chain, applied in pipeline order with step-wise
## int truncation: RESIST (element-matched) →
## RESIST_ALL → RESIST_MELEE → RESIST_RANGED → RESIST_SPELL → ANTIDOTE → temporary resist
## buff. Full immunities (poison vs ROTBORN/undead/ANTIDOTE, FIRE_IMMUNE) must be
## handled by the caller BEFORE this — they pre-empt the pipeline entirely.
## Appends the commit path's keyword event strings to `events` and returns
## {"damage": int, "resisted": int} (resisted = total damage prevented here).
static func defense_modifiers(
	target: TCGCardInstance,
	attack_element: Constants.ElementType,
	damage: int,
	is_melee: bool,
	events: Array[Dictionary],
	attack_type: int = -1
) -> Dictionary:
	if target.environment_protected:
		return {"damage": 0, "resisted": damage}
	var dmg: int = damage
	var resisted_total: int = 0

	# Undead resists direct Poison/Sanguine damage, separately from pip immunity.
	if target.is_undead() and attack_element in [Constants.ElementType.POISON, Constants.ElementType.SANGUINE]:
		var reduced: int = _reduce(dmg, 0.5)
		resisted_total += dmg - reduced
		events.append({"keyword": "UNDEAD", "text": "UNDEAD: %s resists 50%% %s damage (%d → %d)!" % [target.definition.card_name, Constants.ElementType.keys()[attack_element], dmg, reduced]})
		dmg = reduced

	# RESIST — reduce incoming damage when the hit matches the creature's authored resist element.
	# Attack type never widens this coverage; dedicated RESIST_MELEE/RANGED/SPELL keywords do that.
	# Works for creature abilities and equipped gear, and is live only in the stance that prints it.
	#
	# EXACTLY ONE step, and it is the first RESIST ability that actually COVERS this hit — not simply
	# the first RESIST ability on the card. A creature may now carry more than one (0.6.1: the Novice
	# Mages ward MAGIC on their defense ability and their own element on their passive), and reading
	# only the first would let whichever slot won the search order shadow the other, silently
	# switching off half the card. Taking the first COVERING one keeps every resist reachable while
	# still applying a single multiplicative step — two 50% resists must never compound to 75%.
	#
	# A no-op for every card that shipped before this: no card carried two RESIST abilities, and with
	# one the "first" and the "first that covers" are the same ability or no ability at all.
	var resist_ability: CardAbility = null
	for candidate: CardAbility in target.find_all_active_abilities_with_keyword(&"RESIST"):
		if ability_resists(candidate, attack_element, attack_type):
			resist_ability = candidate
			break
	if resist_ability != null and dmg > 0:
		var reduced: int = _reduce(dmg, 1.0 - resist_ability.get_resist_fraction())
		events.append({"keyword": "RESIST", "text": "RESIST: %s resists %s damage (%d%% reduction, %d → %d)!" % [
			target.definition.card_name,
			Constants.ElementType.keys()[attack_element],
			resist_ability.get_resist_pct(),
			dmg, reduced,
		]})
		resisted_total += dmg - reduced
		dmg = reduced

	# RESIST_ALL — flat all-element damage reduction (e.g. Enchanted Earth Corset's "50% damage
	# resist"). Unlike the element-gated RESIST above, this reduces incoming damage of ANY element.
	var resist_all_ability: CardAbility = target.find_active_ability_with_keyword(&"RESIST_ALL")
	if resist_all_ability != null and dmg > 0:
		var ra_reduced: int = _reduce(dmg, 1.0 - resist_all_ability.get_resist_fraction())
		events.append({"keyword": "RESIST", "text": "RESIST: %s resists %d%% of all damage (%d → %d)!" % [
			target.definition.card_name,
			resist_all_ability.get_resist_pct(),
			dmg, ra_reduced,
		]})
		resisted_total += dmg - ra_reduced
		dmg = ra_reduced

	# RESIST_MELEE (Tall Stage / DJ Booth) halves MELEE attacks of any element. RANGED, SPELL,
	# Specials and splash pass through unaffected.
	if is_melee and dmg > 0:
		var melee_resist_ability: CardAbility = target.find_active_ability_with_keyword(&"RESIST_MELEE")
		if melee_resist_ability != null:
			var mr_reduced: int = _reduce(dmg, 1.0 - melee_resist_ability.get_resist_fraction())
			events.append({"keyword": "RESIST", "text": "RESIST: %s resists the melee blow (%d%% reduction, %d → %d)!" % [
				target.definition.card_name,
				melee_resist_ability.get_resist_pct(),
				dmg, mr_reduced,
			]})
			resisted_total += dmg - mr_reduced
			dmg = mr_reduced

	# RESIST_RANGED — ranged attacks of any element, and only ranged attacks.
	if attack_type == Constants.AttackType.RANGED and dmg > 0:
		var ranged_resist_ability: CardAbility = target.find_active_ability_with_keyword(&"RESIST_RANGED")
		if ranged_resist_ability != null:
			var rr_reduced: int = _reduce(dmg, 1.0 - ranged_resist_ability.get_resist_fraction())
			events.append({"keyword": "RESIST_RANGED", "text": "RESIST_RANGED: %s resists the ranged attack (%d%% reduction, %d → %d)!" % [
				target.definition.card_name,
				ranged_resist_ability.get_resist_pct(),
				dmg, rr_reduced,
			]})
			resisted_total += dmg - rr_reduced
			dmg = rr_reduced

	# RESIST_SPELL — the mirror of RESIST_MELEE: halve SPELL attacks of any element, and ONLY spells.
	# Since 0.6.1 this is the only keyword that reads the attack type as "spell": a MAGIC RESIST is
	# strictly elemental again, so the two no longer overlap. Arch Mage Mara's Greater Ward is the
	# shipped carrier — a ward printed "half spell damage" now means exactly that.
	if attack_type == Constants.AttackType.SPELL and dmg > 0:
		var spell_resist_ability: CardAbility = target.find_active_ability_with_keyword(&"RESIST_SPELL")
		if spell_resist_ability != null:
			var sr_reduced: int = _reduce(dmg, 1.0 - spell_resist_ability.get_resist_fraction())
			events.append({"keyword": "RESIST", "text": "RESIST: %s wards off the spell (%d%% reduction, %d → %d)!" % [
				target.definition.card_name,
				spell_resist_ability.get_resist_pct(),
				dmg, sr_reduced,
			]})
			resisted_total += dmg - sr_reduced
			dmg = sr_reduced

	# DUELIST (the Duelist subclass — Blademaster Rio / Mercenary Charlie) — a duelist that PARRIES
	# takes half damage from the melee blow it is parrying. Gated on both keywords: the reduction is
	# the duel itself (blade meets blade), so a DUELIST that has lost its PARRY — or is being shot
	# at rather than closed on — gets nothing. The reflect half of the exchange is unchanged and
	# still resolves in TCGMatchManager step 13.
	if is_melee and dmg > 0 and target.has_keyword(&"DUELIST") and target.has_keyword(&"PARRY"):
		var duel_pct: int = target.get_keyword_pct(&"DUELIST")
		var duel_reduced: int = _reduce(dmg, 1.0 - float(duel_pct) / 100.0)
		events.append({"keyword": "DUELIST", "text": "DUELIST: %s parries the blow (%d%% reduction, %d → %d)!" % [
			target.definition.card_name,
			duel_pct,
			dmg, duel_reduced,
		]})
		resisted_total += dmg - duel_reduced
		dmg = duel_reduced

	# ANTIDOTE — 50% damage reduction (floored) on every covered non-Poison element. Poison's full
	# immunity is handled by the caller before this chain. The covered set defaults to Fire / Poison /
	# Frost but may be narrowed; stack immunity is enforced separately in apply_element_stack().
	if target.resists_element_via_antidote(attack_element) and dmg > 0:
		var antidote_pct: int = target.get_keyword_pct(&"ANTIDOTE")
		var antidote_reduced: int = _reduce(dmg, 1.0 - float(antidote_pct) / 100.0)
		events.append({"keyword": "ANTIDOTE", "text": "ANTIDOTE: %s resists %s damage (%d%% reduction, %d → %d)!" % [
			target.definition.card_name,
			Constants.ElementType.keys()[attack_element],
			antidote_pct, dmg, antidote_reduced,
		]})
		resisted_total += dmg - antidote_reduced
		dmg = antidote_reduced

	# RESIST_LAST_ELEMENT (Painted Sirens) — 50% resistance to the LAST element that struck this creature.
	# Reads the instance's recorded colorshift_last_hit_element (the commit path records it AFTER
	# this runs, so the first hit of a new element lands full and only repeats are resisted). Read-
	# only here, so the side-effect-free preview path shows the same reduction it will take.
	if target.has_keyword(&"RESIST_LAST_ELEMENT") and target.colorshift_last_hit_element == int(attack_element) and dmg > 0:
		var cs_pct: int = target.get_keyword_pct(&"RESIST_LAST_ELEMENT")
		var cs_reduced: int = _reduce(dmg, 1.0 - float(cs_pct) / 100.0)
		events.append({"keyword": "RESIST_LAST_ELEMENT", "text": "RESIST_LAST_ELEMENT: %s resists repeated %s damage (%d → %d)!" % [
			target.definition.card_name,
			Constants.ElementType.keys()[attack_element],
			dmg, cs_reduced,
		]})
		resisted_total += dmg - cs_reduced
		dmg = cs_reduced

	# Temporary all-damage resistance buff (e.g. Arcane Barrier) — reduces any element.
	var temporary_resist: float = target.get_damage_resist_pct()
	if temporary_resist > 0.0 and dmg > 0:
		var resist_reduced: int = _reduce(dmg, 1.0 - temporary_resist)
		events.append({"keyword": "RESIST", "text": "RESIST: %s resists %.0f%% of all damage (%d → %d)!" % [
			target.definition.card_name,
			temporary_resist * 100.0,
			dmg, resist_reduced,
		]})
		resisted_total += dmg - resist_reduced
		dmg = resist_reduced

	return {"damage": maxi(0, dmg), "resisted": resisted_total}
