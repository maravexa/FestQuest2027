## Deterministic adapters checked against production commits, plus mixed return probabilities.
extends Node

var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition: failures += 1

func creature(side: bool, hp: int, damage: int, element: Constants.ElementType,
		kind: Constants.LivingType = Constants.LivingType.LIVING) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.hp = hp
	definition.attack = damage
	definition.defense = 0
	definition.living_type = kind
	definition.attack_ability = CardAbility.new()
	definition.attack_ability.element = element
	definition.attack_ability.attack_type = Constants.AttackType.MELEE
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.creature_state = Constants.CreatureState.AWAKE
	card.switch_stance(Constants.Stance.ATTACK)
	return card

func match_for(attacker: TCGCardInstance, target: TCGCardInstance) -> TCGMatchManager:
	var manager := TCGMatchManager.new()
	manager.board_state = TCGBoardState.new()
	manager.board_state.place_creature(attacker, Constants.BoardRow.FRONT, 0, true)
	manager.board_state.place_creature(target, Constants.BoardRow.FRONT, 0, false)
	return manager

func _ready() -> void:
	await get_tree().process_frame
	for kind: Constants.LivingType in [Constants.LivingType.LIVING, Constants.LivingType.UNDEAD, Constants.LivingType.MECH]:
		var attacker := creature(true, 20, 4, Constants.ElementType.HEAL)
		var target := creature(false, 10, 1, Constants.ElementType.PHYSICAL, kind)
		target.current_hp = 5
		target.current_shield = 3
		var manager := match_for(attacker, target)
		var preview: AttackPreview = manager.preview_attack(attacker, target)
		var ai: Dictionary = AIEvaluator.expected_damage(attacker, target, manager.board_state)
		manager._resolve_attack(attacker, target)
		match kind:
			Constants.LivingType.LIVING:
				check("Living HEAL adapter and commit", preview.is_heal and preview.damage == 4 and target.current_hp == 9 and int(ai["damage"]) == 0)
			Constants.LivingType.UNDEAD:
				check("Undead HEAL is shields-first damage", not preview.is_heal and preview.damage == 6 and target.current_hp == 2 and target.current_shield == 0 and int(ai["damage"]) == 6)
			Constants.LivingType.MECH:
				check("Mech HEAL is immune", preview.immune and preview.damage == 0 and target.current_hp == 5 and int(ai["damage"]) == 0)
		manager.free()
	verify_cleanse_and_immunity()
	verify_returns()
	print("TCG ATTACK OUTCOMES: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func verify_cleanse_and_immunity() -> void:
	var attacker := creature(true, 20, 4, Constants.ElementType.HEAL)
	attacker.definition.attack_ability.keyword = &"CLEANSE"
	attacker.definition.attack_ability.keyword_value = 1
	var target := creature(false, 10, 2, Constants.ElementType.PHYSICAL)
	target.current_hp = 5
	target.element_stacks[Constants.ElementType.HEX] = 1
	var manager := match_for(attacker, target)
	var preview: AttackPreview = manager.preview_attack(attacker, target)
	manager._resolve_attack(attacker, target)
	check("Cleanse has no heal/damage/return preview", preview.damage == 0 and not preview.is_heal and preview.return_components.is_empty() and target.current_hp == 5 and target.element_stacks.is_empty())
	manager.free()
	attacker = creature(true, 20, 4, Constants.ElementType.POISON)
	target = creature(false, 10, 2, Constants.ElementType.PHYSICAL)
	target.definition.passive_ability = CardAbility.new()
	target.definition.passive_ability.keyword = &"ROTBORN"
	target.current_hp = 5
	target.heal_suppression_remaining = 1
	manager = match_for(attacker, target)
	preview = manager.preview_attack(attacker, target)
	manager._resolve_attack(attacker, target)
	check("Rotborn healing obeys remaining suppression", preview.is_heal and preview.damage == 3 and target.current_hp == 8)
	manager.free()
	attacker = creature(true, 20, 4, Constants.ElementType.FIRE)
	target = creature(false, 10, 2, Constants.ElementType.PHYSICAL)
	target.definition.passive_ability = CardAbility.new()
	target.definition.passive_ability.keyword = &"FIRE_IMMUNE"
	manager = match_for(attacker, target)
	preview = manager.preview_attack(attacker, target)
	manager._resolve_attack(attacker, target)
	check("Fire immunity preview and commit", preview.immune and preview.damage == 0 and target.current_hp == 10)
	manager.free()

func add_parry_ward(target: TCGCardInstance, parry_chance: int, ward_damage: int) -> void:
	target.definition.attack_ability.keyword = &"PARRY"
	target.definition.attack_ability.keyword_value = parry_chance
	target.definition.passive_ability = CardAbility.new()
	target.definition.passive_ability.keyword = &"PIP_MELEE"
	target.definition.passive_ability.keyword_value = ward_damage
	target.definition.passive_ability.element = Constants.ElementType.FIRE
	target.definition.passive_ability.attack_type = Constants.AttackType.SPELL

func verify_returns() -> void:
	var attacker := creature(true, 20, 1, Constants.ElementType.MAGIC)
	var target := creature(false, 20, 4, Constants.ElementType.STORM)
	add_parry_ward(target, 50, 2)
	var manager := match_for(attacker, target)
	var preview: AttackPreview = manager.preview_attack(attacker, target)
	check("Mixed fixture has separate components", preview.return_components.size() == 2)
	if preview.return_components.size() == 2:
		var parry: Dictionary = preview.return_components[0]
		var ward: Dictionary = preview.return_components[1]
		check("Parry keeps 4 Storm at 50 percent", parry["damage"] == 4 and parry["chance"] == 50 and parry["element"] == Constants.ElementType.STORM)
		check("Ward keeps 2 Fire at 100 percent and Spell type", ward["damage"] == 2 and ward["chance"] == 100 and ward["element"] == Constants.ElementType.FIRE and ward["attack_type"] == Constants.AttackType.SPELL)
		check("Mixed result never labels six damage guaranteed", preview.return_damage == 0 and preview.return_damage_chance == 0)
	attacker.apply_dodge_buff(0.5, 2)
	target.apply_dodge_buff(0.5, 2)
	preview = manager.preview_attack(attacker, target)
	check("Return probabilities account for initial and counter dodge", preview.return_components.size() == 2 and preview.return_components[0]["chance"] == 13 and preview.return_components[1]["chance"] == 50)
	manager.free()
	# Force both sides of the parry roll by selecting a seed in the isolated match stream.
	for parry_lands: bool in [false, true]:
		attacker = creature(true, 20, 1, Constants.ElementType.MAGIC)
		target = creature(false, 20, 4, Constants.ElementType.STORM)
		add_parry_ward(target, 50, 2)
		manager = match_for(attacker, target)
		for candidate: int in range(100):
			manager.board_state.match_rng.seed = candidate
			if (manager.board_state.match_rng.randi() % 100 < 50) == parry_lands:
				manager.board_state.match_rng.seed = candidate
				break
		manager._resolve_attack(attacker, target)
		check("Mixed committed branch parry=%s" % parry_lands, attacker.current_hp == (14 if parry_lands else 18))
		manager.free()
	attacker = creature(true, 20, 30, Constants.ElementType.MAGIC)
	target = creature(false, 20, 4, Constants.ElementType.STORM)
	add_parry_ward(target, 50, 2)
	manager = match_for(attacker, target)
	preview = manager.preview_attack(attacker, target)
	manager._resolve_attack(attacker, target)
	check("Lethal target keeps ward but cannot parry", preview.return_components.size() == 1 and preview.return_components[0]["source"] == "ward" and attacker.current_hp == 18)
	manager.free()
	attacker = creature(true, 3, 1, Constants.ElementType.MAGIC)
	target = creature(false, 20, 4, Constants.ElementType.STORM)
	add_parry_ward(target, 100, 2)
	manager = match_for(attacker, target)
	preview = manager.preview_attack(attacker, target)
	manager._resolve_attack(attacker, target)
	check("Lethal counter prevents later ward", preview.return_components.size() == 1 and preview.return_components[0]["source"] == "parry" and preview.return_pip_chance == 0 and not attacker.is_alive() and attacker.element_stacks.is_empty())
	manager.free()

	attacker = creature(true, 1, 1, Constants.ElementType.MAGIC)
	target = creature(false, 20, 4, Constants.ElementType.STORM)
	add_parry_ward(target, 50, 2)
	# A lethal outgoing hit suppresses parry so only the ward can kill this attacker.
	attacker.current_attack = 30
	manager = match_for(attacker, target)
	preview = manager.preview_attack(attacker, target)
	manager._resolve_attack(attacker, target)
	check("Lethal ward damage advertises no surviving pip", preview.return_components.size() == 1 and preview.return_components[0]["damage"] == 2 and preview.return_pip_chance == 0 and not attacker.is_alive() and attacker.element_stacks.is_empty())
	manager.free()
	attacker = creature(true, 5, 1, Constants.ElementType.MAGIC)
	target = creature(false, 20, 4, Constants.ElementType.STORM)
	add_parry_ward(target, 50, 2)
	manager = match_for(attacker, target)
	preview = manager.preview_attack(attacker, target)
	check("Ward pip chance respects sequential counter damage", preview.return_pip_chance == 50)
	manager.free()
