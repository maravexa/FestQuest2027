extends Node

const SEED := 818
var failures := 0


func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1


func manager(remote_opponent: bool = false) -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for index: int in range(24):
		deck.card_ids.append(&"tf_scraphopper")
	var out := TCGMatchManager.new()
	out.setup_match(deck, deck, AIPersonality.new(), [], remote_opponent, SEED, false)
	out.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	out.current_phase = Constants.TurnPhase.PLAY
	out.is_player_turn = true
	out._waiting_for_player_combat = true
	return out


func card(card_id: StringName, side: bool) -> TCGCardInstance:
	return TCGCardInstance.create_from_definition(CardDatabase.get_card(card_id), side)


func snapshot(game: TCGMatchManager, chosen: TCGCardInstance) -> Dictionary:
	return {
		"sp": game.active_spawn_points,
		"revision": game._state_revision,
		"rng": game.board_state.match_rng.state,
		"player_grave": game.board_state.player_graveyard.duplicate(),
		"opponent_grave": game.board_state.opponent_graveyard.duplicate(),
		"player_front": game.board_state.get_front_row(true).duplicate(),
		"opponent_front": game.board_state.get_front_row(false).duplicate(),
		"chosen_state": chosen.creature_state,
	}


func add_restless(game: TCGMatchManager, side: bool) -> TCGCardInstance:
	var chosen := card(&"sl_skeleton_warrior", side)
	game.board_state.get_graveyard(side).append(chosen)
	game.active_spawn_points = GraveyardResolver.restless_bones_cost(game.board_state, chosen, side)
	return chosen


func _ready() -> void:
	await get_tree().process_frame
	for side: bool in [true, false]:
		var priced := manager()
		priced.is_player_turn = side
		var warrior := add_restless(priced, side)
		var giant := card(&"sl_giant_skeleton", side)
		check("side %s common Restless Bones costs printed 1 plus 1 SP" % side,
			GraveyardResolver.restless_bones_cost(priced.board_state, warrior, side) == 2)
		check("side %s odd Restless Bones costs printed 2 plus 1 SP" % side,
			GraveyardResolver.restless_bones_cost(priced.board_state, giant, side) == 3)
		priced.active_spawn_points = 1
		var before := snapshot(priced, warrior)
		check("side %s rejects a budget covering only the normal spawn price" % side,
			not priced.validate_restless_bones(side, warrior).ok
			and not GraveyardResolver.can_respawn_restless_bones(priced.board_state, side, 1, warrior)
			and GraveyardResolver.restless_bones_candidates(priced.board_state, side, 1).is_empty()
			and snapshot(priced, warrior) == before)
		priced.board_state.turn_spawn_cost_reduction_scopes[side] = [{
			"amount": 1, "card_class": Constants.CardClass.MINION, "subclass": "Skeleton",
		}]
		check("side %s Recruit Skeleton discounts the base but not the surcharge" % side,
			GraveyardResolver.restless_bones_cost(priced.board_state, warrior, side) == 2
			and GraveyardResolver.restless_bones_cost(priced.board_state, giant, side) == 2)
		priced.board_state.turn_spawn_cost_reduction_scopes[side][0]["amount"] = 10
		check("side %s oversized discounts cannot erase the 1 SP surcharge" % side,
			GraveyardResolver.restless_bones_cost(priced.board_state, warrior, side) == 2
			and GraveyardResolver.restless_bones_cost(priced.board_state, giant, side) == 2)
		priced.active_spawn_points = 2
		check("side %s discounted activation spends minimum body price plus surcharge" % side,
			priced._commit_restless_bones(side, warrior) and priced.active_spawn_points == 0)
		priced.free()
	var local := manager()
	var local_card := add_restless(local, true)
	var local_events: Array[String] = []
	local.creature_spawned.connect(func(_card: TCGCardInstance, _row: int, _slot: int) -> void: local_events.append("spawn"))
	local.restless_bones_resolved.connect(func(_card: TCGCardInstance, _cost: int) -> void: local_events.append("activate"))
	var local_ok := local.request_restless_bones(local_card)

	var remote := manager(true)
	remote.is_player_turn = false
	remote.awaiting_remote_play = true
	var remote_card := add_restless(remote, false)
	var remote_events: Array[String] = []
	remote.creature_spawned.connect(func(_card: TCGCardInstance, _row: int, _slot: int) -> void: remote_events.append("spawn"))
	remote.restless_bones_resolved.connect(func(_card: TCGCardInstance, _cost: int) -> void: remote_events.append("activate"))
	var remote_ok := remote.apply_remote_restless_bones(remote_card)
	check("local and remote Restless Bones both commit", local_ok and remote_ok)
	check("local and remote activations deduct the full 2 SP cost",
		local.active_spawn_points == 0 and remote.active_spawn_points == 0)
	check("local and remote commits have matching state and event order",
		local.active_spawn_points == remote.active_spawn_points
		and local_card.creature_state == remote_card.creature_state
		and local_events == ["spawn", "activate"] and remote_events == local_events
		and local._state_revision == remote._state_revision)
	local.free()
	remote.free()

	var ai := manager()
	var ai_card := add_restless(ai, true)
	ai._run_ai_restless_bones(true)
	check("AI uses the shared commit", ai.board_state.get_all_creatures(true).has(ai_card)
		and ai._state_revision == 1 and ai.active_spawn_points == 0)
	ai.free()

	var local_rejected := manager()
	var local_chosen := add_restless(local_rejected, true)
	var local_other := card(&"sl_skeleton_warrior", false)
	local_rejected.board_state.get_graveyard(false).append(local_other)
	var local_rejected_events: Array[String] = []
	local_rejected.creature_spawned.connect(func(_card: TCGCardInstance, _row: int, _slot: int) -> void: local_rejected_events.append("spawn"))
	local_rejected.restless_bones_resolved.connect(func(_card: TCGCardInstance, _cost: int) -> void: local_rejected_events.append("activate"))
	var local_before := snapshot(local_rejected, local_chosen)
	check("local request rejects wrong ownership without mutation",
		not local_rejected.request_restless_bones(local_other)
		and snapshot(local_rejected, local_chosen) == local_before)
	local_rejected.current_phase = Constants.TurnPhase.END
	check("local request rejects wrong phase without mutation",
		not local_rejected.request_restless_bones(local_chosen)
		and snapshot(local_rejected, local_chosen) == local_before)
	local_rejected.current_phase = Constants.TurnPhase.PLAY
	local_rejected.active_spawn_points = 0
	local_before = snapshot(local_rejected, local_chosen)
	check("local request rejects insufficient SP without mutation",
		not local_rejected.request_restless_bones(local_chosen)
		and snapshot(local_rejected, local_chosen) == local_before)
	local_rejected.active_spawn_points = GraveyardResolver.restless_bones_cost(local_rejected.board_state, local_chosen, true)
	local_rejected.match_state = TCGMatchManager.MatchState.VICTORY
	local_before = snapshot(local_rejected, local_chosen)
	check("local request rejects a finished match without RNG, event, or state mutation",
		not local_rejected.request_restless_bones(local_chosen)
		and snapshot(local_rejected, local_chosen) == local_before
		and local_rejected_events.is_empty())
	local_rejected.free()

	for side: bool in [true, false]:
		var rejected := manager(true)
		rejected.remote_player_one = true
		rejected.is_player_turn = side
		rejected.awaiting_remote_play = true
		var chosen := add_restless(rejected, side)
		var events: Array[String] = []
		rejected.creature_spawned.connect(func(_card: TCGCardInstance, _row: int, _slot: int) -> void: events.append("spawn"))
		rejected.restless_bones_resolved.connect(func(_card: TCGCardInstance, _cost: int) -> void: events.append("activate"))
		var other := card(&"sl_skeleton_warrior", not side)
		rejected.board_state.get_graveyard(not side).append(other)
		var before := snapshot(rejected, chosen)
		check("side %s rejects wrong ownership without mutation" % side,
			not rejected.apply_remote_restless_bones(other) and snapshot(rejected, chosen) == before)
		rejected.is_player_turn = not side
		check("side %s rejects wrong active side without mutation" % side,
			not rejected.apply_remote_restless_bones(chosen) and snapshot(rejected, chosen) == before)
		rejected.is_player_turn = side
		rejected.current_phase = Constants.TurnPhase.END
		check("side %s rejects wrong phase without mutation" % side,
			not rejected.apply_remote_restless_bones(chosen) and snapshot(rejected, chosen) == before)
		rejected.current_phase = Constants.TurnPhase.PLAY
		rejected.active_spawn_points = 0
		before = snapshot(rejected, chosen)
		check("side %s rejects insufficient SP without mutation" % side,
			not rejected.apply_remote_restless_bones(chosen) and snapshot(rejected, chosen) == before)
		rejected.active_spawn_points = GraveyardResolver.restless_bones_cost(rejected.board_state, chosen, side)
		for slot: int in range(rejected.board_state.get_front_row(side).size()):
			rejected.board_state.place_creature(card(&"tf_scraphopper", side), Constants.BoardRow.FRONT, slot, side)
		before = snapshot(rejected, chosen)
		check("side %s rejects a full front row without mutation" % side,
			not rejected.apply_remote_restless_bones(chosen) and snapshot(rejected, chosen) == before)
		rejected.board_state.get_front_row(side).fill(null)
		rejected.board_state.get_graveyard(side).erase(chosen)
		before = snapshot(rejected, chosen)
		check("side %s rejects stale or alive identity without mutation" % side,
			not rejected.apply_remote_restless_bones(chosen) and snapshot(rejected, chosen) == before)
		rejected.board_state.get_graveyard(side).append(chosen)
		rejected.match_state = TCGMatchManager.MatchState.VICTORY
		before = snapshot(rejected, chosen)
		check("side %s rejects finished match without RNG, event, or state mutation" % side,
			not rejected.apply_remote_restless_bones(chosen)
			and snapshot(rejected, chosen) == before and events.is_empty())
		rejected.free()

	print("TCG RESTLESS BONES ADMISSION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
