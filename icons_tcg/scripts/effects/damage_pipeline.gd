## DamagePipeline — single source of truth for attack damage modifiers.
##
## Offense: the attacker-side multipliers (UNDEAD_BANE / BEAST_BANE /
## BOUNTY_HUNTER) that were previously duplicated between preview_attack and
## _resolve_attack.
## Defense: the target-side resistance chain that was previously implemented
## twice — in TCGCardInstance.resolve_incoming_damage (preview / specials,
## silent) and inline in _resolve_attack (commit path, collecting keyword
## events and the resisted total).
##
## Rounding: BOTH sides of the pipeline round UP. Offensive multipliers always
## did; the defensive chain used to truncate with int(), which meant a stack of
## two 50% resists annihilated any hit of 3 or less and made small-and-wide decks
## pay a systematic tax (see docs/S25_EXOTIC_BALANCE_AUDIT.md §2, systemic finding 2). Every
## reduction below now goes through _reduce(), so a hit that starts at 1 or more
## always lands for at least 1 — a resist shaves damage, it never deletes it.
## True immunities are unaffected: they are early-returns in the caller, and a
## resist authored at 100% still multiplies to a clean 0.
##
## The tuning values live in the Constants combat-tuning section. Preview
## contexts pass a scratch `events` array and discard it.
class_name DamagePipeline
extends RefCounted


## Does a RESIST authored for `resist_element` cover this hit?
##
## Matching the element is the base rule. ONE element also covers an attack TYPE:
##
##   • PHYSICAL also covers every MELEE or RANGED attack
##
## Every other element — MAGIC included since 0.6.1 — stays strictly elemental. A Frost resist is
## about frost; a MAGIC resist is about the MAGIC element and nothing else. Damage with no attack
## type behind it (specials, the splash preview, the tower-defense reuse) passes -1 and matches on
## element alone.
##
## MAGIC used to cover every SPELL-type attack as well, so a ward printed "Half MAGIC DMG" also
## halved a FIRE spell with nothing on the card to explain it — and, read the other way, a "magic
## ward" blunted the MAGIC-element WEAPON swings that most Painted Sirens and Crescent Academy cards
## make. Neither half was printed anywhere. The three ward functions are now separate and each says
## what it does: RESIST is elemental, RESIST_SPELL is the attack type, RESIST_ALL is everything.
##
## PHYSICAL deliberately keeps its widening. It is the same shape of over-reach, but it was not part
## of the 0.6.1 ward split and retyping it is its own design decision — see the analysis recorded in
## docs/games/icons-tcg/balance/0.6.md.
static func resist_covers(resist_element: Constants.ElementType, attack_element: Constants.ElementType, attack_type: int) -> bool:
	if resist_element == attack_element:
		return true
	if attack_type < 0:
		return false
	if resist_element == Constants.ElementType.PHYSICAL:
		return attack_type == Constants.AttackType.MELEE or attack_type == Constants.AttackType.RANGED
	return false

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

## HEAL element vs an UNDEAD target: a heal reverses into 150% true damage. DOUBLE_HEALING doubles
## the base FIRST, then the 1.5x is applied and rounded up — the operation order matters, so the
## formula lives in exactly one place. Shared by the live and preview paths.
static func heal_vs_undead_damage(attacker: TCGCardInstance, base: int) -> int:
	return int(ceil(float(heal_amount(attacker, base)) * Constants.HEAL_VS_UNDEAD_MULT))


## Creature-vs-creature damage modifiers, applied in pipeline order
## (UNDEAD_BANE → BEAST_BANE → BOUNTY_HUNTER → source-scoped resists). Appends the commit
## path's keyword event strings to `events`.
static func offense_modifiers(
	attacker: TCGCardInstance,
	target: TCGCardInstance,
	base_damage: int,
	events: Array[Dictionary]
) -> int:
	var dmg: int = base_damage

	# UNDEAD_BANE — +50% damage to undead
	if attacker.has_keyword(&"UNDEAD_BANE") and target.is_undead():
		dmg = int(ceil(float(dmg) * Constants.DMG_MULT_UNDEAD_BANE))
		events.append({"keyword": "UNDEAD_BANE", "text": "UNDEAD_BANE: %s deals 150%% damage to undead!" % attacker.definition.card_name})

	# BEAST_BANE — +50% damage to Beasts
	if attacker.has_keyword(&"BEAST_BANE") and target.definition.subclass.to_lower() == "beast":
		dmg = int(ceil(float(dmg) * Constants.DMG_MULT_BEAST_WHISPERER))
		events.append({"keyword": "BEAST_BANE", "text": "BEAST_BANE: %s deals 150%% damage to Beasts!" % attacker.definition.card_name})

	# BOUNTY_HUNTER — +1 damage to Icons
	if attacker.has_keyword(&"BOUNTY_HUNTER") and target.definition.card_class == Constants.CardClass.ICON:
		dmg += Constants.DMG_BONUS_BOUNTY_HUNTER
		events.append({"keyword": "BOUNTY_HUNTER", "text": "BOUNTY_HUNTER: %s deals +1 to Icon!" % attacker.definition.card_name})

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

	return dmg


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
	var dmg: int = damage
	var resisted_total: int = 0

	# UNDEAD carries no innate physical resistance. Being undead means exactly one thing — the HEAL
	# interaction inverts (see HEAL_VS_UNDEAD_MULT above) — and nothing else. The blanket 50% cut
	# against PHYSICAL was removed in 0.5.7 because it made the type quietly tanky against the
	# commonest damage in the game on top of its printed stats.

	# RESIST — reduce incoming damage when the hit falls inside the creature's resist (see
	# resist_covers: the authored element, plus MELEE/RANGED for a PHYSICAL resist). Works for RESIST
	# from creature abilities and from equipped gear, and is live only in the stance that prints it.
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
		var duel_reduced: int = _reduce(dmg, Constants.RESIST_MULT_DUELIST)
		events.append({"keyword": "DUELIST", "text": "DUELIST: %s parries the blow (%d%% reduction, %d → %d)!" % [
			target.definition.card_name,
			roundi((1.0 - Constants.RESIST_MULT_DUELIST) * 100.0),
			dmg, duel_reduced,
		]})
		resisted_total += dmg - duel_reduced
		dmg = duel_reduced

	# ANTIDOTE — 50% damage reduction (floored) on every covered non-Poison element. Poison's full
	# immunity is handled by the caller before this chain. The covered set defaults to Fire / Poison /
	# Frost but may be narrowed; stack immunity is enforced separately in apply_element_stack().
	if target.resists_element_via_antidote(attack_element) and dmg > 0:
		var antidote_reduced: int = _reduce(dmg, Constants.RESIST_MULT_ANTIDOTE)
		events.append({"keyword": "ANTIDOTE", "text": "ANTIDOTE: %s resists %s damage (50%% reduction, %d → %d)!" % [
			target.definition.card_name,
			Constants.ElementType.keys()[attack_element],
			dmg, antidote_reduced,
		]})
		resisted_total += dmg - antidote_reduced
		dmg = antidote_reduced

	# RESIST_LAST_ELEMENT (Painted Sirens) — 50% resistance to the LAST element that struck this creature.
	# Reads the instance's recorded colorshift_last_hit_element (the commit path records it AFTER
	# this runs, so the first hit of a new element lands full and only repeats are resisted). Read-
	# only here, so the side-effect-free preview path shows the same reduction it will take.
	if target.has_keyword(&"RESIST_LAST_ELEMENT") and target.colorshift_last_hit_element == int(attack_element) and dmg > 0:
		var cs_reduced: int = _reduce(dmg, Constants.RESIST_MULT_COLORSHIFT)
		events.append({"keyword": "RESIST_LAST_ELEMENT", "text": "RESIST_LAST_ELEMENT: %s resists repeated %s damage (%d → %d)!" % [
			target.definition.card_name,
			Constants.ElementType.keys()[attack_element],
			dmg, cs_reduced,
		]})
		resisted_total += dmg - cs_reduced
		dmg = cs_reduced

	# Temporary all-damage resistance buff (e.g. Arcane Barrier) — reduces any element.
	if target.damage_resist_buff_active and target.damage_resist_buff_pct > 0.0 and dmg > 0:
		var resist_reduced: int = _reduce(dmg, 1.0 - target.damage_resist_buff_pct)
		events.append({"keyword": "RESIST", "text": "RESIST: %s resists %.0f%% of all damage (%d → %d)!" % [
			target.definition.card_name,
			target.damage_resist_buff_pct * 100.0,
			dmg, resist_reduced,
		]})
		resisted_total += dmg - resist_reduced
		dmg = resist_reduced

	return {"damage": maxi(0, dmg), "resisted": resisted_total}
