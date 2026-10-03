## Ward preview regressions compare both adapters with actual production attacks.
extends Node

var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	await get_tree().process_frame
	# hp, max, shield, incoming, ward, type, sanguine, suppression, overheal, final HP, final shield
	var cases: Array[Dictionary] = [
		{"name": "wounded Living survives", "v": [2, 3, 0, 3, 1, Constants.LivingType.LIVING, 0, 0, 0, 1, 0]},
		{"name": "full HP grants overheal first", "v": [3, 3, 0, 4, 1, Constants.LivingType.LIVING, 0, 0, 0, 1, 0]},
		{"name": "existing overheal gains more before hit", "v": [5, 3, 0, 6, 2, Constants.LivingType.LIVING, 0, 0, 2, 3, 0]},
		{"name": "shield absorbs after ward healing", "v": [2, 3, 2, 4, 1, Constants.LivingType.LIVING, 0, 0, 0, 2, 0]},
		{"name": "Sanguine blocks healing", "v": [2, 3, 0, 3, 1, Constants.LivingType.LIVING, 1, 0, 0, 0, 0]},
		{"name": "Sanguine blocks full-HP grant", "v": [3, 3, 0, 3, 1, Constants.LivingType.LIVING, 1, 0, 1, 1, 0]},
		{"name": "Fire spends healing budget", "v": [2, 3, 0, 3, 1, Constants.LivingType.LIVING, 0, 1, 0, 0, 0]},
		{"name": "Fire does not block direct overheal", "v": [3, 3, 0, 4, 1, Constants.LivingType.LIVING, 0, 1, 0, 1, 0]},
		{"name": "multi-point ward", "v": [1, 5, 0, 4, 2, Constants.LivingType.LIVING, 0, 0, 0, 1, 0]},
		{"name": "fully converted hit", "v": [1, 5, 0, 1, 3, Constants.LivingType.LIVING, 0, 0, 0, 2, 0]},
		{"name": "Mech ward cannot convert", "v": [4, 5, 0, 3, 1, Constants.LivingType.MECH, 0, 0, 0, 1, 0]},
		{"name": "Undead ward cannot convert", "v": [4, 5, 0, 3, 1, Constants.LivingType.UNDEAD, 0, 0, 0, 1, 0]},
		{"name": "unwarded lethal overkill", "v": [2, 3, 1, 5, 0, Constants.LivingType.LIVING, 0, 0, 0, -2, 0]},
	]
	for fixture: Dictionary in cases:
		verify_case(str(fixture["name"]), fixture["v"])
	print("TCG WARD PREVIEW CONTRACT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func verify_case(label: String, values: Array) -> void:
	var definition := CardDefinition.new()
	definition.hp = 20
	definition.attack = values[3]
	definition.defense = 0
	definition.attack_ability = CardAbility.new()
	definition.attack_ability.attack_type = Constants.AttackType.RANGED
	definition.attack_ability.element = Constants.ElementType.MAGIC
	var attacker := TCGCardInstance.create_from_definition(definition, true)
	attacker.switch_stance(Constants.Stance.ATTACK)
	var ward_definition := CardDefinition.new()
	ward_definition.hp = values[1]
	ward_definition.defense = 0
	ward_definition.living_type = values[5]
	if values[4] > 0:
		ward_definition.passive_ability = CardAbility.new()
		ward_definition.passive_ability.keyword = &"HEAL_ON_DMG"
		ward_definition.passive_ability.keyword_value = values[4]
	var target := TCGCardInstance.create_from_definition(ward_definition, false)
	target.current_hp = values[0]
	target.current_shield = values[2]
	target.overheal = values[8]
	target.heal_suppression_remaining = values[7]
	if values[6] > 0:
		target.element_stacks[Constants.ElementType.SANGUINE] = values[6]
	var manager := TCGMatchManager.new()
	manager.board_state = TCGBoardState.new()
	manager.board_state.place_creature(attacker, Constants.BoardRow.FRONT, 0, true)
	manager.board_state.place_creature(target, Constants.BoardRow.FRONT, 0, false)
	var events: Array[Dictionary] = []
	manager.attack_resolved.connect(func(_a: TCGCardInstance, _t: TCGCardInstance, result: Dictionary) -> void: events.append(result))
	var before: String = var_to_str([target.to_net_view(2), target.heal_suppression_remaining])
	var rng_before: int = manager.board_state.match_rng.state
	seed(834901)
	var next_global: int = randi()
	seed(834901)
	var preview: AttackPreview = manager.preview_attack(attacker, target)
	var ai_preview: Dictionary = AIEvaluator.expected_damage(attacker, target, manager.board_state)
	check(label + ": pure state and RNG", before == var_to_str([target.to_net_view(2), target.heal_suppression_remaining])
		and rng_before == manager.board_state.match_rng.state and randi() == next_global)
	manager._resolve_attack(attacker, target)
	check(label + ": independent committed pools", target.current_hp == values[9] and target.current_shield == values[10])
	check(label + ": UI and AI lethal prediction", preview.kills == (target.current_hp <= 0) and bool(ai_preview["kills"]) == (target.current_hp <= 0))
	if events.size() == 1:
		var actual: Dictionary = events[0]
		check(label + ": amount/dealt/overkill", preview.damage == int(actual.get("total_damage", 0))
			and preview.dealt == int(actual.get("hp_lost", 0)) + int(actual.get("shield_absorbed", 0))
			and preview.overkill == int(actual.get("overkill", 0)) and int(ai_preview["damage"]) == preview.damage)
	else:
		check(label + ": one production result", false)
	manager.free()
