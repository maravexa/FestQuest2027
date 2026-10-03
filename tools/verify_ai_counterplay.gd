## godot --headless tools/verify_ai_counterplay.tscn -- --no-mods
extends Node

class ProbeMatch extends TCGMatchManager:
	var ended: bool = false
	func _execute_end_phase() -> void:
		ended = true

var failures: int = 0
var completed: bool = false

func _ok(label: String, condition: bool) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1

func _card(id: StringName, side: bool) -> TCGCardInstance:
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
	card.creature_state = Constants.CreatureState.AWAKE
	return card

func _ready() -> void:
	await get_tree().process_frame
	await _checks()
	_ok("checks completed", completed)
	print("RESULT: %s" % ["PASS" if failures == 0 else "FAIL"])
	get_tree().quit(0 if failures == 0 else 1)

func _checks() -> void:
	_ok("counterplay is enabled by all", AIFeatures.parse(PackedStringArray(["all"])).counterplay)
	_ok("counterplay remains independently switchable", not AIFeatures.parse(PackedStringArray(["aoe_combo", "aoe_threat", "mix"])).counterplay)
	var board := TCGBoardState.new()
	var cat := _card(&"tf_mama_trash_cat", false)
	cat.switch_stance(Constants.Stance.ATTACK)
	var guard := _card(&"il_royal_guard", true)
	guard.current_shield = 4
	var ai := AIController.new()
	ai.setup(AIPersonality.new(), board)
	ai.features = AIFeatures.parse(PackedStringArray(["counterplay"]))
	var targets: Array[TCGCardInstance] = [guard]
	_ok("declines severe HP loss for shield chip", ai.counterplay_target(cat, targets, guard) == null)
	cat.current_hp = 2
	_ok("declines lethal retaliation", ai.counterplay_target(cat, targets, guard) == null)
	var recruit := _card(&"il_legion_recruit", true)
	targets.append(recruit)
	_ok("chooses safe alternative", ai.counterplay_target(cat, targets, guard) == recruit)
	ai.features = AIFeatures.none()
	_ok("feature off preserves original target", ai.counterplay_target(cat, targets, guard) == guard)
	ai.features.counterplay = true
	guard.current_hp = 1
	guard.current_shield = 0
	_ok("accepts worthwhile mutual kill", ai.counterplay_target(cat, targets, guard) == guard)
	cat.current_attack = 20
	_ok("killing the parrier prevents its counterattack", AIEvaluator.acceptable_counter_trade(cat, guard, board))
	cat.current_attack = 2
	guard.switch_stance(Constants.Stance.ATTACK)
	guard.current_hp = 4
	_ok("stance-inactive Parry does not deter attack", ai.counterplay_target(cat, targets, guard) == guard)
	guard.switch_stance(Constants.Stance.DEFENSE)
	var ranged := _card(&"il_royal_captain_tony", false)
	ranged.switch_stance(Constants.Stance.ATTACK)
	_ok("ranged attacks ignore melee retaliation", AIEvaluator.acceptable_counter_trade(ranged, guard, board))

	var possum := _card(&"tf_rotborn_possum", false)
	var old_speed: int = possum.get_effective_speed()
	_ok("Fury Amulet equips", possum.equip_gear(_card(&"tf_fury_amulet", false)))
	_ok("Fury gives exactly one speed", possum.get_effective_speed() == old_speed + 1)
	_ok("Fury dodge stacks with innate dodge", is_equal_approx(possum.get_dodge_chance(), 0.6))
	possum.switch_stance(Constants.Stance.ATTACK)
	_ok("Fury dodge remains active in attack stance", is_equal_approx(possum.get_dodge_chance(), 0.3))
	guard.current_shield = 4
	var pools: Array = [possum.current_hp, possum.current_shield, guard.current_hp, guard.current_shield]
	seed(912)
	var expected_random: int = randi()
	seed(912)
	_ok("30% dodge still leaves this counter trade unsafe", not AIEvaluator.acceptable_counter_trade(possum, guard, board))
	_ok("preview consumes no RNG", randi() == expected_random)
	_ok("preview does not mutate pools", pools == [possum.current_hp, possum.current_shield, guard.current_hp, guard.current_shield])

	# Exercise the production loop: the first shield-buffered trade is safe, but the NEXT hit
	# would kill this wounded cat. Hold must stop the loop, not select a fallback or hit face.
	cat.current_hp = 2
	cat.current_shield = 3
	cat.prepare_for_combat()
	board.place_creature(cat, Constants.BoardRow.FRONT, 0, false)
	board.place_creature(guard, Constants.BoardRow.FRONT, 0, true)
	board.refresh_all_auras()
	guard.current_shield = 1
	cat.current_shield = 3
	var mm := ProbeMatch.new()
	mm.board_state = board
	mm.ai_controller = ai
	ai.current_mode = Constants.AIPersonalityMode.ALL_IN
	mm.ai_action_delay = 0.0
	var attackers: Array[TCGCardInstance] = [cat]
	await mm._run_ai_combat(attackers, false)
	_ok("hold reaches end phase", mm.ended)
	_ok("speed attacker survives instead of taking lethal second counter", cat.current_hp == 2)
	_ok("first safe swing actually landed", guard.current_shield == 0 and guard.current_hp == 3)
	_ok("hold braces", cat.stance == Constants.Stance.DEFENSE)
	_ok("hold never hits face", board.get_hp(true) == 100)
	mm.free()

	# A fresh Cat cannot safely attack unshielded, but can take one braced swing. Changing
	# from attack speed two to defense speed one must not leave a second action to spend.
	board = TCGBoardState.new()
	cat = _card(&"tf_mama_trash_cat", false)
	guard = _card(&"il_royal_guard", true)
	board.place_creature(cat, Constants.BoardRow.FRONT, 0, false)
	board.place_creature(guard, Constants.BoardRow.FRONT, 0, true)
	board.refresh_all_auras()
	cat.prepare_for_combat()
	ai.board_state = board
	mm = ProbeMatch.new()
	mm.board_state = board
	mm.ai_controller = ai
	mm.ai_action_delay = 0.0
	attackers = [cat]
	await mm._run_ai_combat(attackers, false)
	_ok("defensive fallback makes progress", guard.current_shield == 0)
	_ok("defensive fallback preserves HP", cat.current_hp == cat.max_hp - 1)
	_ok("defensive fallback reprices speed", cat.combat_turns_remaining == 0)
	_ok("defensive fallback keeps defense stance", cat.stance == Constants.Stance.DEFENSE)
	mm.free()
	completed = true
