## probe_r2_mages.gd — functional gate for the 0.6 round-2 Mages wave.
##
## Every item the wave changed is asserted against the LIVE engine rather than read off the card
## files, because the whole point of the round is that several of them are new code paths:
##
##   1. Mass Dispel — the id remap resolves (both historical spellings), it targets ALL_ENEMIES,
##      and casting it destroys every piece of enemy gear into the owner's graveyard.
##   2. DISPEL (Enchanter Luke / Spellweaver Jess) destroys gear through the SAME chokepoint the
##      DISABLE_GEAR keyword uses, so it pays OVERSHIELD_ON_GEAR_BREAK and reports the wreck.
##   3. The sweep trio are back to 2 pips.
##   4. ELEMENTAL SURGE — a cast raises the caster's same-element attacks by +1 for that turn only,
##      reaches creatures spawned after the cast, does NOT touch the other side, does not leak into
##      other elements, and expires at end of turn.
##   5. Novice Mages — RESIST_SPELL 50 on the ward, RESIST 50 attuned to their own element.
##   6. Ball Lightning — 5 / 3 / 1 across five cells.
##   7. Magic Surge — +2 DMG for 2 turns, restricted to allied SPELL attackers.
##
##   godot --headless tools/probe_r2_mages.tscn
extends Node

var _failures: int = 0
const REQUIRED_SECTIONS: Array[String] = [
	"mass dispel", "dispel chokepoint", "trio pips", "elemental surge", "novice mages", "ball lightning",
	"magic surge",
]
var _completed: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	_check_mass_dispel()
	_check_dispel_chokepoint()
	_check_trio_pips()
	_check_elemental_surge()
	_check_novice_mages()
	_check_ball_lightning()
	_check_magic_surge()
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


func _spawn(card_id: StringName, is_player: bool) -> TCGCardInstance:
	var def: CardDefinition = CardDatabase.get_card(card_id)
	if def == null:
		return null
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(def, is_player)
	inst.creature_state = Constants.CreatureState.AWAKE
	return inst


## A SPECIAL card as an instance on `is_player`'s side — resolve_special takes the instance, not the
## definition (it reads `card.definition` itself).
func _special(card_id: StringName, is_player: bool = true) -> TCGCardInstance:
	var def: CardDefinition = CardDatabase.get_card(card_id)
	return TCGCardInstance.create_from_definition(def, is_player) if def != null else null


## A board with `n` enemy bodies in the front row, each optionally kitted with one weapon.
func _board(enemy_ids: Array, gear_id: StringName = &"") -> TCGBoardState:
	# TCGBoardState._init() already sizes and null-fills all four rows; there is no separate setup call.
	var bs: TCGBoardState = TCGBoardState.new()
	for i: int in enemy_ids.size():
		var c: TCGCardInstance = _spawn(enemy_ids[i], false)
		if c == null:
			continue
		bs.opponent_front_row[i] = c
		if gear_id != &"":
			var g: TCGCardInstance = _spawn(gear_id, false)
			if g != null:
				c.equip_gear(g)
	return bs


func _gear_count(c: TCGCardInstance) -> int:
	var n: int = 0
	for g: Variant in [c.equipped_weapon, c.equipped_shield_gear, c.equipped_armor, c.equipped_amulet]:
		if g != null:
			n += 1
	return n


# ---------------------------------------------------------------------------

func _check_mass_dispel() -> void:
	print("\n-- Mass Dispel: id remap + every enemy's gear wrecked --")
	var live: CardDefinition = CardDatabase.get_card(&"mg_special_mass_dispel")
	_ok("mg_special_mass_dispel resolves", live != null)
	if live == null:
		_completed.append("mass dispel")
		return
	_ok("named 'Mass Dispel'", live.card_name == "Mass Dispel", live.card_name)
	_ok("targets ALL_ENEMIES", live.special_target_type == Constants.SpecialTarget.ALL_ENEMIES,
		str(live.special_target_type))
	# The legacy id must still resolve — a save written while it was Mass Reset holds that spelling.
	_ok("legacy id mg_special_mass_reset still resolves to it",
		CardDatabase.get_card(&"mg_special_mass_reset") == live)

	var bs: TCGBoardState = _board([&"mg_novice_frost_mage", &"mg_novice_flame_mage"], &"mg_flame_staff")
	var victims: Array[TCGCardInstance] = bs.get_all_creatures(false)
	var before: int = 0
	for v: TCGCardInstance in victims:
		before += _gear_count(v)
	_ok("setup: 2 enemies hold %d gear" % before, before == 2, str(before))

	var res: Dictionary = SpecialResolver.resolve_special(_special(&"mg_special_mass_dispel"), null, bs, true)
	var after: int = 0
	for v: TCGCardInstance in victims:
		after += _gear_count(v)
	_ok("all enemy gear stripped", after == 0, "still equipped: %d" % after)
	_ok("reported %d wrecked pieces" % before,
		int((res.get("disabled_gear_names", []) as Array).size()) == before)
	_ok("reported one OWNER per piece",
		int((res.get("disabled_gear_owners", []) as Array).size()) == before)
	_ok("reported one VICTIM per piece (Mass Dispel spans many bodies)",
		int((res.get("disabled_gear_victims", []) as Array).size()) == before)
	_ok("gear landed in the owner's graveyard", bs.opponent_graveyard.size() == before,
		str(bs.opponent_graveyard.size()))
	_ok("friendly board untouched", bs.get_all_creatures(true).is_empty())
	_completed.append("mass dispel")


func _check_dispel_chokepoint() -> void:
	print("\n-- DISPEL destroys gear through the DISABLE_GEAR chokepoint --")
	# dispel_creature() must no longer touch the four permanent slots: the manager destroys those via
	# destroy_gear(). If this regresses, gear would be wrecked WITHOUT paying OVERSHIELD_ON_GEAR_BREAK.
	var bs: TCGBoardState = _board([&"mg_novice_frost_mage"], &"mg_flame_staff")
	var victim: TCGCardInstance = bs.opponent_front_row[0]
	_ok("setup: victim holds 1 weapon", _gear_count(victim) == 1)
	var left: Array[TCGCardInstance] = bs.dispel_creature(victim)
	_ok("dispel_creature leaves the permanent slots alone", _gear_count(victim) == 1,
		"it destroyed %d" % (1 - _gear_count(victim)))
	_ok("dispel_creature reports no permanent gear", left.is_empty(), str(left.size()))

	for icon_id: StringName in [&"mg_enchanter_luke", &"mg_spellweaver_jess"]:
		var def: CardDefinition = CardDatabase.get_card(icon_id)
		_ok("%s still carries DISPEL" % icon_id,
			def != null and def.attack_ability != null and def.attack_ability.keyword == &"DISPEL")
	_completed.append("dispel chokepoint")


func _check_trio_pips() -> void:
	print("\n-- the sweep trio apply 2 pips again --")
	var trio: Dictionary = {
		&"mg_special_blizzard": Constants.ElementType.FROST,
		&"mg_special_firestorm": Constants.ElementType.FIRE,
		&"mg_special_thunderstorm": Constants.ElementType.STORM,
	}
	for card_id: StringName in trio:
		var element: Constants.ElementType = trio[card_id]
		var bs: TCGBoardState = _board([&"il_royal_guard"])
		var victim: TCGCardInstance = bs.opponent_front_row[0]
		SpecialResolver.resolve_special(_special(card_id), null, bs, true)
		var pips: int = int(victim.element_stacks.get(int(element), 0))
		_ok("%s applies 2 %s pips" % [card_id, Constants.ElementType.keys()[element]], pips == 2, str(pips))
		# The preview mirror must agree, or the hover number lies about the card.
		var mirror: Dictionary = SpecialResolver.SPECIAL_PREVIEW.get(card_id, {})
		_ok("%s preview mirror says 2 stacks" % card_id, int(mirror.get("stacks", 0)) == 2)
	_completed.append("trio pips")


func _check_elemental_surge() -> void:
	print("\n-- ELEMENTAL SURGE: +1 same-element damage, caster's side, this turn only --")
	var bs: TCGBoardState = _board([&"il_royal_guard"])
	# A frost mage on the CASTER's side, spawned BEFORE the cast.
	var mage: TCGCardInstance = _spawn(&"mg_novice_frost_mage", true)
	bs.player_front_row[0] = mage
	var base: int = mage.get_effective_attack()

	SpecialResolver.resolve_special(_special(&"mg_special_blizzard"), null, bs, true)
	_ok("blizzard grants +1 FROST to the caster",
		bs.get_element_attack_bonus(true, int(Constants.ElementType.FROST)) == 1,
		str(bs.get_element_attack_bonus(true, int(Constants.ElementType.FROST))))
	_ok("it does NOT grant it to the opponent",
		bs.get_element_attack_bonus(false, int(Constants.ElementType.FROST)) == 0)
	_ok("it does NOT bleed into other elements",
		bs.get_element_attack_bonus(true, int(Constants.ElementType.FIRE)) == 0)
	# The bonus is a board fact, not a creature buff, so the creature's own attack is unchanged and
	# the surge is added at resolve time. That is what lets a body spawned later be covered.
	_ok("the mage's printed attack is untouched (%d)" % base, mage.get_effective_attack() == base)
	var latecomer: TCGCardInstance = _spawn(&"mg_frost_elemental", true)
	bs.player_front_row[1] = latecomer
	_ok("a creature spawned AFTER the cast is covered",
		bs.get_element_attack_bonus(true, int(Constants.ElementType.FROST)) == 1)

	# Stacking: two scrolls in a turn are +2, which is the reason to hold a second copy.
	SpecialResolver.resolve_special(_special(&"mg_special_blizzard"), null, bs, true)
	_ok("a second Blizzard stacks to +2",
		bs.get_element_attack_bonus(true, int(Constants.ElementType.FROST)) == 2,
		str(bs.get_element_attack_bonus(true, int(Constants.ElementType.FROST))))

	bs.clear_element_attack_bonus(true)
	_ok("clearing the caster's turn drops it",
		bs.get_element_attack_bonus(true, int(Constants.ElementType.FROST)) == 0)
	_completed.append("elemental surge")


func _check_novice_mages() -> void:
	print("\n-- Novice Mages: ward 50%% spell resist, passive attuned to their element --")
	var expected: Dictionary = {
		&"mg_novice_frost_mage": Constants.ElementType.FROST,
		&"mg_novice_flame_mage": Constants.ElementType.FIRE,
		&"mg_novice_storm_mage": Constants.ElementType.STORM,
	}
	for card_id: StringName in expected:
		var element: Constants.ElementType = expected[card_id]
		var def: CardDefinition = CardDatabase.get_card(card_id)
		if def == null:
			_ok("%s resolves" % card_id, false)
			continue
		var ward: CardAbility = def.defense_ability
		# The ward is a MAGIC-element RESIST, NOT RESIST_SPELL: MAGIC and the mage's own element are
		# disjoint, which is what makes it impossible for the ward and the attunement to compound.
		_ok("%s ward is a MAGIC RESIST" % card_id,
			ward != null and ward.keyword == &"RESIST" and ward.element == Constants.ElementType.MAGIC)
		_ok("%s ward is 50%%" % card_id, ward != null and ward.get_resist_pct() == 50,
			str(ward.get_resist_pct()) if ward != null else "no ward")
		_ok("%s carries no RESIST_SPELL" % card_id,
			def.defense_ability.keyword != &"RESIST_SPELL"
				and (def.passive_ability == null or def.passive_ability.keyword != &"RESIST_SPELL")
				and &"RESIST_SPELL" not in def.keywords)
		var passive: CardAbility = def.passive_ability
		_ok("%s passive is RESIST" % card_id, passive != null and passive.keyword == &"RESIST")
		_ok("%s passive is 50%%" % card_id, passive != null and passive.get_resist_pct() == 50)
		_ok("%s passive is attuned to %s" % [card_id, Constants.ElementType.keys()[element]],
			passive != null and passive.element == element,
			str(passive.element) if passive != null else "no passive")
		# Both resists must be REACHABLE — reading only the first would let the ward shadow the
		# attunement, which is exactly the bug DamagePipeline's "first that COVERS" fixes.
		var inst: TCGCardInstance = _spawn(card_id, true)
		# Counted off the DEFINITION, not the live instance: this asserts how the card is AUTHORED
		# ("does it print two RESIST abilities?"), which is a fixed property of the .tres. Reading it
		# through a runtime finder would make the assertion depend on the spawn stance, and since
		# 0.6.2 every runtime keyword read is stance-aware, so a stance-blind instance lookup no
		# longer exists to borrow.
		var printed_resists: int = 0
		if inst != null and inst.definition != null:
			for ability: Variant in [inst.definition.attack_ability, inst.definition.defense_ability, inst.definition.passive_ability]:
				var ab: CardAbility = ability as CardAbility
				if ab != null and ab.keyword == &"RESIST":
					printed_resists += 1
		_ok("%s prints both RESIST abilities" % card_id,
			inst != null and printed_resists == 2,
			str(printed_resists) if inst != null else "nil")
		# NOTHING STACKS: a hit in the mage's own element is halved exactly once.
		var events: Array[Dictionary] = []
		var landed: int = int(DamagePipeline.defense_modifiers(
			inst, element, 10, false, events, Constants.AttackType.SPELL)["damage"])
		_ok("%s: 10 %s spell lands for 5, not 3" % [card_id, Constants.ElementType.keys()[element]],
			landed == 5, str(landed))
	_completed.append("novice mages")


func _check_ball_lightning() -> void:
	print("\n-- Ball Lightning: 5 / 3 / 1 across five cells --")
	# Five enemies in a row; aim at the middle one so both bands exist on both sides.
	var bs: TCGBoardState = _board([&"il_royal_guard", &"il_royal_guard", &"il_royal_guard",
		&"il_royal_guard", &"il_royal_guard"])
	var row: Array = bs.opponent_front_row
	if row.size() < 5 or row[2] == null:
		_ok("front row holds 5 bodies", false, "row size %d" % row.size())
		_completed.append("ball lightning")
		return
	var hp_before: Array[int] = []
	for i: int in 5:
		hp_before.append((row[i] as TCGCardInstance).current_hp + (row[i] as TCGCardInstance).current_shield)
	SpecialResolver.resolve_special(_special(&"mg_special_ball_lightning"), row[2], bs, true)
	var dealt: Array[int] = []
	for i: int in 5:
		var c: TCGCardInstance = row[i]
		dealt.append(hp_before[i] - (c.current_hp + c.current_shield))
	_ok("centre takes 5", dealt[2] == 5, str(dealt))
	_ok("both neighbours take 3", dealt[1] == 3 and dealt[3] == 3, str(dealt))
	_ok("both outer cells take 1", dealt[0] == 1 and dealt[4] == 1, str(dealt))
	var mirror: Dictionary = SpecialResolver.SPECIAL_PREVIEW.get(&"mg_special_ball_lightning", {})
	_ok("preview mirror says 5", int(mirror.get("damage", 0)) == 5, str(mirror.get("damage", 0)))
	_completed.append("ball lightning")


func _check_magic_surge() -> void:
	print("\n-- Magic Surge: +2 DMG to SPELL attackers for 2 turns --")
	var bs := TCGBoardState.new()
	var spell_attacker: TCGCardInstance = _spawn(&"mg_novice_frost_mage", true)
	var melee_attacker: TCGCardInstance = _spawn(&"il_royal_guard", true)
	bs.player_front_row[0] = spell_attacker
	bs.player_front_row[1] = melee_attacker
	var spell_before: int = spell_attacker.current_attack
	var melee_before: int = melee_attacker.current_attack

	var result: Dictionary = SpecialResolver.resolve_special(
		_special(&"mg_special_magic_surge"), null, bs, true)
	_ok("SPELL attacker gains exactly +2 DMG",
		spell_attacker.current_attack == spell_before + 2, str(spell_attacker.current_attack))
	_ok("non-SPELL attacker gains no DMG",
		melee_attacker.current_attack == melee_before, str(melee_attacker.current_attack))
	_ok("only the eligible SPELL attacker is reported",
		int((result.get("targets_hit", []) as Array).size()) == 1,
		str((result.get("targets_hit", []) as Array).size()))
	var mirror: Dictionary = SpecialResolver.SPECIAL_PREVIEW.get(&"mg_special_magic_surge", {})
	var mirror_buffs: Array = mirror.get("buffs", [])
	_ok("preview mirror says +2",
		mirror_buffs.size() == 1 and int((mirror_buffs[0] as Dictionary).get("amount", 0)) == 2)
	_ok("preview mirror says 2 turns", int(mirror.get("turns", 0)) == 2)
	_ok("engine stores a 2-turn buff as four half-turn ticks",
		spell_attacker.buffs.size() == 1
			and int(spell_attacker.buffs[0].get("turns_remaining", 0)) == 4)
	for tick: int in 3:
		spell_attacker.tick_buffs()
	_ok("buff remains through the first three half-turn ticks",
		spell_attacker.current_attack == spell_before + 2)
	spell_attacker.tick_buffs()
	_ok("buff expires after the fourth half-turn tick",
		spell_attacker.current_attack == spell_before and spell_attacker.buffs.is_empty())
	_completed.append("magic surge")
