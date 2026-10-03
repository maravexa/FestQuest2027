## godot --headless tools/verify_tf_tuning.tscn -- --no-mods
extends Node

var failures: int = 0

func _ok(label: String, condition: bool) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1

func _card(id: StringName, side: bool) -> TCGCardInstance:
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
	card.creature_state = Constants.CreatureState.AWAKE
	card.switch_stance(Constants.Stance.ATTACK)
	return card

func _ready() -> void:
	await get_tree().process_frame
	var litter := _card(&"tf_trashcat_litter", true)
	_ok("Litter starts with 3 HP and 4 attack actions", litter.current_hp == 3 and litter.get_effective_speed() == 4)
	var wolf := _card(&"tf_armored_wolf", true)
	_ok("Wolf attack damage is 4", wolf.get_effective_attack() == 4)
	wolf.switch_stance(Constants.Stance.DEFENSE)
	_ok("Wolf defense damage is 2", wolf.get_effective_attack() == 2)
	_ok("Mama starts with 5 HP", _card(&"tf_mama_trash_cat", true).current_hp == 5)
	var vengeance_text: String = CardDatabase.get_card(&"tf_mama_trash_cat").passive_ability.description
	_ok("Vengeance tooltip describes permanent damage, not speed", vengeance_text.contains("+1 DMG permanently") and not vengeance_text.contains("SPD"))
	var possum := _card(&"tf_rotborn_possum", true)
	_ok("Possum starts with 3 HP", possum.current_hp == 3)
	_ok("Possum bite is physical and deals 3", possum.get_active_element() == Constants.ElementType.PHYSICAL and possum.get_effective_attack() == 3)
	_ok("Possum attack has guaranteed poison rider", possum.find_active_ability_with_keyword(&"POISON_BLADES").get_keyword_pct(100) == 100)
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	# Use durable unshielded targets so the hit cannot enter death-resolution paths.
	for id: StringName in [&"tf_mama_trash_cat", &"sl_giant_skeleton", &"tf_rotborn_possum"]:
		var target := _card(id, false)
		target.max_hp = 100
		target.current_hp = 100
		target.current_shield = 0
		mm._resolve_attack(possum, target)
		_ok("%s takes physical bite damage" % id, target.current_hp == 97)
		var expected_pips: int = 0 if id == &"sl_giant_skeleton" else 1
		_ok("%s poison immunity/rider preserved" % id, target.element_stacks.get(Constants.ElementType.POISON, 0) == expected_pips)
	possum.switch_stance(Constants.Stance.DEFENSE)
	_ok("Possum has two defensive shield", possum.get_effective_shield() == 2)
	_ok("Poison rider is attack-stance only", not possum.has_keyword(&"POISON_BLADES"))
	_ok("Possum retains defensive dodge", is_equal_approx(possum.get_dodge_chance(), 0.3))
	_ok("Possum retains Rotborn", possum.has_keyword(&"ROTBORN"))
	# Check defensive resistance through committed damage, with shields removed.
	litter.switch_stance(Constants.Stance.DEFENSE)
	litter.max_hp = 100
	litter.current_hp = 100
	litter.current_shield = 0
	var hitter := _card(&"tf_mama_trash_cat", false)
	mm._resolve_attack(hitter, litter)
	_ok("Ranged resistance does not reduce a 2-damage melee hit", litter.current_hp == 98)
	hitter.current_attack = 4
	mm._resolve_attack(hitter, litter)
	_ok("Ranged resistance does not reduce a 4-damage melee hit", litter.current_hp == 94)
	_ok("33% ranged resistance rounds four damage to three", litter.resolve_incoming_damage(Constants.ElementType.PHYSICAL, 4, false, Constants.AttackType.RANGED)["damage"] == 3)
	_ok("Ranged resistance does not reduce spell damage", litter.resolve_incoming_damage(Constants.ElementType.PHYSICAL, 4, false, Constants.AttackType.SPELL)["damage"] == 4)
	litter.switch_stance(Constants.Stance.ATTACK)
	_ok("Ranged resistance is defense-stance only", litter.resolve_incoming_damage(Constants.ElementType.PHYSICAL, 4, false, Constants.AttackType.RANGED)["damage"] == 4)
	# Production death handling must grant the authored permanent amount immediately.
	var mama := _card(&"tf_mama_trash_cat", true)
	mm.board_state.place_creature(mama, Constants.BoardRow.FRONT, 0, true)
	var original_speed: int = mama.get_effective_speed()
	for slot: int in [1, 2]:
		var ally := _card(&"tf_rotborn_possum", true)
		mm.board_state.place_creature(ally, Constants.BoardRow.FRONT, slot, true)
		ally.current_hp = 0
		mm._handle_creature_death(ally)
	_ok("Two allied deaths immediately grant two damage", mama.get_effective_attack() == 4)
	_ok("Vengeance does not increase speed", mama.get_effective_speed() == original_speed)
	mama.reset_turn_flags()
	mama.prepare_for_combat()
	_ok("Vengeance persists across turns", mama.get_effective_attack() == 4)
	var enemy := _card(&"tf_rotborn_possum", false)
	mm.board_state.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	enemy.current_hp = 0
	mm._handle_creature_death(enemy)
	_ok("Enemy death grants no vengeance", mama.get_effective_attack() == 4)
	mama.current_hp = 0
	mm._handle_creature_death(mama)
	_ok("Own death grants no vengeance and preserves permanent bonus", mama.bonus_attack == 2)
	mama.current_hp = mama.max_hp
	mama.clear_combat_status()
	_ok("Resurrection cleanup preserves vengeance", mama.get_effective_attack() == 4)
	mama.dispel_to_spawn_state()
	_ok("Dispel removes vengeance", mama.get_effective_attack() == 2)
	mm.free()
	print("RESULT: %s" % ["PASS" if failures == 0 else "FAIL"])
	get_tree().quit(0 if failures == 0 else 1)
