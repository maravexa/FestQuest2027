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
##   godot --headless tools/verify_mages_guild.tscn
extends Node

var _failures: int = 0

const REQUIRED_SECTIONS: Array[String] = ["mara splash", "novice ward"]
var _completed: Array[String] = []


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
		_ok("%s carries RESIST_SPELL" % card_id, mage.has_keyword(&"RESIST_SPELL"))
		_ok("%s no longer carries the element-matched RESIST" % card_id,
			not mage.has_keyword(&"RESIST"))

		# A FIRE spell: halved, whatever element it carries — that is what "spell resist" means.
		_ok("%s: a FIRE spell is halved (10 -> %d)" % [card_id, _hit(mage, Constants.ElementType.FIRE, 10, Constants.AttackType.SPELL)],
			_hit(mage, Constants.ElementType.FIRE, 10, Constants.AttackType.SPELL) == 5)
		# THE NARROWING: a MAGIC-element MELEE blow (Baker Julie's Sweet Roll) now lands in full.
		# The old MAGIC RESIST halved it, because resist_covers matches the element as well.
		_ok("%s: a MAGIC-element MELEE blow lands in FULL (10 -> %d)" % [card_id, _hit(mage, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE)],
			_hit(mage, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE) == 10)
		_ok("%s: a MAGIC-element RANGED blow lands in FULL" % card_id,
			_hit(mage, Constants.ElementType.MAGIC, 10, Constants.AttackType.RANGED) == 10)
		# Untyped damage (a special, the splash preview, the TD reuse) is not a spell attack.
		_ok("%s: untyped damage is not covered" % card_id,
			_hit(mage, Constants.ElementType.MAGIC, 10, -1) == 10)

	# The control: Mara keeps the element-matched RESIST, so the two wards stay distinguishable.
	var mara: TCGCardInstance = _spawn(&"mg_arch_mage_mara")
	if mara != null:
		mara.stance = Constants.Stance.DEFENSE
		_ok("Mara's Greater Ward is still the element-matched RESIST", mara.has_keyword(&"RESIST"))
		_ok("...so it still halves a MAGIC-element melee blow (10 -> %d)"
				% _hit(mara, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE),
			_hit(mara, Constants.ElementType.MAGIC, 10, Constants.AttackType.MELEE) == 5)
	_completed.append("novice ward")


## Damage that survives the target's defensive chain — the engine's own pipeline, not a re-derivation.
func _hit(target: TCGCardInstance, element: Constants.ElementType, damage: int, attack_type: int) -> int:
	var events: Array[Dictionary] = []
	var result: Dictionary = DamagePipeline.defense_modifiers(
		target, element, damage, attack_type == Constants.AttackType.MELEE, events, attack_type)
	return int(result["damage"])
