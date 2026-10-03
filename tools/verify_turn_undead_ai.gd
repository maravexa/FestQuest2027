extends Node
var failures: int = 0
func check(label: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok: failures += 1
func body(damage: int) -> TCGCardInstance:
	var d := CardDefinition.new()
	d.hp = 30
	d.attack = damage
	d.defense = 0
	d.attack_ability = CardAbility.new()
	var c := TCGCardInstance.create_from_definition(d, false)
	c.creature_state = Constants.CreatureState.AWAKE
	c.stance = Constants.Stance.ATTACK
	return c
func _ready() -> void:
	await get_tree().process_frame
	var board := TCGBoardState.new()
	var rachel := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"s26_ra_blood_empress_rachel"), true)
	rachel.creature_state = Constants.CreatureState.AWAKE
	var weak := body(1)
	var strong := body(12)
	board.place_creature(rachel, Constants.BoardRow.FRONT, 0, true)
	board.place_creature(weak, Constants.BoardRow.FRONT, 0, false)
	board.place_creature(strong, Constants.BoardRow.FRONT, 1, false)
	var ai := AIController.new()
	ai.setup(AIPersonality.new(), board)
	ai.current_mode = Constants.AIPersonalityMode.ALL_IN
	var targets: Array[TCGCardInstance] = [weak, strong]
	var pools: Array = [rachel.stance, rachel.current_shield, rachel.current_hp, strong.current_hp]
	seed(721)
	var next_random := randi()
	seed(721)
	var action: Dictionary = ai.decide_combat_action(rachel, targets)
	check("DEF conversion targets the dangerous attacker", action.get("target") == strong and action.get("stance") == Constants.Stance.DEFENSE)
	check("planning leaves pools and stance unchanged", pools == [rachel.stance, rachel.current_shield, rachel.current_hp, strong.current_hp])
	check("planning consumes no RNG", randi() == next_random)
	ai.features = AIFeatures.none()
	check("feature off preserves baseline", ai._turn_undead_action(rachel, targets).is_empty())
	ai.features = AIFeatures.all_on()
	var single: Array[TCGCardInstance] = [weak]
	check("low threat without healing does not justify conversion", ai._turn_undead_action(rachel, single).is_empty())
	board.get_hand(false).append(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"gg_special_soothing_broth"), false))
	check("enemy heal-all makes conversion valuable", not ai._turn_undead_action(rachel, single).is_empty())
	board.get_deck(false).append(board.get_hand(false).pop_back())
	check("healing forecast ignores draw location", not ai._turn_undead_action(rachel, single).is_empty())
	weak.current_hp = 1
	check("preserves a lethal attack", ai._turn_undead_action(rachel, single).is_empty())
	weak.current_hp = 30
	weak._living_type_overridden = true
	weak.current_living_type = Constants.LivingType.MECH
	check("does not try converting a mech", ai._turn_undead_action(rachel, single).is_empty())
	var mm := TCGMatchManager.new()
	mm.board_state = board
	rachel.switch_stance(action.stance)
	mm._resolve_attack(rachel, strong)
	check("chosen DEF attack actually converts", strong.is_undead())
	check("Rachel resists half the converted threat damage", int(mm.preview_attack(strong, rachel).damage) == 6)
	var converted: Array[TCGCardInstance] = [strong]
	check("does not convert an already Undead target", ai._turn_undead_action(rachel, converted).is_empty())
	var before: int = strong.current_hp
	SpecialResolver.resolve_special(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"gg_special_soothing_broth"), false), null, board, false)
	check("enemy heal-all damages its converted ally", strong.current_hp == before - 5)
	mm.free()
	print("RESULT: %s" % ["PASS" if failures == 0 else "FAIL"])
	get_tree().quit(0 if failures == 0 else 1)
