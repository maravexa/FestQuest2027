extends Node

## Does a second stun ADD to the first, or replace it?

func _ready() -> void:
	var db: Node = get_node_or_null("/root/CardDatabase")
	var def: CardDefinition = null
	for c: CardDefinition in db.get_all_cards():
		if c.card_class == Constants.CardClass.MINION:
			def = c
			break
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(def, true)
	inst.creature_state = Constants.CreatureState.AWAKE
	print("effective speed=%d" % inst.get_effective_speed())

	inst.apply_stun("Lullaby", "special", 3)
	print("after 3-turn stun : lost_turns=%d stunned=%s effective_speed=%d" % [
		inst.lost_turn_count, inst.is_stunned, inst.get_effective_speed()])

	inst.apply_stun("Rusted Chains", "special", 2)
	print("after +2-turn stun: lost_turns=%d stunned=%s effective_speed=%d  -> %s" % [
		inst.lost_turn_count, inst.is_stunned, inst.get_effective_speed(),
		"APPENDS" if inst.lost_turn_count == 5 else "OVERRIDES (got %d, want 5)" % inst.lost_turn_count])

	# And the AoE/proc path, which passes no turns argument at all.
	var i2: TCGCardInstance = TCGCardInstance.create_from_definition(def, true)
	i2.creature_state = Constants.CreatureState.AWAKE
	i2.apply_stun("proc", "element")
	i2.apply_stun("proc", "element")
	i2.apply_stun("proc", "element")
	print("three default (1-turn) stuns: lost_turns=%d -> %s" % [
		i2.lost_turn_count, "APPENDS" if i2.lost_turn_count == 3 else "OVERRIDES"])
	get_tree().quit()
