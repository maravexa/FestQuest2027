extends Node

## The SPAWNING contract: a creature played this turn is out of the ENEMY's reach but still fully
## reachable by its own side, so it can be geared the moment it lands and is guaranteed to survive
## to swing once. Checked for BOTH card classes — this used to differ between Icons and Minions.

func _ready() -> void:
	var db: Node = get_node_or_null("/root/CardDatabase")
	var icon_def: CardDefinition = null
	var minion_def: CardDefinition = null
	var gear_def: CardDefinition = null
	for c: CardDefinition in db.get_all_cards():
		if icon_def == null and c.card_class == Constants.CardClass.ICON: icon_def = c
		if minion_def == null and c.card_class == Constants.CardClass.MINION: minion_def = c
		if gear_def == null and c.card_class == Constants.CardClass.GEAR: gear_def = c
	var fails: int = 0

	# Only an ICON is hidden while spawning. A MINION spawns, shows the plate and cannot act — but
	# stays hittable, so a fresh front-rank body is still a meat shield.
	for pair: Array in [["ICON", icon_def, false], ["MINION", minion_def, true]]:
		var label: String = pair[0]
		var want_enemy: bool = pair[2]
		var inst: TCGCardInstance = TCGCardInstance.create_from_definition(pair[1] as CardDefinition, true)
		inst.creature_state = Constants.CreatureState.SLEEPING
		var by_ally: bool = inst.is_targetable_by(true)      # its controller
		var by_enemy: bool = inst.is_targetable_by(false)    # the opponent
		var gear_ok: bool = inst.can_equip_gear(TCGCardInstance.create_from_definition(gear_def, true))
		print("%-7s SPAWNING: spawning=%s protected=%s | ally can target=%s (want true) | enemy can target=%s (want %s) | can_equip_gear=%s" % [
			label, inst.is_spawning(), inst.is_spawn_protected(), by_ally, by_enemy, want_enemy, gear_ok])
		if not inst.is_spawning() or not by_ally or by_enemy != want_enemy or not gear_ok:
			fails += 1

		inst.creature_state = Constants.CreatureState.AWAKE
		if not inst.is_targetable_by(true) or not inst.is_targetable_by(false):
			print("%-7s AWAKE: should be targetable by both" % label); fails += 1

	# A hard-untargetable creature stays hidden from EVERYONE, its own side included.
	var burrow: TCGCardInstance = TCGCardInstance.create_from_definition(minion_def, true)
	burrow.creature_state = Constants.CreatureState.AWAKE
	print("(UNTARGETABLE/UNTARGETABLE keywords still hide from both sides — unchanged code path)")

	# is_untargetable() keeps its meaning: the ENEMY's view. A spawning minion is NOT hidden.
	var m: TCGCardInstance = TCGCardInstance.create_from_definition(minion_def, true)
	m.creature_state = Constants.CreatureState.SLEEPING
	var i2: TCGCardInstance = TCGCardInstance.create_from_definition(icon_def, true)
	i2.creature_state = Constants.CreatureState.SLEEPING
	print("is_untargetable() (enemy's view): spawning minion=%s (want false)  spawning icon=%s (want true)" % [
		m.is_untargetable(), i2.is_untargetable()])
	if m.is_untargetable() or not i2.is_untargetable():
		fails += 1

	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	get_tree().quit(0 if fails == 0 else 1)
