extends Node
var failures: int = 0
var counter_results: Array[Dictionary] = []
var attack_count: int = 0

func check(label: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok: failures += 1

func creature(side: bool, damage: int, parry: bool = false) -> TCGCardInstance:
	var d := CardDefinition.new()
	d.hp = 20
	d.attack = damage
	d.defense = 0
	d.defense_ability = CardAbility.new()
	if parry:
		d.defense_ability.keyword = &"PARRY"
		d.defense_ability.keyword_value = 100
	var c := TCGCardInstance.create_from_definition(d, side)
	c.creature_state = Constants.CreatureState.AWAKE
	c.switch_stance(Constants.Stance.DEFENSE)
	return c

func match_for(a: TCGCardInstance, b: TCGCardInstance) -> TCGMatchManager:
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	mm.board_state.place_creature(a, Constants.BoardRow.FRONT, 0, true)
	mm.board_state.place_creature(b, Constants.BoardRow.FRONT, 0, false)
	counter_results.clear()
	attack_count = 0
	mm.attack_resolved.connect(func(_a: TCGCardInstance, _b: TCGCardInstance, result: Dictionary) -> void:
		attack_count += 1
		if result.get("counterattack", false): counter_results.append(result))
	return mm

func _ready() -> void:
	await get_tree().process_frame
	var a := creature(true, 1, true)
	var b := creature(false, 6, true)
	a.definition.passive_ability = CardAbility.new()
	a.definition.passive_ability.keyword = &"RESIST_MELEE"
	a.definition.passive_ability.keyword_value = 50
	b.definition.defense_ability.element = Constants.ElementType.STORM
	b.definition.defense_ability.elemental_chance = 100
	b.definition.defense_ability.use_proc_standard = false
	a.current_shield = 2
	var mm := match_for(a, b)
	var preview := mm.preview_attack(a, b)
	check("Counter preview applies resistance and keeps its authored element", preview.return_damage == 3 and preview.return_element == Constants.ElementType.STORM)
	var turns: int = a.combat_turns_remaining + b.combat_turns_remaining
	mm._resolve_attack(a, b)
	check("Counter uses resistance, then shields, then HP", a.current_shield == 0 and a.current_hp == 19)
	check("Counter applies normal elemental on-hit effects", a.element_stacks.get(Constants.ElementType.STORM, 0) == 1)
	check("Two parriers cannot recursively counter each other", counter_results.size() == 1 and attack_count == 2 and b.current_hp == 19)
	check("Counter spends no combat action", a.combat_turns_remaining + b.combat_turns_remaining == turns)
	mm.free()

	a = creature(true, 1)
	b = creature(false, 6, true)
	a.apply_dodge_buff(0.75, 2, "test", "test")
	mm = match_for(a, b)
	preview = mm.preview_attack(a, b)
	check("Counter preview includes dodge chance", preview.return_damage_chance == 25)
	for candidate: int in range(100):
		mm.board_state.match_rng.seed = candidate
		if mm.board_state.match_rng.randf() < 0.75:
			mm.board_state.match_rng.seed = candidate
			break
	mm._resolve_attack(a, b)
	check("Normal dodge can evade a counterattack", a.current_hp == 20 and counter_results.size() == 1 and counter_results[0].get("dodged", false))
	mm.free()

	a = creature(true, 1)
	b = creature(false, 6, true)
	a.definition.passive_ability = CardAbility.new()
	a.definition.passive_ability.keyword = &"FIRE_IMMUNE"
	b.definition.defense_ability.element = Constants.ElementType.FIRE
	mm = match_for(a, b)
	check("Counter preview respects immunity", mm.preview_attack(a, b).return_damage == 0)
	mm._resolve_attack(a, b)
	check("Counter commit respects immunity", a.current_hp == 20)
	mm.free()

	a = creature(true, 20)
	b = creature(false, 6, true)
	mm = match_for(a, b)
	check("Lethal hit preview has no Parry counter", mm.preview_attack(a, b).return_damage == 0)
	mm._resolve_attack(a, b)
	check("Dead parriers do not counterattack", counter_results.is_empty() and a.current_hp == 20)
	mm.free()

	a = creature(true, 1)
	b = creature(false, 6, true)
	a.definition.living_type = Constants.LivingType.UNDEAD
	b.definition.passive_ability = CardAbility.new()
	b.definition.passive_ability.keyword = &"UNDEAD_BANE"
	b.definition.passive_ability.keyword_value = 50
	mm = match_for(a, b)
	check("Counter preview applies offensive modifiers", mm.preview_attack(a, b).return_damage == 9)
	mm._resolve_attack(a, b)
	check("Counter commit applies offensive modifiers", a.current_hp == 11)
	mm.free()

	a = creature(true, 1)
	b = creature(false, 6, true)
	a.current_hp = 2
	mm = match_for(a, b)
	mm._resolve_attack(a, b)
	check("Counter kills use the normal death path", not a.is_alive() and mm.board_state.find_card_position(a).is_empty() and counter_results.size() == 1 and counter_results[0].get("killed", false))
	mm.free()

	var initiate: CardDefinition = CardDatabase.get_card(&"s26_ra_redfang_initiate")
	check("Initiate has 50% melee resist and 50% Parry", initiate.passive_ability.keyword_value == 50 and initiate.defense_ability.keyword_value == 50)
	var corsair: CardDefinition = CardDatabase.get_card(&"s26_ra_redfang_corsair")
	check("Corsair has 50% melee resist and 100% Parry", corsair.passive_ability.keyword_value == 50 and corsair.defense_ability.keyword_value == 100)
	check("Initiate has 3 HP", CardDatabase.get_card(&"s26_ra_redfang_initiate").hp == 3)
	check("Boarding Lancer has 2 HP", CardDatabase.get_card(&"s26_ra_boarding_lancer").hp == 2)
	check("Corsair's Weeping Slash and brace match the current nerf", corsair.attack == 2 and corsair.attack_ability.damage_modifier == 3 and corsair.defense_ability.shield_modifier == 2)
	var redfang_lancer: CardDefinition = CardDatabase.get_card(&"s26_ra_redfang_lancer")
	check("Redfang Lancer braces for 2 shield", redfang_lancer.defense_ability.shield_modifier == 2)
	print("Parry counterattack verification: ", failures, " failures")
	get_tree().quit(1 if failures else 0)
