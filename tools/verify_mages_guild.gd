## verify_mages_guild.gd — headless checks for the two Mages Guild card rules that were wrong.
##
##  1. Arch Mage Mara's Stormbolt is printed "Deals splash DMG" and carried no SPLASH keyword, so it
##     never splashed. It must splash in ATTACK stance — and only there, since the keyword rides the
##     attack ability rather than the card's index.
##  2. The Novice Mages' ward is printed "half spell damage", but an element-matched MAGIC RESIST
##     also catches MAGIC-element WEAPON blows (Baker Julie's melee Sweet Roll, Chef Ironhide's
##     ranged War Bark) — so the robes were quietly blunting swords. RESIST_SPELL covers the attack
##     TYPE and nothing else.
##
##     UPDATED 0.6.1 (the Mages wave). The Novices now carry TWO element RESISTs and no
##     RESIST_SPELL: the ward resists MAGIC, the passive resists their own element (frost/fire/
##     storm). The two sets are disjoint on purpose — that is what makes it impossible for the pair
##     to compound, which an earlier cut of this wave (RESIST_SPELL 50 + attunement 50) did, taking
##     a same-element spell down to 3 of 10 on a 2 HP common.
##
##     Rule 2's original complaint is therefore RETIRED rather than violated. It was never "a MAGIC
##     resist must not cover weapon blows" — it was that the card SAID "half spell damage" while
##     covering them. This ward says "Half MAGIC DMG" and covers exactly that, so the text and the
##     engine agree again. `DamagePipeline` now applies the first resist that COVERS the hit, and
##     only one, so a card carrying both is still a single 50% step.
##
##   godot --headless tools/verify_mages_guild.tscn
extends Node

var _failures: int = 0

const REQUIRED_SECTIONS: Array[String] = ["mara splash", "novice ward"]
var _completed: Array[String] = []

## Which element each Novice Mage's 0.6.1 Elemental Attunement passive resists — its OWN, matching
## the Elemental of the same pillar. MAGIC is deliberately absent from all three (see rule 2).
const ATTUNEMENT: Dictionary = {
	&"mg_novice_flame_mage": Constants.ElementType.FIRE,
	&"mg_novice_frost_mage": Constants.ElementType.FROST,
	&"mg_novice_storm_mage": Constants.ElementType.STORM,
}


func _ready() -> void:
	await get_tree().process_frame
	_check_mara_splash()
	_check_novice_ward()
	for section: String in REQUIRED_SECTIONS:
		if section not in _completed:
			_failures += 1
			print("  FAIL section '%s' did not run to completion" % section)
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	get_tree().quit(1 if _failures > 0 else 0)


func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if detail != "" else ""])


func _spawn(card_id: StringName, is_player: bool = true) -> TCGCardInstance:
	var def: CardDefinition = CardDatabase.get_card(card_id)
	if def == null:
		return null
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(def, is_player)
	inst.creature_state = Constants.CreatureState.AWAKE
	return inst


func _check_mara_splash() -> void:
	print("\n-- Arch Mage Mara: Stormbolt splashes --")
	var mara: TCGCardInstance = _spawn(&"mg_arch_mage_mara")
	_ok("Mara resolves", mara != null)
	if mara == null:
		return
	var attack: CardAbility = mara.definition.attack_ability
	_ok("her attack ability still says it splashes",
		attack != null and attack.description.to_lower().contains("splash"))
	mara.stance = Constants.Stance.ATTACK
	# has_keyword is the exact read TCGMatchManager step 12b gates the splash on.
	_ok("THE FIX: SPLASH is live in ATTACK stance", mara.has_keyword(&"SPLASH"))
	mara.stance = Constants.Stance.DEFENSE
	_ok("...and off in DEFENSE, where Greater Ward is the active ability",
		not mara.has_keyword(&"SPLASH"))
	_completed.append("mara splash")


func _check_novice_ward() -> void:
	print("\n-- Novice Mages: the ward covers spells and only spells --")
	for card_id: StringName in [&"mg_novice_flame_mage", &"mg_novice_frost_mage", &"mg_novice_storm_mage"]:
		var mage: TCGCardInstance = _spawn(card_id)
		if mage == null:
			_ok("%s resolves" % card_id, false)
			continue
		var own: Constants.ElementType = ATTUNEMENT[card_id]
		# 0.6.1 final: the Novices carry TWO RESIST abilities and NO RESIST_SPELL. The ward resists
		# MAGIC; the passive resists their own element. The two elements are disjoint by
		# construction, which is the whole point — see the "never stacks" assertion below.
		_ok("%s carries no RESIST_SPELL" % card_id, not mage.has_keyword(&"RESIST_SPELL"))
		_ok("%s carries RESIST" % card_id, mage.has_keyword(&"RESIST"))
		# Read off the DEFINITION: this checks how the card is AUTHORED (ward + attunement both
		# printed), a fixed property of the .tres, not what is live in the spawn stance. Since 0.6.2
		# every runtime keyword read is stance-aware, so there is no blind instance finder to borrow.
		var resists: Array[CardAbility] = []
		if mage.definition != null:
			for ability: Variant in [mage.definition.attack_ability, mage.definition.defense_ability, mage.definition.passive_ability]:
				var ab: CardAbility = ability as CardAbility
				if ab != null and ab.keyword == &"RESIST":
					resists.append(ab)
		_ok("%s carries exactly two RESIST abilities (ward + attunement)" % card_id,
			resists.size() == 2, "found %d" % resists.size())
		var elements: Array[int] = []
		for r: CardAbility in resists:
			elements.append(int(r.element))
		_ok("%s wards MAGIC and is attuned to %s" % [card_id, Constants.ElementType.keys()[own]],
			int(Constants.ElementType.MAGIC) in elements and int(own) in elements, str(elements))

		# THE POINT OF THE REWRITE: exactly ONE resist step ever applies, so two 50% resists can
		# never compound into 75%. Checked on the two hits that reach a different ability each.
		_ok("%s: a MAGIC spell is halved once (10 -> %d)" % [card_id, _hit(mage, Constants.ElementType.MAGIC, 10, Constants.AttackType.SPELL)],
			_hit(mage, Constants.ElementType.MAGIC, 10, Constants.AttackType.SPELL) == 5)
		_ok("%s: a hit in its OWN element is halved once, not twice (10 -> %d)" % [card_id, _hit(mage, own, 10, Constants.AttackType.SPELL)],
			_hit(mage, own, 10, Constants.AttackType.SPELL) == 5)
		# The attunement bites a WEAPON blow in that element too, exactly as an Elemental's does.
		_ok("%s: a MELEE blow in its own element is halved (10 -> %d)" % [card_id, _hit(mage, own, 10, Constants.AttackType.MELEE)],
			_hit(mage, own, 10, Constants.AttackType.MELEE) == 5)
		# A third element it has no answer to lands in full — the resists are narrow, not blanket.
		var foreign: Constants.ElementType = Constants.ElementType.POISON
		_ok("%s: a POISON melee blow lands in FULL (10 -> %d)" % [card_id, _hit(mage, foreign, 10, Constants.AttackType.MELEE)],
			_hit(mage, foreign, 10, Constants.AttackType.MELEE) == 10)
		# The ward is a MAGIC resist again (0.6.1), so a MAGIC-element WEAPON blow — Baker Julie's
		# melee Sweet Roll, Chef Ironhide's ranged War Bark — IS halved once more. That is no longer
		# the bug it was: the old ward was printed "half spell damage" and the mismatch was the
		# problem. This one is printed "Half MAGIC DMG" and does exactly that.
		_ok("%s: a MAGIC-element MELEE blow is halved, matching its text (10 -> %d)" % [card_id, _hit(mage, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE)],
			_hit(mage, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE) == 5)
		# Untyped damage (a special, the splash preview, the TD reuse) still passes the type arms —
		# but a MAGIC-element hit matches on ELEMENT, so it is covered whatever the type.
		_ok("%s: an untyped hit in its own element is still covered" % card_id,
			_hit(mage, own, 10, -1) == 5)

	# The control: Mara's Greater Ward was retyped to RESIST_SPELL in the 0.6.1 ward split, so the
	# two wards stay distinguishable — hers reads the attack TYPE, the Novices' read the element.
	var mara: TCGCardInstance = _spawn(&"mg_arch_mage_mara")
	if mara != null:
		mara.stance = Constants.Stance.DEFENSE
		_ok("Mara's Greater Ward is the spell ward (RESIST_SPELL)", mara.has_keyword(&"RESIST_SPELL"))
		_ok("...so a MAGIC-element MELEE blow lands in full (10 -> %d)"
				% _hit(mara, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE),
			_hit(mara, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE) == 10)
		_ok("...and a FIRE spell is halved (10 -> %d)"
				% _hit(mara, Constants.ElementType.FIRE, 10, Constants.AttackType.SPELL),
			_hit(mara, Constants.ElementType.FIRE, 10, Constants.AttackType.SPELL) == 5)
	_completed.append("novice ward")


## Damage that survives the target's defensive chain — the engine's own pipeline, not a re-derivation.
func _hit(target: TCGCardInstance, element: Constants.ElementType, damage: int, attack_type: int) -> int:
	var events: Array[Dictionary] = []
	var result: Dictionary = DamagePipeline.defense_modifiers(
		target, element, damage, attack_type == Constants.AttackType.MELEE, events, attack_type)
	return int(result["damage"])
