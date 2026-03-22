## AuraCalculator — static utility for computing aura bonuses and descriptions.
## Auras are stateless: they recalculate from board state every refresh.
## No tracking of who applied what — just check current board state.
class_name AuraCalculator

## Returns total aura stat bonuses for a creature from all friendly sources on the board.
## Returned dict: {damage: int, shield: int, speed: int}
static func get_aura_bonuses(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Dictionary:
	var bonuses: Dictionary = {"damage": 0, "shield": 0, "speed": 0}
	var allies: Array[TCGCardInstance] = board_state.get_all_creatures(is_player)

	for ally: TCGCardInstance in allies:
		if ally == creature:
			continue

		# VALOR — all friendly creatures get +1 damage
		if ally.has_keyword(&"VALOR"):
			bonuses["damage"] += 1

		# INSPIRATION — all friendly creatures get +1 shield
		if ally.has_keyword(&"INSPIRATION"):
			bonuses["shield"] += 1

		# RALLY — friendly front-row MINIONS get +1 damage
		if ally.has_keyword(&"RALLY"):
			if creature.definition.card_class == Constants.CardClass.MINION:
				if _is_in_front_row(creature, board_state, is_player):
					bonuses["damage"] += 1

		# COMPANION — specific card pairs grant +2 damage
		if ally.has_keyword(&"COMPANION"):
			if _is_companion_pair(ally, creature):
				bonuses["damage"] += 2

	# FORMATION — self-referential: +1 shield per adjacent ally, max +2
	if creature.has_keyword(&"FORMATION"):
		var adjacent_count: int = _count_adjacent(creature, board_state, is_player)
		bonuses["shield"] += adjacent_count

	return bonuses

## Returns human-readable descriptions of active aura effects on a creature.
## Used by the card preview hover panel.
static func get_aura_descriptions(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Array[String]:
	var descriptions: Array[String] = []
	var allies: Array[TCGCardInstance] = board_state.get_all_creatures(is_player)

	for ally: TCGCardInstance in allies:
		if ally == creature:
			continue
		if ally.has_keyword(&"VALOR"):
			descriptions.append("VALOR: +1 DMG from %s" % ally.definition.card_name)
		if ally.has_keyword(&"INSPIRATION"):
			descriptions.append("INSPIRATION: +1 SHD from %s" % ally.definition.card_name)
		if ally.has_keyword(&"RALLY") and creature.definition.card_class == Constants.CardClass.MINION and _is_in_front_row(creature, board_state, is_player):
			descriptions.append("RALLY: +1 DMG from %s" % ally.definition.card_name)
		if ally.has_keyword(&"COMPANION") and _is_companion_pair(ally, creature):
			descriptions.append("COMPANION: +2 DMG from %s" % ally.definition.card_name)

	if creature.has_keyword(&"FORMATION"):
		var adj: int = _count_adjacent(creature, board_state, is_player)
		if adj > 0:
			descriptions.append("FORMATION: +%d SHD from %d adjacent allies" % [adj, adj])

	return descriptions

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

static func _is_in_front_row(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> bool:
	var pos: Dictionary = board_state.find_card_position(creature)
	if pos.is_empty():
		return false
	return pos["row"] == Constants.BoardRow.FRONT

static func _count_adjacent(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> int:
	var pos: Dictionary = board_state.find_card_position(creature)
	if pos.is_empty():
		return 0

	var row_array: Array
	if pos["row"] == Constants.BoardRow.FRONT:
		row_array = board_state.get_front_row(is_player)
	else:
		row_array = board_state.get_back_row(is_player)

	var slot: int = pos["slot"]
	var count: int = 0

	if slot > 0 and row_array[slot - 1] != null:
		count += 1
	if slot < row_array.size() - 1 and row_array[slot + 1] != null:
		count += 1

	return mini(count, 2)

## Companion pairings — source has COMPANION keyword and pairs with a specific partner.
## The pairing is bidirectional: Lucy Furr buffs Rachel, and vice versa.
static func _is_companion_pair(source: TCGCardInstance, target: TCGCardInstance) -> bool:
	var source_id: String = str(source.definition.id)
	var target_id: String = str(target.definition.id)

	# Defined pairs: {companion_card_id: partner_card_id}
	var companion_pairs: Dictionary = {
		"il_lucy_furr": "il_empress_rachel",
		"il_gem_and_zozo": "il_empress_rachel",
		"mg_stormy_dark_cloud": "mg_arch_mage_mara",
	}

	if companion_pairs.has(source_id) and companion_pairs[source_id] == target_id:
		return true
	if companion_pairs.has(target_id) and companion_pairs[target_id] == source_id:
		return true

	return false
