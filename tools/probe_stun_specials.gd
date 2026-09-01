extends Node

## Reproduces the reported bug through the REAL special-resolution path, not the apply_stun API:
## does a second stun special ADD to the first, or replace it?

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var db: Node = get_node_or_null("/root/CardDatabase")
	var board: TCGBoardState = TCGBoardState.new()
	var minion_def: CardDefinition = null
	for c: CardDefinition in db.get_all_cards():
		if c.card_class == Constants.CardClass.MINION:
			minion_def = c
			break
	# One enemy creature to stun, on the AI side.
	var victim: TCGCardInstance = TCGCardInstance.create_from_definition(minion_def, false)
	victim.creature_state = Constants.CreatureState.AWAKE
	board.place_creature(victim, Constants.BoardRow.FRONT, 1, false)

	for spec: Array in [["bc_special_lullaby", 3], ["bc_special_tangled_silks", 2],
			["bc_special_showstopper", 1], ["bc_special_showstopper", 1]]:
		var def: CardDefinition = db.get_card(StringName(spec[0]))
		if def == null:
			print("missing card %s" % spec[0]); continue
		var card: TCGCardInstance = TCGCardInstance.create_from_definition(def, true)
		var before: int = victim.lost_turn_count
		SpecialResolver.resolve_special(card, victim, board, true)
		print("%-28s claims +%d | lost_turns %d -> %d  %s" % [
			spec[0], spec[1], before, victim.lost_turn_count,
			"APPENDED" if victim.lost_turn_count == before + int(spec[1]) else "*** WRONG ***"])
	get_tree().quit()
