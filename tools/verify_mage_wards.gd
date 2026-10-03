extends Node

var failures: int = 0

func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		failures += 1

func body(attack_type: Constants.AttackType = Constants.AttackType.MELEE) -> TCGCardInstance:
	var d := CardDefinition.new()
	d.hp = 20
	d.attack = 1
	d.defense = 0
	d.attack_ability = CardAbility.new()
	d.attack_ability.attack_type = attack_type
	var c := TCGCardInstance.create_from_definition(d, true)
	c.stance = Constants.Stance.ATTACK
	c.creature_state = Constants.CreatureState.AWAKE
	return c

func defender(id: StringName) -> TCGCardInstance:
	var c := TCGCardInstance.create_from_definition(CardDatabase.get_card(id).duplicate(true), false)
	c.switch_stance(Constants.Stance.DEFENSE)
	c.creature_state = Constants.CreatureState.AWAKE
	return c

func _ready() -> void:
	await get_tree().process_frame
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	for name: String in ["flame", "frost", "storm"]:
		var ward := defender(StringName("mg_%s_elemental" % name))
		var element: Constants.ElementType = ward.definition.defense_ability.element
		var a := body()
		var preview := mm.preview_attack(a, ward)
		check(name + " preview: 1 matching damage and stack", preview.return_damage == 1 and preview.return_element == element and preview.return_pip_count == 1)
		mm._resolve_attack(a, ward)
		check(name + " retaliates for 1 HP and 1 stack", a.current_hp == 19 and a.element_stacks.get(element, 0) == 1)
		a = body()
		a.current_shield = 3
		mm._resolve_attack(a, ward)
		check(name + " retaliation hits shields first", a.current_hp == 20 and a.current_shield == 2)
		for kind: Constants.AttackType in [Constants.AttackType.RANGED, Constants.AttackType.SPELL]:
			a = body(kind)
			mm._resolve_attack(a, ward)
			check(name + " ignores non-melee", a.current_hp == 20 and a.element_stacks.is_empty())
		ward.switch_stance(Constants.Stance.ATTACK)
		a = body()
		mm._resolve_attack(a, ward)
		check(name + " ward inactive in ATK", a.current_hp == 20 and a.element_stacks.is_empty())
		ward = defender(StringName("mg_%s_elemental" % name))
		ward.definition.defense_ability.keyword_value = 3
		a = body()
		mm._resolve_attack(a, ward)
		check(name + " reads editable damage", a.current_hp == 17)
		var novice := defender(StringName("mg_novice_%s_mage" % name))
		check(name + " novice: SPELL resistance 25%", novice.definition.defense_ability.keyword == &"RESIST_SPELL" and novice.definition.defense_ability.get_resist_pct() == 25)
		check(name + " novice resists spell damage of any element", novice.resolve_incoming_damage(Constants.ElementType.HEX, 8, false, Constants.AttackType.SPELL).damage == 6)
		check(name + " novice no longer resists MAGIC melee", novice.resolve_incoming_damage(Constants.ElementType.MAGIC, 8, true, Constants.AttackType.MELEE).damage == 8)
		novice.switch_stance(Constants.Stance.ATTACK)
		check(name + " novice resistance DEF only", novice.resolve_incoming_damage(Constants.ElementType.HEX, 8, false, Constants.AttackType.SPELL).damage == 8)
	var legacy := defender(&"gg_barkeep")
	var attacker := body()
	mm._resolve_attack(attacker, legacy)
	check("existing stack-only ward deals no damage", attacker.current_hp == 20 and attacker.element_stacks.get(Constants.ElementType.FROST, 0) == 1)
	var fire := defender(&"mg_flame_elemental")
	attacker = body()
	attacker.definition.passive_ability = CardAbility.new()
	attacker.definition.passive_ability.keyword = &"FIRE_IMMUNE"
	mm._resolve_attack(attacker, fire)
	check("retaliation respects FIRE immunity", attacker.current_hp == 20)
	fire = defender(&"mg_flame_elemental")
	fire.current_shield = 0
	fire.current_hp = 1
	attacker = body()
	mm._resolve_attack(attacker, fire)
	check("lethal incoming hit still retaliates", not fire.is_alive() and attacker.current_hp == 19)
	fire = defender(&"mg_flame_elemental")
	attacker = body()
	attacker.current_hp = 1
	mm._resolve_attack(attacker, fire)
	check("retaliation can kill attacker", not attacker.is_alive())
	mm.free()
	print("Mage ward failures: %d" % failures)
	get_tree().quit(1 if failures else 0)
