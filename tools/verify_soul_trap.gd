## verify_soul_trap.gd — Soul Trap pays the killed creature's cost into usable SP immediately.
##
##     godot --headless --script tools/verify_soul_trap.gd
extends Node

var failures: int = 0

func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		failures += 1

func make_soul_trapper() -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.card_class = Constants.CardClass.ICON
	definition.hp = 10
	definition.attack = 4
	definition.passive_ability = CardAbility.new()
	definition.passive_ability.keyword = &"SOUL_TRAP"
	definition.keywords = [&"SOUL_TRAP"]
	var card := TCGCardInstance.create_from_definition(definition, true)
	card.stance = Constants.Stance.ATTACK
	card.creature_state = Constants.CreatureState.AWAKE
	return card

func make_victim(rarity: Constants.Rarity, card_class: Constants.CardClass) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.rarity = rarity
	definition.card_class = card_class
	definition.hp = 1
	var card := TCGCardInstance.create_from_definition(definition, false)
	card.stance = Constants.Stance.ATTACK
	card.creature_state = Constants.CreatureState.AWAKE
	return card

func _ready() -> void:
	await get_tree().process_frame
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	var payouts: Array[int] = []
	mm.soul_trap_triggered.connect(func(_attacker: TCGCardInstance, amount: int) -> void: payouts.append(amount))
	for spec: Dictionary in [
		{"label": "Common minion", "rarity": Constants.Rarity.COMMON, "class": Constants.CardClass.MINION, "cost": 1},
		{"label": "Odd minion", "rarity": Constants.Rarity.ODD, "class": Constants.CardClass.MINION, "cost": 2},
		{"label": "Icon", "rarity": Constants.Rarity.EXOTIC, "class": Constants.CardClass.ICON, "cost": 3},
	]:
		var victim := make_victim(spec["rarity"], spec["class"])
		check("%s has expected SP cost" % spec["label"], victim.get_spawn_cost() == spec["cost"])
		var before: int = mm.active_spawn_points
		mm._resolve_attack(make_soul_trapper(), victim)
		check("%s kill pays immediate SP" % spec["label"], mm.active_spawn_points == before + spec["cost"])
	check("Soul Trap emits every payout", payouts == [1, 2, 3])
	mm.free()
	get_tree().quit(1 if failures else 0)
