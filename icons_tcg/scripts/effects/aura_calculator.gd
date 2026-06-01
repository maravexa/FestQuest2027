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

		# INSPIRE / INSPIRATION — all friendly creatures get +1 shield
		# Card data uses &"INSPIRE"; check both for compatibility.
		if ally.has_keyword(&"INSPIRATION") or ally.has_keyword(&"INSPIRE"):
			bonuses["shield"] += 1

		# RALLY — friendly front-row MINIONS get +1 damage
		if ally.has_keyword(&"RALLY"):
			if creature.definition.card_class == Constants.CardClass.MINION:
				if _is_in_front_row(creature, board_state, is_player):
					bonuses["damage"] += 1

	# COMPANION — the creature with COMPANION gets +2 damage when its partner is on the board.
	# Check if THIS creature has COMPANION, then look for its partner among allies.
	if creature.has_keyword(&"COMPANION"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if _is_companion_target(creature, ally):
				bonuses["damage"] += 2
				break  # only one partner needed

	# PACK_LEADER (Beastmaster) — self-buff: +2 damage per OTHER friendly companion creature.
	# A "companion creature" is any creature whose class ability carries COMPANION, so new
	# companion cards are counted automatically without hardcoding specific card IDs.
	if creature.has_keyword(&"PACK_LEADER"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive() and _is_companion_creature(ally):
				bonuses["damage"] += 2

	# FORMATION — self-referential: +1 shield per adjacent ally, max +2
	if creature.has_keyword(&"FORMATION"):
		var adjacent_count: int = _count_adjacent(creature, board_state, is_player)
		bonuses["shield"] += adjacent_count

	# MAGIC_CIRCLE — self-buff: +2 damage per OTHER friendly ICON on the board (excludes self)
	if creature.has_keyword(&"MAGIC_CIRCLE"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive() and ally.definition.card_class == Constants.CardClass.ICON:
				bonuses["damage"] += 2

	# ENERGY_SIPHON — self-buff: +1 damage per friendly creature on the board (excluding self)
	if creature.has_keyword(&"ENERGY_SIPHON"):
		for ally: TCGCardInstance in allies:
			if ally.is_alive() and ally != creature:
				bonuses["damage"] += 1

	# COMMAND — self-buff: +1 damage per friendly MINION on the board (including self if MINION).
	# COMMAND lives on the attack_ability, so its damage bonus only applies while the
	# commander is in ATTACK stance — mirroring how attack_ability.damage_modifier is gated.
	# Other damage auras (VALOR, RALLY, COMPANION, etc.) are intentionally stance-agnostic.
	if creature.has_keyword(&"COMMAND") and creature.stance == Constants.Stance.ATTACK:
		for ally: TCGCardInstance in allies:
			if ally.is_alive() and ally.definition.card_class == Constants.CardClass.MINION:
				bonuses["damage"] += 1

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
		if ally.has_keyword(&"INSPIRATION") or ally.has_keyword(&"INSPIRE"):
			descriptions.append("INSPIRE: +1 SHD from %s" % ally.definition.card_name)
		if ally.has_keyword(&"RALLY") and creature.definition.card_class == Constants.CardClass.MINION and _is_in_front_row(creature, board_state, is_player):
			descriptions.append("RALLY: +1 DMG from %s" % ally.definition.card_name)
	# (COMPANION is checked on creature itself below, not on allies)

	if creature.has_keyword(&"COMPANION"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if _is_companion_target(creature, ally):
				descriptions.append("COMPANION: +2 DMG (partner %s is present)" % ally.definition.card_name)
				break

	if creature.has_keyword(&"PACK_LEADER"):
		var companion_count: int = 0
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive() and _is_companion_creature(ally):
				companion_count += 1
		if companion_count > 0:
			descriptions.append("PACK LEADER: +%d DMG from %d companion creatures" % [companion_count * 2, companion_count])

	if creature.has_keyword(&"FORMATION"):
		var adj: int = _count_adjacent(creature, board_state, is_player)
		if adj > 0:
			descriptions.append("FORMATION: +%d SHD from %d adjacent allies" % [adj, adj])

	if creature.has_keyword(&"MAGIC_CIRCLE"):
		var icon_count: int = 0
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive() and ally.definition.card_class == Constants.CardClass.ICON:
				icon_count += 1
		if icon_count > 0:
			descriptions.append("MAGIC_CIRCLE: +%d DMG from %d friendly ICONs" % [icon_count * 2, icon_count])

	if creature.has_keyword(&"ENERGY_SIPHON"):
		var ally_count: int = 0
		for ally: TCGCardInstance in allies:
			if ally.is_alive() and ally != creature:
				ally_count += 1
		if ally_count > 0:
			descriptions.append("ENERGY_SIPHON: +%d DMG from %d friendly creatures" % [ally_count, ally_count])

	if creature.has_keyword(&"COMMAND") and creature.stance == Constants.Stance.ATTACK:
		var minion_count: int = 0
		for ally: TCGCardInstance in allies:
			if ally.is_alive() and ally.definition.card_class == Constants.CardClass.MINION:
				minion_count += 1
		if minion_count > 0:
			descriptions.append("COMMAND: +%d DMG from %d friendly MINIONs" % [minion_count, minion_count])

	return descriptions

# ---------------------------------------------------------------------------
# Placement helpers
# ---------------------------------------------------------------------------

## True if a creature carries an adjacency-based aura (FORMATION) and therefore
## benefits from being placed next to allies. The AI uses this to decide between
## clustering (return true) and spacing out (return false) on spawn.
static func wants_adjacent_placement(card: TCGCardInstance) -> bool:
	return card.has_keyword(&"FORMATION")

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

static func _is_in_front_row(creature: TCGCardInstance, board_state: TCGBoardState, _is_player: bool) -> bool:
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

## Directional companion check: companion_creature HAS the COMPANION keyword;
## potential_partner is the card whose presence on the board activates the bonus.
## The partner does NOT need COMPANION — only the creature receiving the buff does.
## Partner IDs are read from companion_creature.definition.companion_partner_ids,
## making COMPANION fully data-driven and moddable.
static func _is_companion_target(companion_creature: TCGCardInstance, potential_partner: TCGCardInstance) -> bool:
	return potential_partner.definition.id in companion_creature.definition.companion_partner_ids

## True if a creature is a "companion creature" — i.e. its class ability carries the
## COMPANION keyword. Used by PACK_LEADER (Beastmaster) to dynamically count companions
## (Lucy Furr, Stormy Darkcloud, Luna Starpaw, Appa Goldfang, …) without hardcoding IDs,
## so future companion cards are picked up automatically.
static func _is_companion_creature(creature: TCGCardInstance) -> bool:
	var class_ability: CardAbility = creature.definition.class_ability
	return class_ability != null and class_ability.keyword == &"COMPANION"
