extends Node

var failures: int = 0

func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		failures += 1

func body(side: bool, lifesteal: int = 0) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.hp = 10
	definition.attack = 4
	definition.defense = 0
	definition.attack_ability = CardAbility.new()
	if lifesteal > 0:
		definition.attack_ability.keyword = &"LIFESTEAL"
		definition.attack_ability.keyword_value = lifesteal
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.stance = Constants.Stance.ATTACK
	card.creature_state = Constants.CreatureState.AWAKE
	return card

func _ready() -> void:
	await get_tree().process_frame
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	for shields: int in [0, 2, 20]:
		var attacker := body(true, 2)
		attacker.current_hp = 9
		var target := body(false)
		target.current_shield = shields
		mm._resolve_attack(attacker, target)
		check("Lifesteal on %d SHD target heals and overflows once" % shields,
			attacker.current_hp == 11 and attacker.overheal == 1 and attacker.max_hp == 10)
	var full := body(true, 2)
	var shielded := body(false)
	shielded.current_shield = 100
	mm._resolve_attack(full, shielded)
	mm._resolve_attack(full, shielded)
	check("full-health Lifesteal stacks overheal", full.current_hp == 14 and full.overheal == 4)
	full.take_true_damage(3)
	check("Lifesteal overheal erodes with damage", full.current_hp == 11 and full.overheal == 1 and full.max_hp == 10)
	var zero := body(true, 2)
	zero.current_attack = 0
	mm._resolve_attack(zero, shielded)
	check("zero damage grants no Lifesteal", zero.current_hp == 10 and zero.overheal == 0)
	var undead := body(true, 2)
	undead.definition.living_type = Constants.LivingType.UNDEAD
	mm._resolve_attack(undead, shielded)
	check("Undead carriers can still Lifesteal and overheal", undead.current_hp == 12 and undead.overheal == 2)
	var burned := body(true, 2)
	burned.current_hp = 8
	burned.heal_suppression_remaining = 2
	mm._resolve_attack(burned, shielded)
	check("FIRE-blocked healing is not turned into overheal", burned.current_hp == 8 and burned.overheal == 0 and burned.heal_suppression_remaining == 0)

	var board := TCGBoardState.new()
	var allies: Array[TCGCardInstance] = []
	for living_type: int in [Constants.LivingType.LIVING, Constants.LivingType.UNDEAD, Constants.LivingType.MECH]:
		var ally := body(true)
		ally.definition.living_type = living_type
		ally.current_hp = 5
		for element: int in Constants.STACKING_ELEMENTS:
			ally.element_stacks[element] = 2
		ally.heal_suppression_remaining = 2
		board.place_creature(ally, Constants.BoardRow.FRONT, allies.size(), true)
		allies.append(ally)
	var enemy := body(false)
	enemy.element_stacks[Constants.ElementType.FIRE] = 2
	board.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	var spell := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_special_natures_mending"), true)
	var preview := SpecialResolver.get_special_preview(spell.definition, null, board, true)
	check("Mending previews every ally, including Undead and Mech", preview.size() == 3)
	for entry: Dictionary in preview:
		check("Mending preview shows +1 HP and all removed stacks", entry.amount == 1 and entry.cleansed == Constants.STACKING_ELEMENTS.size() * 2)
	var result := SpecialResolver.resolve_special(spell, null, board, true)
	for ally: TCGCardInstance in allies:
		check("Mending cleanses all elemental stacks", ally.element_stacks.is_empty() and ally.heal_suppression_remaining == 0)
		check("Mending grants exactly +1 overheal without full-healing", ally.current_hp == 6 and ally.overheal == 1 and ally.max_hp == 10)
	check("Mending affects no enemies", enemy.current_hp == 10 and enemy.element_stacks[Constants.ElementType.FIRE] == 2)
	check("Mending telemetry records actual HP grant", result.total_healed == 3)
	spell.definition = spell.definition.duplicate(true)
	spell.definition.special_ability.health_modifier = 3
	SpecialResolver.resolve_special(spell, null, board, true)
	check("Mending reads its editable HP magnitude", allies[0].current_hp == 9 and allies[0].overheal == 4)
	mm.free()
	print("Mending/Lifesteal failures: %d" % failures)
	get_tree().quit(1 if failures else 0)
