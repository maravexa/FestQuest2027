## GraveyardResolver — graveyard-sourced combat actions: RAISE_DEAD conjures
## (raise a creature from a graveyard onto the class-appropriate row) and RECYCLE
## (return gear from a graveyard to hand). Retired REUSE support remains in resolver parameters
## for compatibility, plus the
## eligibility checks the combat UI and AI use to gate those actions.
## Split out of SpecialResolver; resurrection placement itself is shared with
## the resurrection specials via SpecialResolver.resurrect_from_graveyard.
class_name GraveyardResolver
extends RefCounted


## Resolves a "graveyard attack" — a RAISE_DEAD creature (e.g. Conjurer Michael's Conjure Minion)
## spends a combat action to raise a creature from a chosen graveyard onto the caster's side as
## Undead. is_player is the side performing the conjure; source_is_player selects which graveyard
## to draw from (true = player's, false = opponent's). Either may be picked.
## chosen: the specific graveyard creature to raise (player picks via the conjure menu). When null
## (e.g. AI), a random eligible creature is raised instead.
## Returns the same result dict shape as SpecialResolver.resolve_special().
## sp_budget: spawn points the conjuring side has left. Raising is priced (see
## TCGDeckMetrics.resurrect_cost) and the resolver only considers bodies within the budget, so the
## caller can safely deduct results["resurrect_cost"] afterwards. -1 = unpriced (battle sandbox).
static func resolve_graveyard_attack(
	board_state: TCGBoardState,
	is_player: bool,
	source_is_player: bool,
	chosen: TCGCardInstance = null,
	sp_budget: int = -1
) -> Dictionary:
	var results: Dictionary = {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "",
		"splash_pattern": [] as Array[Dictionary],
	}

	# The generic resurrection helper filters cost/class but chooses before checking class-row space.
	# For this attack only, narrow a random pick to bodies that can actually land. Keep graveyard
	# order and consume the same single RNG draw as the old path when every candidate is placeable.
	var resolved_choice: TCGCardInstance = chosen
	if resolved_choice == null:
		var candidates: Array[TCGCardInstance] = []
		for card: TCGCardInstance in board_state.get_graveyard(source_is_player):
			if can_place_chosen_conjured_creature(
					board_state, is_player, source_is_player, card, sp_budget):
				candidates.append(card)
		if not candidates.is_empty():
			resolved_choice = candidates[board_state.match_rng.randi() % candidates.size()]

	# Raise the exact admitted choice onto the caster's side as undead. Guarded so an empty or
	# blocked graveyard does not reach the generic resolver or consume RNG.
	if resolved_choice != null and can_place_chosen_conjured_creature(
			board_state, is_player, source_is_player, resolved_choice, sp_budget):
		SpecialResolver.resurrect_from_graveyard(
			source_is_player, is_player, true, board_state, results, true, false,
			resolved_choice, sp_budget)
	else:
		results["special_effect"] = "no_target"

	return results


## Returns true if the side `is_player` can conjure — i.e. EITHER graveyard (player or opponent)
## holds at least one raisable creature it can afford. Used by combat UI/AI to gate the action.
static func can_conjure_from_graveyard(board_state: TCGBoardState, _is_player: bool, sp_budget: int = -1) -> bool:
	return (graveyard_has_conjurable_creature(board_state, true, sp_budget)
			or graveyard_has_conjurable_creature(board_state, false, sp_budget))


## Returns true if the graveyard on the given side holds at least one creature that can be raised
## AND paid for. Icons are eligible now, not only Minions — raising is priced instead of restricted
## (its spawn cost minus one — Common free, Odd 1, Icon 2), so the limit is the point pool.
## sp_budget < 0 means "not spending points" (the battle sandbox).
static func graveyard_has_conjurable_creature(
	board_state: TCGBoardState, source_is_player: bool, sp_budget: int = -1
) -> bool:
	for card: TCGCardInstance in board_state.get_graveyard(source_is_player):
		var cc: Constants.CardClass = card.definition.card_class
		if cc != Constants.CardClass.MINION and cc != Constants.CardClass.ICON:
			continue
		if sp_budget >= 0 and TCGDeckMetrics.resurrect_cost(card.definition) > sp_budget:
			continue
		return true
	return false


## Exact-card counterpart used by authoritative action admission. Unlike the resolver's null
## fallback, an explicit stale or ineligible choice must never turn into a random graveyard pick.
static func is_conjurable_creature(
	board_state: TCGBoardState, source_is_player: bool, chosen: TCGCardInstance,
	sp_budget: int = -1
) -> bool:
	if board_state == null or chosen == null \
			or not board_state.get_graveyard(source_is_player).has(chosen) \
			or chosen.definition == null:
		return false
	var cc: Constants.CardClass = chosen.definition.card_class
	if cc != Constants.CardClass.MINION and cc != Constants.CardClass.ICON:
		return false
	return sp_budget < 0 or TCGDeckMetrics.resurrect_cost(chosen.definition) <= sp_budget


static func can_place_chosen_conjured_creature(
	board_state: TCGBoardState, dest_is_player: bool, source_is_player: bool,
	chosen: TCGCardInstance, sp_budget: int = -1
) -> bool:
	if not is_conjurable_creature(board_state, source_is_player, chosen, sp_budget):
		return false
	var row: Constants.BoardRow = Constants.BoardRow.BACK \
		if chosen.definition.card_class == Constants.CardClass.ICON else Constants.BoardRow.FRONT
	return board_state.get_first_empty_slot(dest_is_player, row) >= 0


## Returns true if the conjuring side has room for at least one creature it could actually raise.
## Placement is class-segregated (Icons → back row, Minions → front), so "is there space" now
## depends on WHICH bodies are raisable: a full minion row no longer blocks raising an Icon.
static func can_place_conjured_creature(
	board_state: TCGBoardState, dest_is_player: bool, source_is_player: bool, sp_budget: int = -1
) -> bool:
	var front_free: bool = board_state.get_first_empty_slot(dest_is_player, Constants.BoardRow.FRONT) >= 0
	var back_free: bool = board_state.get_first_empty_slot(dest_is_player, Constants.BoardRow.BACK) >= 0
	if not front_free and not back_free:
		return false
	for card: TCGCardInstance in board_state.get_graveyard(source_is_player):
		var cc: Constants.CardClass = card.definition.card_class
		if cc != Constants.CardClass.MINION and cc != Constants.CardClass.ICON:
			continue
		if sp_budget >= 0 and TCGDeckMetrics.resurrect_cost(card.definition) > sp_budget:
			continue
		if cc == Constants.CardClass.ICON and back_free:
			return true
		if cc == Constants.CardClass.MINION and front_free:
			return true
	return false


## RESTLESS_BONES is a dead card's own activated ability: during its controller's PLAY phase the
## Skeleton may be paid for again and respawned from that controller's graveyard. Unlike generic
## resurrection it pays the board's live spawn price (including Recruit Skeleton) plus 1 SP and never steals
## from the opposing graveyard. The returned body is its printed living type (the shipped Skeletons
## are already Undead).
static func restless_bones_cost(
	board_state: TCGBoardState, card: TCGCardInstance, side: bool
) -> int:
	return board_state.spawn_cost_for(card, side) + 1 \
		if board_state != null and card != null and card.definition != null else 0


static func can_respawn_restless_bones(
	board_state: TCGBoardState, side: bool, sp_budget: int, chosen: TCGCardInstance = null
) -> bool:
	if board_state == null or board_state.get_first_empty_slot(side, Constants.BoardRow.FRONT) < 0:
		return false
	for card: TCGCardInstance in board_state.get_graveyard(side):
		if chosen != null and card != chosen:
			continue
		if card.definition.card_class != Constants.CardClass.MINION \
				or not card.has_intrinsic_keyword(&"RESTLESS_BONES"):
			continue
		if restless_bones_cost(board_state, card, side) <= sp_budget:
			return true
	return false


static func restless_bones_candidates(
	board_state: TCGBoardState, side: bool, sp_budget: int
) -> Array[TCGCardInstance]:
	var out: Array[TCGCardInstance] = []
	if board_state == null or board_state.get_first_empty_slot(side, Constants.BoardRow.FRONT) < 0:
		return out
	for card: TCGCardInstance in board_state.get_graveyard(side):
		if card.definition.card_class == Constants.CardClass.MINION \
				and card.has_intrinsic_keyword(&"RESTLESS_BONES") \
				and restless_bones_cost(board_state, card, side) <= sp_budget:
			out.append(card)
	return out


## Resolves one exact Restless Bones respawn. The caller owns SP deduction and event emission; this
## helper owns the graveyard/space/keyword validation and shared fresh-body reset transaction.
static func resolve_restless_bones(
	board_state: TCGBoardState, side: bool, chosen: TCGCardInstance, sp_budget: int
) -> Dictionary:
	var results: Dictionary = {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "no_target",
		"splash_pattern": [] as Array[Dictionary],
	}
	if not can_respawn_restless_bones(board_state, side, sp_budget, chosen):
		return results
	var full_cost: int = restless_bones_cost(board_state, chosen, side)
	SpecialResolver.resurrect_from_graveyard(
		side, side, false, board_state, results, false, true, chosen, -1)
	if not results.get("targets_hit", []).is_empty():
		results["resurrect_cost"] = full_cost
		results["special_effect"] = "restless_bones"
	return results


## Resolves a "graveyard recycle" — a RECYCLE / REUSE creature (e.g. Enchanter Luke's Recharge or a
## Recycler's passive ability) spends a combat action to pull a card out of a chosen graveyard and
## return it to the recycler's HAND. Unlike RAISE_DEAD (which raises creatures onto the board), this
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


## Exact-card admission for local/network picks. REUSE remains a compatibility parameter in the
## resolver, but production RECYCLE callers pass false and therefore admit GEAR only.
static func is_recyclable_card(
	board_state: TCGBoardState, source_is_player: bool, chosen: TCGCardInstance,
	include_special: bool = false
) -> bool:
	if board_state == null or chosen == null \
			or not board_state.get_graveyard(source_is_player).has(chosen) \
			or chosen.definition == null:
		return false
	var cc: Constants.CardClass = chosen.definition.card_class
	return cc == Constants.CardClass.GEAR or (include_special and cc == Constants.CardClass.SPECIAL)


## Returns true if EITHER graveyard (player or opponent) holds at least one recyclable card. Used
## by combat UI/AI to gate the RECYCLE / REUSE action.
static func can_recycle_from_graveyard(board_state: TCGBoardState, include_special: bool = false) -> bool:
	return (graveyard_has_recyclable_card(board_state, true, include_special)
			or graveyard_has_recyclable_card(board_state, false, include_special))


## Returns true if the recycling side has room in hand to receive a recycled card. A full hand means
## the recycle can't land, so the action must gracefully abort rather than be wasted.
static func can_receive_recycled_card(board_state: TCGBoardState, dest_is_player: bool) -> bool:
	return board_state.get_hand(dest_is_player).size() < board_state.max_hand_size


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
		DebugLog.match_event("[MATCH] recycle — graveyard has no recyclable cards")
		return

	# Hand-space guard: a full hand can't receive the card, so don't consume it from the graveyard.
	if board_state.get_hand(dest_is_player).size() >= board_state.max_hand_size:
		results["special_effect"] = "no_space"
		DebugLog.match_event("[MATCH] recycle — destination hand is full")
		return

	var best: TCGCardInstance
	if chosen != null and candidates.has(chosen):
		best = chosen  # Player picked a specific card from the recycle menu
	elif random_pick:
		best = candidates[board_state.match_rng.randi() % candidates.size()]
	else:
		best = candidates[0]
		var best_value: int = -1
		for card: TCGCardInstance in candidates:
			var val: int = card.definition.attack + card.definition.hp + card.definition.defense
			if val > best_value:
				best_value = val
				best = card

	graveyard.erase(best)

	# Reset to a clean, replayable hand card homed to the recycler's side. The accrual buffers go
	# first: current_hp is about to be pinned to max_hp, so leaving overheal set would claim a cap
	# extension the card no longer has.
	best.overheal = 0
	best.overshield = 0
	best.current_hp = best.max_hp
	best.element_stacks.clear()
	best.clear_all_buffs()
	best.clear_stun()
	best.clear_freeze()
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
