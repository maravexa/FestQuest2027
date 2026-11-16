## Side-explicit validation shared by local and remote hand actions.
## Returns a candidate without mutating state; the manager owns commit and event order.
extends RefCounted

static func _hand_card(board: TCGBoardState, side: bool, index: int,
		points: int, classes: Array) -> TCGCardInstance:
	if board == null:
		return null
	var hand: Array[TCGCardInstance] = board.get_hand(side)
	if index < 0 or index >= hand.size():
		return null
	var card: TCGCardInstance = hand[index]
	if card == null or card.definition == null or card.definition.card_class not in classes:
		return null
	return card if board.spawn_cost_for(card, side) <= points else null


static func spawn(board: TCGBoardState, side: bool, index: int, points: int) -> Dictionary:
	var card: TCGCardInstance = _hand_card(board, side, index, points,
		[Constants.CardClass.ICON, Constants.CardClass.MINION])
	if card == null:
		return {}
	return {"card": card, "row": Constants.BoardRow.BACK
		if card.definition.card_class == Constants.CardClass.ICON else Constants.BoardRow.FRONT}


static func equip(board: TCGBoardState, side: bool, index: int, points: int,
		target: TCGCardInstance) -> TCGCardInstance:
	var card: TCGCardInstance = _hand_card(board, side, index, points, [Constants.CardClass.GEAR])
	if card == null or target == null:
		return null
	var position: Dictionary = board.find_card_position(target)
	if position.is_empty() or not target.is_targetable_by(side):
		return null
	# Health Poison is the authored exception allowing gear on an opposing creature.
	if bool(position["is_player"]) != side and not PotionEffect.is_offensive_poison(card.definition):
		return null
	return card


static func special(board: TCGBoardState, side: bool, index: int, points: int,
		target: TCGCardInstance, auxiliary: Variant) -> TCGCardInstance:
	var card: TCGCardInstance = _hand_card(board, side, index, points, [Constants.CardClass.SPECIAL])
	if card == null or (target != null and not target.can_be_targeted_by(side)):
		return null
	if board.side_is_protected(side) and SpecialResolver.outgoing_damage_special(card.definition):
		return null
	var target_type: int = SpecialResolver.get_target_type(card.definition)
	if SpecialResolver.targets_enemy_face(target_type) and board.side_is_protected(not side):
		return null
	var footprint := card.definition.get_special_ability()
	if footprint != null and footprint.damage_pattern == 2 and auxiliary != null and (not auxiliary is Dictionary or typeof(auxiliary.get("direction")) != TYPE_INT or int(auxiliary.direction) not in [-1, 1]):
		return null
	# An explicit Regrowth identity is a strict choice, not a hint. Validate it before the resolver
	# removes/spends the Special; null remains the legacy AI/older-peer fallback.
	if card.definition.id == &"tf_special_regrowth" and auxiliary != null:
		if not auxiliary is TCGCardInstance:
			return null
		var regrowth: TCGCardInstance = auxiliary as TCGCardInstance
		if regrowth.definition == null or not board.get_graveyard(side).has(regrowth):
			return null
		var cc: Constants.CardClass = regrowth.definition.card_class
		if cc != Constants.CardClass.ICON and cc != Constants.CardClass.MINION:
			return null
		var row: Constants.BoardRow = Constants.BoardRow.BACK \
			if cc == Constants.CardClass.ICON else Constants.BoardRow.FRONT
		if board.get_first_empty_slot(side, row) < 0:
			return null
	# Graveyard choices have no live targeting restriction; board auxiliary targets do.
	var aux: TCGCardInstance = auxiliary if auxiliary is TCGCardInstance else null
	if aux != null and not board.find_card_position(aux).is_empty() and not aux.is_targetable_by(side):
		return null
	return card
