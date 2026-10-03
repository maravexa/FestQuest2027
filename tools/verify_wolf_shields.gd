extends Node

var failures: int = 0

func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		failures += 1

func make_card(id: StringName, side: bool) -> TCGCardInstance:
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
	card.creature_state = Constants.CreatureState.AWAKE
	card.switch_stance(Constants.Stance.ATTACK)
	return card

func _ready() -> void:
	await get_tree().process_frame
	var definition := CardDefinition.new()
	definition.hp = 10
	definition.defense = 5
	definition.defense_ability = CardAbility.new()
	definition.defense_ability.shield_modifier = -4
	var shielded := TCGCardInstance.create_from_definition(definition, true)
	shielded.switch_stance(Constants.Stance.ATTACK)
	shielded.current_shield = 2
	shielded.switch_stance(Constants.Stance.DEFENSE)
	check("smaller stance rounds partial shield to one", shielded.current_shield == 1)
	shielded.take_damage(1)
	shielded.regenerate_shields(1)
	shielded.switch_stance(Constants.Stance.ATTACK)
	check("damage then regeneration invalidates old ratio even at same displayed value", shielded.current_shield == 5)
	shielded.current_shield = 2
	shielded.switch_stance(Constants.Stance.DEFENSE)
	shielded.regenerate_shields(1)
	shielded.switch_stance(Constants.Stance.ATTACK)
	check("recharge at rounded visible cap establishes full shield", shielded.current_shield == 5)
	definition.defense_ability.shield_modifier = 2
	shielded.current_shield = 2
	for i in range(10):
		shielded.switch_stance(Constants.Stance.DEFENSE)
		shielded.switch_stance(Constants.Stance.ATTACK)
	check("stance flips alone cannot ratchet shield upward", shielded.current_shield == 2)
	shielded.current_shield = 0
	shielded.switch_stance(Constants.Stance.DEFENSE)
	check("stance flip alone cannot refill empty shields", shielded.current_shield == 0)
	shielded.regenerate_shields(7)
	shielded.switch_stance(Constants.Stance.ATTACK)
	check("fully regenerated defense shield stays full in attack stance", shielded.current_shield == 5)
	shielded.switch_stance(Constants.Stance.DEFENSE)
	shielded.take_damage(7)
	shielded.reset_shields()
	shielded.switch_stance(Constants.Stance.ATTACK)
	check("full shield reset also invalidates ratio", shielded.current_shield == 5)

	var wolf := make_card(&"tf_armored_wolf", true)
	check("Wolf replaces Bloodlust with authored +2 kill overshield", not wolf.has_keyword(&"BLOODLUST") and wolf.has_keyword(&"OVERSHIELD_ON_KILL") and wolf.get_keyword_count(&"OVERSHIELD_ON_KILL") == 2)
	var codec_copy := CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(wolf.definition.passive_ability))
	check("Scraphunter magnitude survives editor JSON", codec_copy.keyword == &"OVERSHIELD_ON_KILL" and codec_copy.keyword_value == 2)
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	mm.board_state.place_creature(wolf, Constants.BoardRow.FRONT, 0, true)
	var damage_before: int = wolf.get_effective_attack()
	for slot in range(2):
		var victim := make_card(&"gg_line_cook", false)
		victim.current_hp = 1
		victim.current_shield = 0
		mm.board_state.place_creature(victim, Constants.BoardRow.FRONT, slot, false)
		mm._resolve_attack(wolf, victim)
		check("own kill grants exactly two overshield (%d)" % slot, wolf.overshield == (slot + 1) * 2)
	check("kills no longer increase Wolf damage", wolf.get_effective_attack() == damage_before)
	var unrelated := make_card(&"gg_line_cook", false)
	mm.board_state.place_creature(unrelated, Constants.BoardRow.FRONT, 2, false)
	unrelated.current_hp = 0
	mm._handle_creature_death(unrelated)
	check("uncredited death grants no Scraphunter reward", wolf.overshield == 4)
	wolf.take_damage(4)
	wolf.regenerate_shields(100)
	check("spent kill overshield does not regenerate", wolf.overshield == 0 and wolf.current_shield == wolf.get_effective_shield())
	# Splash kills are credited to the attacking carrier, not to every on-board Wolf.
	wolf.definition = wolf.definition.duplicate(true)
	wolf.definition.attack_ability.keyword = &"SPLASH"
	wolf.definition.attack_ability.keyword_value = 50
	wolf.invalidate_printed_keywords()
	var primary := make_card(&"gg_line_cook", false)
	primary.current_hp = 20
	primary.current_shield = 0
	mm.board_state.place_creature(primary, Constants.BoardRow.FRONT, 2, false)
	for slot in [1, 3]:
		var adjacent := make_card(&"gg_line_cook", false)
		adjacent.current_hp = 1
		adjacent.current_shield = 0
		mm.board_state.place_creature(adjacent, Constants.BoardRow.FRONT, slot, false)
	mm._resolve_attack(wolf, primary)
	check("two splash kills grant four overshield", wolf.overshield == 4)
	check("primary surviving hit grants no extra reward", primary.is_alive())
	wolf.definition.attack_ability.keyword = &"MOMENTUM"
	wolf.invalidate_printed_keywords()
	primary.current_hp = 1
	primary.current_shield = 0
	for slot in [3, 4]:
		var chained := make_card(&"gg_line_cook", false)
		chained.current_hp = 1
		chained.current_shield = 0
		mm.board_state.place_creature(chained, Constants.BoardRow.FRONT, slot, false)
	var rewards: Array[int] = []
	mm.overshield_on_kill_triggered.connect(func(_card: TCGCardInstance, amount: int): rewards.append(amount))
	mm._resolve_attack(wolf, primary)
	check("primary plus two momentum kills each grant two overshield", wolf.overshield == 10)
	check("kill reward events carry each authored amount", rewards == [2, 2, 2])
	mm.free()
	print("Wolf/shield failures: %d" % failures)
	get_tree().quit(1 if failures else 0)
