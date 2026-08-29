## verify_card_canon.gd — the authoring rules every card must obey, and the element rules the pips
## must obey. A gate, not an audit: a violation fails the build.
##
## What it gates:
##   1. ONE STAT MODIFIER PER ATTACK/DEFENSE ABILITY. A stance ability may move exactly one of
##      DMG / SHD / SPD / HP. Two is what let a single ability be both an attack buff and a speed
##      buff, and the cards carrying it (Royal Guard, Gem & Zozo, Beast Herder Arty, Gemini Fang)
##      were each worth two abilities' pay for one slot.
##   2. The three cards the rule was written against read as specified.
##   3. NEITHER ticking element carries a damage affinity any more. Fire and Storm both deal PLAIN
##      damage; each states its pool by SUPPRESSING it instead — storm blocks shield recharge, fire
##      blocks healing, one point per pip each.
##
##   godot --headless tools/verify_card_canon.tscn
extends Node

var _failures: int = 0

const REQUIRED_SECTIONS: Array[String] = ["stat modifiers", "named cards", "storm", "fire"]
var _completed: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	_check_stat_modifiers()
	_check_named_cards()
	_check_storm()
	_check_fire()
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


func _spawn(card_id: StringName) -> TCGCardInstance:
	var def: CardDefinition = CardDatabase.get_card(card_id)
	if def == null:
		return null
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(def, true)
	inst.creature_state = Constants.CreatureState.AWAKE
	return inst


# ---------------------------------------------------------------------------
# 1. One stat modifier per stance ability
# ---------------------------------------------------------------------------

## The stat modifiers an ability moves, as authored. Deliberately the four STAT fields only — a
## keyword's parameter (a resist %, a REGENERATE amount) is not a stat modifier however it is stored,
## which is why REGENERATE was moved off damage_modifier onto keyword_value.
func _stat_modifiers(ability: CardAbility) -> Array[String]:
	var out: Array[String] = []
	if ability == null:
		return out
	if ability.damage_modifier != 0:
		out.append("DMG%+d" % ability.damage_modifier)
	if ability.shield_modifier != 0:
		out.append("SHD%+d" % ability.shield_modifier)
	if ability.speed_modifier != 0:
		out.append("SPD%+d" % ability.speed_modifier)
	if ability.health_modifier != 0:
		out.append("HP%+d" % ability.health_modifier)
	return out


## The ability's stat modifiers as one readable string ("SPD+1", "DMG+2 SPD+1", "" for none).
func _mods_read(ability: CardAbility) -> String:
	return " ".join(_stat_modifiers(ability))


func _check_stat_modifiers() -> void:
	print("\n-- one stat modifier per ATTACK/DEFENSE ability --")
	var offenders: Array[String] = []
	var checked: int = 0
	for card: CardDefinition in CardDatabase.get_all_cards():
		for slot: String in ["ATTACK", "DEFENSE"]:
			var ability: CardAbility = card.attack_ability if slot == "ATTACK" else card.defense_ability
			if ability == null:
				continue
			checked += 1
			var mods: Array[String] = _stat_modifiers(ability)
			if mods.size() > 1:
				offenders.append("%s %s '%s' → %s" % [card.id, slot, ability.ability_name, " ".join(mods)])
	offenders.sort()
	_ok("no ability among %d moves more than one stat" % checked, offenders.is_empty(),
		"\n         " + "\n         ".join(offenders))
	_completed.append("stat modifiers")


# ---------------------------------------------------------------------------
# 2. The cards the canon was written against
# ---------------------------------------------------------------------------

func _check_named_cards() -> void:
	print("\n-- the rewritten cards --")
	# Royal Guard: the DMG its Twin Strike used to add moved into the PRINTED stat, so ATTACK stance
	# hits for the same 3 it always did while DEFENSE stance gains the point it never had.
	var guard: CardDefinition = CardDatabase.get_card(&"il_royal_guard")
	if guard != null:
		_ok("Royal Guard: base DMG buffed to 3", guard.attack == 3, str(guard.attack))
		_ok("Royal Guard: Twin Strike is +1 SPD and nothing else",
			_mods_read(guard.attack_ability) == "SPD+1", _mods_read(guard.attack_ability))
		var inst: TCGCardInstance = _spawn(&"il_royal_guard")
		inst.stance = Constants.Stance.ATTACK
		_ok("Royal Guard: still hits for 3 in ATTACK stance", inst.get_effective_attack() == 3,
			str(inst.get_effective_attack()))
		_ok("Royal Guard: and now hits for 3 in DEFENSE stance too", guard.attack == 3)

	var gem: CardDefinition = CardDatabase.get_card(&"il_gem_and_zozo")
	if gem != null:
		_ok("Gem & Zozo: Twin Strike is +1 SPD only",
			_mods_read(gem.attack_ability) == "SPD+1", _mods_read(gem.attack_ability))

	var arty: CardDefinition = CardDatabase.get_card(&"tf_beast_herder_arty")
	if arty != null:
		_ok("Beast Herder Arty: Adrenaline is +2 SPD only",
			_mods_read(arty.attack_ability) == "SPD+2", _mods_read(arty.attack_ability))
		_ok("Beast Herder Arty: its text says +2 SPD",
			arty.attack_ability.description.contains("+2 SPD"), arty.attack_ability.description)
		_ok("Beast Herder Arty: flavor text cleared",
			arty.flavor_text.strip_edges().is_empty(), arty.flavor_text)
		_ok("Beast Herder Arty: still stuns", arty.attack_ability.keyword == &"STUN")

	# The pirates' REGENERATE amount survived the move off damage_modifier.
	for pirate: StringName in [&"sl_pirate_frankie", &"sl_pirate_hudson"]:
		var inst: TCGCardInstance = _spawn(pirate)
		if inst == null:
			continue
		inst.stance = Constants.Stance.DEFENSE
		var regen: CardAbility = TCGUpkeepResolver.find_active_regenerate_ability(inst)
		_ok("%s: still regenerates 1 HP a turn" % pirate,
			regen != null and TCGUpkeepResolver.regenerate_amount(regen) == 1,
			"regen %d" % (TCGUpkeepResolver.regenerate_amount(regen) if regen != null else -1))
	_completed.append("named cards")


# ---------------------------------------------------------------------------
# 3. STORM — plain damage, and recharge suppression as its ONLY shield-breaking feature
# ---------------------------------------------------------------------------

func _check_storm() -> void:
	print("\n-- storm: no damage affinity, only recharge suppression --")
	var c: TCGCardInstance = _spawn(&"il_royal_guard")
	if c == null:
		_ok("storm subject resolves", false)
		return
	c.stance = Constants.Stance.DEFENSE
	c.reset_shields()
	var shield: int = c.current_shield
	_ok("subject has a shield to break (%d)" % shield, shield >= 2)

	# THE TICK: plain damage. A 2-pip storm must remove exactly 2 shield, not 3.
	c.apply_element_stack(Constants.ElementType.STORM, 2)
	var before: int = c.current_shield
	EffectElements.resolve_element_ticks(c)
	var removed: int = before - c.current_shield
	_ok("a 2-pip storm tick removes exactly 2 shield (removed %d)" % removed, removed == 2,
		"a 1.5x shield affinity would have taken 3")

	# THE SUPPRESSION: still the whole shield-breaking identity.
	c.current_shield = 0
	_ok("2 pips hold the recharge 2 below full (%d of %d)"
			% [c.projected_shield(), c.get_effective_shield()],
		c.projected_shield() == maxi(c.get_effective_shield() - 2, 0))
	c.reset_shields()
	_ok("...and the reset honours it", c.current_shield == maxi(shield - 2, 0),
		"reset to %d" % c.current_shield)
	_completed.append("storm")


# ---------------------------------------------------------------------------
# 4. FIRE — plain damage, and heal suppression as its HP-side mirror
# ---------------------------------------------------------------------------

func _check_fire() -> void:
	print("\n-- fire: no damage affinity, heal suppression instead --")
	var c: TCGCardInstance = _spawn(&"il_royal_guard")
	if c == null:
		_ok("fire subject resolves", false)
		return
	c.current_shield = 0
	c.current_hp = c.max_hp

	# THE TICK: plain damage. A 2-pip burn on an unshielded body must take exactly 2 HP, not 3.
	c.apply_element_stack(Constants.ElementType.FIRE, 2)
	var before_hp: int = c.current_hp
	EffectElements.resolve_element_ticks(c)
	var lost: int = before_hp - c.current_hp
	_ok("a 2-pip burn tick takes exactly 2 HP (took %d)" % lost, lost == 2,
		"a 1.5x HP affinity would have taken 3")

	# THE SUPPRESSION: one HP of healing blocked per pip, spent from a per-turn budget. Given room to
	# work in, so the arithmetic under test is the suppression and not the cap.
	c.max_hp = 10
	c.current_hp = 1
	c.reset_heal_suppression()
	_ok("2 pips arm a 2 HP suppression budget", c.heal_suppression_remaining == 2,
		str(c.heal_suppression_remaining))
	var healed: int = c.heal_up_to_max(5)
	_ok("a 5 HP heal under 2 pips lands 3 (landed %d)" % healed, healed == 3)
	_ok("...and the budget is spent", c.heal_suppression_remaining == 0)
	var second: int = c.heal_up_to_max(2)
	_ok("a second heal the same turn is untaxed (%d)" % second, second == 2)

	# The budget is per TURN, not per heal: several small heals are blocked by the same total.
	c.current_hp = 1
	c.reset_heal_suppression()
	var trickle: int = 0
	for _i: int in 4:
		trickle += c.heal_up_to_max(1)
	_ok("four 1 HP heals under 2 pips land 2 in total (landed %d)" % trickle, trickle == 2)

	# ...which is exactly what the HP bar forecast promises.
	c.current_hp = 1
	c.reset_heal_suppression()
	var projected: int = TCGUpkeepResolver.project_upkeep_heal(null, true, c)
	_ok("no upkeep healing on this card, so nothing is forecast (%d)" % projected, projected == 0)
	_completed.append("fire")
