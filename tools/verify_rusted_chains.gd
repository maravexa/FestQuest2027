extends Node

func _ready() -> void:
	await get_tree().process_frame
	var failures: int = 0
	var definition := CardDefinition.new()
	definition.hp = 10
	definition.defense = 2
	var target := TCGCardInstance.create_from_definition(definition, false)
	target.creature_state = Constants.CreatureState.AWAKE
	var board := TCGBoardState.new()
	board.place_creature(target, Constants.BoardRow.FRONT, 0, false)
	var chains: CardDefinition = CardDatabase.get_card(&"tf_special_rusted_chains")
	var preview := SpecialResolver.get_special_preview(chains, target, board, true)
	if preview.size() != 1 or preview[0].amount != 1 or preview[0].element != Constants.ElementType.PHYSICAL:
		failures += 1
	var before: int = target.current_shield
	var result := SpecialResolver.resolve_special(TCGCardInstance.create_from_definition(chains, true), target, board, true)
	if target.current_shield != before - 1 or target.current_hp != 10 or target.lost_turn_count != 2 or result.total_damage != 1:
		failures += 1
	target.current_shield = 0
	SpecialResolver.resolve_special(TCGCardInstance.create_from_definition(chains, true), target, board, true)
	if target.current_hp != 9 or target.lost_turn_count != 4:
		failures += 1
	print("Rusted Chains: Physical damage, shield absorption, HP damage, stacked two-turn stun, preview: ", failures, " failures")
	get_tree().quit(1 if failures else 0)
