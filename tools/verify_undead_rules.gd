extends Node
var failures: int = 0
func check(label: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok: failures += 1
func body(side: bool, undead: bool = false) -> TCGCardInstance:
	var d := CardDefinition.new()
	d.hp = 30
	d.attack = 5
	d.defense = 0
	d.living_type = Constants.LivingType.UNDEAD if undead else Constants.LivingType.LIVING
	d.attack_ability = CardAbility.new()
	d.attack_ability.element = Constants.ElementType.PHYSICAL
	var c := TCGCardInstance.create_from_definition(d, side)
	c.creature_state = Constants.CreatureState.AWAKE
	c.stance = Constants.Stance.ATTACK
	return c
func _ready() -> void:
	await get_tree().process_frame
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	for element: int in [Constants.ElementType.POISON, Constants.ElementType.SANGUINE, Constants.ElementType.PHYSICAL]:
		var a := body(true)
		a.definition.attack_ability.element = element
		var t := body(false, true)
		var expected: int = 5 if element == Constants.ElementType.PHYSICAL else 3
		check("Undead preview resistance: " + str(element), mm.preview_attack(a, t).damage == expected)
		mm._resolve_attack(a, t)
		check("Undead actual resistance and no pips: " + str(element), t.current_hp == 30 - expected and t.element_stacks.is_empty())
		check("Static deck metrics match resistance: " + str(element), is_equal_approx(TCGDeckMetrics.survival_fraction(t.definition, element, true), 1.0 if element == Constants.ElementType.PHYSICAL else 0.5))
	var target := body(false, true)
	for element: int in [Constants.ElementType.POISON, Constants.ElementType.SANGUINE]:
		target.apply_element_stack(element, 4)
		EffectElements.apply_element_on_hit(null, target, element, 200, 2)
	check("Undead rejects direct and on-hit Poison/Sanguine pips", target.element_stacks.is_empty() and target.current_hp == 30)
	var drain := body(true)
	drain.definition.attack_ability.keyword = &"LIFESTEAL"
	drain.definition.attack_ability.keyword_value = 2
	drain.current_hp = 20
	mm._resolve_attack(drain, target)
	check("Attacking undead damages but grants no Lifesteal", drain.current_hp == 20 and target.current_hp == 25 and drain.overheal == 0)
	drain.current_hp = 30
	target.current_shield = 10
	mm._resolve_attack(drain, target)
	check("Undead shield hits cannot grant Lifesteal overheal", drain.current_hp == 30 and drain.overheal == 0 and target.current_shield == 5)
	var living := body(false)
	mm._resolve_attack(drain, living)
	check("Living targets still grant Lifesteal overheal", drain.current_hp == 32 and drain.overheal == 2)
	var healer := body(true)
	healer.current_attack = 3
	healer.definition.attack_ability.element = Constants.ElementType.HEAL
	var heal_target := body(false, true)
	heal_target.current_shield = 20
	check("Heal preview converts to 150 percent damage rounded up", mm.preview_attack(healer, heal_target).damage == 5)
	mm._resolve_attack(healer, heal_target)
	check("Healing deals 150 percent damage to Undead", heal_target.current_hp == 30 and heal_target.current_shield == 15)
	check("Shared healing matrix also deals 150 percent", HealResolver.resolve_heal(3, Constants.LivingType.UNDEAD) == -5)
	var board := TCGBoardState.new()
	board.place_creature(target, Constants.BoardRow.FRONT, 0, false)
	var wrath := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"s26_ra_special_crimson_wrath"), true)
	var preview := SpecialResolver.get_special_preview(wrath.definition, null, board, true)
	check("Wrath preview shows resisted damage without pips on Undead", preview.size() == 1 and preview[0].amount == 2 and preview[0].get("stacks", 0) == 0)
	var converted := body(false)
	converted.apply_element_stack(Constants.ElementType.SANGUINE, 2)
	converted.apply_element_stack(Constants.ElementType.POISON, 2)
	board.place_creature(converted, Constants.BoardRow.FRONT, 1, false)
	var prize := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"s26_ra_special_drain_the_prize"), true)
	SpecialResolver.resolve_special(prize, converted, board, true)
	check("Turning Undead clears newly immune pips", converted.is_undead() and converted.element_stacks.is_empty() and converted.max_hp == 30)
	var rot := body(false, true)
	rot.definition.passive_ability = CardAbility.new()
	rot.definition.passive_ability.keyword = &"ROTBORN"
	check("Undead rule takes precedence over poison transmutation", not rot.transmutes_poison() and rot.resolve_incoming_damage(Constants.ElementType.POISON, 5).damage == 3)
	var networked := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"s26_ra_blood_ravager"), true)
	networked.add_overheal(2)
	var viewer := TCGCardInstance.from_net_view(networked.to_net_view(1), true)
	check("Network view retains Undead type and overheal capacity", viewer.is_undead() and viewer.overheal == 2)
	mm.free()
	print("Undead failures: ", failures)
	get_tree().quit(1 if failures else 0)
