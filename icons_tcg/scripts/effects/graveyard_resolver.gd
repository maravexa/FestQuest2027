## GraveyardResolver — graveyard-sourced combat actions: GRAVE_ROB conjures
## (raise a minion from a graveyard onto the board) and RECYCLE / REUSE
## (return a gear/special card from a graveyard to hand), plus the
## eligibility checks the combat UI and AI use to gate those actions.
## Split out of SpecialResolver; resurrection placement itself is shared with
## the resurrection specials via SpecialResolver.resurrect_from_graveyard.
class_name GraveyardResolver
extends RefCounted


## Resolves a "graveyard attack" — a GRAVE_ROB creature (e.g. Conjurer Michael's Conjure Minion)
## spends a combat action to raise a minion from a chosen graveyard onto the caster's side as
## Undead. is_player is the side performing the conjure; source_is_player selects which graveyard
## to draw from (true = player's, false = opponent's). Either may be picked.
## chosen: the specific graveyard minion to raise (player picks via the conjure menu). When null
## (e.g. AI), a random eligible minion is raised instead.
## Returns the same result dict shape as SpecialResolver.resolve_special().
static func resolve_graveyard_attack(
	board_state: TCGBoardState,
	is_player: bool,
	source_is_player: bool,
	chosen: TCGCardInstance = null
) -> Dictionary:
	var results: Dictionary = {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "",
		"splash_pattern": [] as Array[Dictionary],
	}

	# Raise the chosen minion (or a random one if none was picked) from the selected graveyard
	# onto the caster's side as undead. Guarded so we never warn on an empty/minionless graveyard.
	if graveyard_has_conjurable_minion(board_state, source_is_player):
		SpecialResolver.resurrect_from_graveyard(source_is_player, is_player, true, board_state, results, true, true, chosen)
	else:
		results["special_effect"] = "no_target"

	return results


## Returns true if the side `is_player` can conjure — i.e. EITHER graveyard (player or opponent)
## holds at least one Minion to raise. Used by combat UI/AI to gate the action.
static func can_conjure_from_graveyard(board_state: TCGBoardState, _is_player: bool) -> bool:
	return (graveyard_has_conjurable_minion(board_state, true)
			or graveyard_has_conjurable_minion(board_state, false))


## Returns true if the graveyard on the given side holds at least one Minion to conjure.
static func graveyard_has_conjurable_minion(board_state: TCGBoardState, source_is_player: bool) -> bool:
	for card: TCGCardInstance in board_state.get_graveyard(source_is_player):
		if card.definition.card_class == Constants.CardClass.MINION:
			return true
	return false


## Returns true if the conjuring side has room to place a raised minion. Conjure Minion only
## raises Minion-class creatures, which belong in the FRONT (minion) row — so a full minion row
## means the conjure can't land and the action must gracefully abort rather than be wasted.
static func can_place_conjured_minion(board_state: TCGBoardState, dest_is_player: bool) -> bool:
	return board_state.get_first_empty_slot(dest_is_player, Constants.BoardRow.FRONT) >= 0


## Resolves a "graveyard recycle" — a RECYCLE / REUSE creature (e.g. Enchanter Luke's Recharge or a
## Recycler's class ability) spends a combat action to pull a card out of a chosen graveyard and
## return it to the recycler's HAND. Unlike GRAVE_ROB (which raises creatures onto the board), this
## restores a card to hand to be replayed. is_player is the side performing the recycle;
## source_is_player selects which graveyard to draw from (true = player's, false = opponent's).
## include_special: REUSE pulls GEAR or SPECIAL; plain RECYCLE pulls GEAR only.
## chosen: the specific card the player picked (null → a random eligible card, e.g. for the AI).
## Returns the same result dict shape as SpecialResolver.resolve_special().
static func resolve_graveyard_recycle(
	board_state: TCGBoardState,
	is_player: bool,
	source_is_player: bool,
	include_special: bool = false,
	chosen: TCGCardInstance = null
) -> Dictionary:
	var results: Dictionary = {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "",
		"splash_pattern": [] as Array[Dictionary],
	}

	# Return the chosen card (or a random one if none was picked) from the selected graveyard to the
	# caster's hand. Guarded so we never warn on an empty/recyclable-less graveyard.
	if graveyard_has_recyclable_card(board_state, source_is_player, include_special):
		_recycle_from_graveyard(source_is_player, is_player, board_state, results, include_special, true, chosen)
	else:
		results["special_effect"] = "no_target"

	return results


## Returns true if the graveyard on the given side holds at least one card the attacker can recycle.
## RECYCLE scopes to GEAR only; REUSE (include_special = true) also allows SPECIAL cards.
static func graveyard_has_recyclable_card(board_state: TCGBoardState, source_is_player: bool, include_special: bool = false) -> bool:
	for card: TCGCardInstance in board_state.get_graveyard(source_is_player):
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.GEAR:
			return true
		if include_special and cc == Constants.CardClass.SPECIAL:
			return true
	return false


## Returns true if EITHER graveyard (player or opponent) holds at least one recyclable card. Used
## by combat UI/AI to gate the RECYCLE / REUSE action.
static func can_recycle_from_graveyard(board_state: TCGBoardState, include_special: bool = false) -> bool:
	return (graveyard_has_recyclable_card(board_state, true, include_special)
			or graveyard_has_recyclable_card(board_state, false, include_special))


## Returns true if the recycling side has room in hand to receive a recycled card. A full hand means
## the recycle can't land, so the action must gracefully abort rather than be wasted.
static func can_receive_recycled_card(board_state: TCGBoardState, dest_is_player: bool) -> bool:
	return board_state.get_hand(dest_is_player).size() < Constants.MAX_HAND_SIZE


## Pull a card out of a graveyard and return it to a player's hand (the RECYCLE / REUSE effect).
## source_is_player: whose graveyard to draw from. dest_is_player: whose hand to return it to.
## include_special: when true GEAR or SPECIAL are eligible; otherwise GEAR only.
## random_pick: choose a random eligible card instead of the most valuable.
## chosen: an explicit card to recycle (player's pick). When supplied and eligible it overrides
## random_pick/value selection; otherwise the usual automatic selection applies.
static func _recycle_from_graveyard(
	source_is_player: bool,
	dest_is_player: bool,
	board_state: TCGBoardState,
	results: Dictionary,
	include_special: bool = false,
	random_pick: bool = false,
	chosen: TCGCardInstance = null
) -> void:
	var graveyard: Array[TCGCardInstance] = board_state.get_graveyard(source_is_player)
	var candidates: Array[TCGCardInstance] = []
	for card: TCGCardInstance in graveyard:
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.GEAR or (include_special and cc == Constants.CardClass.SPECIAL):
			candidates.append(card)

	if candidates.is_empty():
		results["special_effect"] = "no_target"
		push_warning("GraveyardResolver: recycle — graveyard has no recyclable cards")
		return

	# Hand-space guard: a full hand can't receive the card, so don't consume it from the graveyard.
	if board_state.get_hand(dest_is_player).size() >= Constants.MAX_HAND_SIZE:
		results["special_effect"] = "no_space"
		push_warning("GraveyardResolver: recycle — destination hand is full")
		return

	var best: TCGCardInstance
	if chosen != null and candidates.has(chosen):
		best = chosen  # Player picked a specific card from the recycle menu
	elif random_pick:
		best = candidates[randi() % candidates.size()]
	else:
		best = candidates[0]
		var best_value: int = -1
		for card: TCGCardInstance in candidates:
			var val: int = card.definition.attack + card.definition.hp + card.definition.defense
			if val > best_value:
				best_value = val
				best = card

	graveyard.erase(best)

	# Reset to a clean, replayable hand card homed to the recycler's side.
	best.current_hp = best.max_hp
	best.element_stacks.clear()
	best.clear_all_buffs()
	best.is_stunned = false
	best.is_frozen = false
	best.lost_turn_count = 0
	best.slain_counted = false
	best._living_type_overridden = false
	best.current_living_type = best.definition.living_type
	best.creature_state = Constants.CreatureState.SLEEPING
	best.turns_until_active = Constants.SUMMON_SICKNESS.get(best.definition.card_class, 1)
	best.owner_is_player = dest_is_player
	best.controller_is_player = dest_is_player

	board_state.get_hand(dest_is_player).append(best)
	results["targets_hit"].append({"creature": best})
	results["special_effect"] = "recycle"
