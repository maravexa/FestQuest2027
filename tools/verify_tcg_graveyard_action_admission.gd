extends Node

const SEED := 827
var failures := 0


func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1


func card(id: StringName, side: bool) -> TCGCardInstance:
	return TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)


func manager() -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for index: int in range(24):
		deck.card_ids.append(&"tf_scraphopper")
	var out := TCGMatchManager.new()
	out.setup_match(deck, deck, AIPersonality.new(), [], true, SEED, false)
	out.remote_player_one = true
	out.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	out.current_phase = Constants.TurnPhase.PLAY
	out.awaiting_remote_play = true
	out._waiting_for_player_combat = true
	out.active_spawn_points = 3
	return out


func ready_attacker(game: TCGMatchManager, id: StringName, side: bool) -> TCGCardInstance:
	var out := card(id, side)
	var row: Constants.BoardRow = Constants.BoardRow.BACK \
		if out.definition.card_class == Constants.CardClass.ICON else Constants.BoardRow.FRONT
	game.board_state.place_creature(out, row, 0, side)
	out.creature_state = Constants.CreatureState.AWAKE
	out.prepare_for_combat()
	return out


func snapshot(game: TCGMatchManager, attacker: TCGCardInstance) -> Array:
	return [game.active_spawn_points, game._state_revision, game.board_state.match_rng.state,
		game.board_state.player_graveyard.duplicate(), game.board_state.opponent_graveyard.duplicate(),
		game.board_state.player_hand.duplicate(), game.board_state.opponent_hand.duplicate(),
		game.board_state.get_front_row(true).duplicate(), game.board_state.get_front_row(false).duplicate(),
		attacker.stance, attacker.combat_turns_remaining, game._waiting_for_player_combat,
		game._current_combat_creature]


func _ready() -> void:
	await get_tree().process_frame
	for side: bool in [true, false]:
		var conjure := manager()
		conjure.is_player_turn = side
		var raiser := ready_attacker(conjure, &"mg_conjurer_michael", side)
		var corpse := card(&"il_legion_recruit", not side)
		conjure.board_state.get_graveyard(not side).append(corpse)
		var conjure_events: Array[String] = []
		conjure.conjure_resolved.connect(func(_a: TCGCardInstance, _r: Dictionary) -> void: conjure_events.append("resolve"))
		conjure.creature_spawned.connect(func(_c: TCGCardInstance, _r: int, _s: int) -> void: conjure_events.append("spawn"))
		check("side %s remote conjure commits exact card" % side,
			conjure.apply_remote_conjure_minion(side, raiser, Constants.Stance.ATTACK, not side, corpse)
			and conjure.board_state.get_all_creatures(side).has(corpse)
			and conjure_events == ["resolve", "spawn"] and conjure._state_revision == 1)
		conjure.free()

		var recycle := manager()
		recycle.is_player_turn = side
		var recycler := ready_attacker(recycle, &"sl_pirate_corsair", side)
		var gear := card(&"il_imperial_armor", not side)
		recycle.board_state.get_graveyard(not side).append(gear)
		check("side %s remote recycle commits exact gear" % side,
			recycle.apply_remote_recycle_gear(side, recycler, Constants.Stance.DEFENSE, not side, gear)
			and recycle.board_state.get_hand(side).has(gear) and recycle._state_revision == 1)
		recycle.free()

	var local := manager()
	local.remote_player_one = false
	local.remote_opponent = false
	var local_raiser := ready_attacker(local, &"mg_conjurer_michael", true)
	var local_corpse := card(&"il_legion_recruit", true)
	local.board_state.player_graveyard.append(local_corpse)
	check("local conjure uses shared commit", local.request_conjure_minion(
		local_raiser, Constants.Stance.ATTACK, true, local_corpse) and local._state_revision == 1)
	local.free()

	var ai := manager()
	ai.is_player_turn = false
	var ai_recycler := ready_attacker(ai, &"sl_pirate_corsair", false)
	var ai_gear := card(&"il_imperial_armor", true)
	ai.board_state.player_graveyard.append(ai_gear)
	check("AI-facing shared recycle commit succeeds", ai._commit_recycle_gear(
		false, ai_recycler, Constants.Stance.DEFENSE, true).ok
		and ai.board_state.opponent_hand.has(ai_gear) and ai._state_revision == 1)
	ai.free()

	var rejected := manager()
	var attacker := ready_attacker(rejected, &"mg_conjurer_michael", true)
	var chosen := card(&"il_royal_guard", false)
	rejected.board_state.opponent_graveyard.append(chosen)
	var before := snapshot(rejected, attacker)
	check("invalid stance rejects without mutation", not rejected.apply_remote_conjure_minion(
		true, attacker, -1 as Constants.Stance, false, chosen) and snapshot(rejected, attacker) == before)
	var stale := card(&"il_legion_recruit", false)
	check("stale explicit choice rejects without RNG fallback", not rejected.apply_remote_conjure_minion(
		true, attacker, Constants.Stance.ATTACK, false, stale) and snapshot(rejected, attacker) == before)
	check("null remote choice rejects without mutation", not rejected.apply_remote_conjure_minion(
		true, attacker, Constants.Stance.ATTACK, false, null) and snapshot(rejected, attacker) == before)
	rejected.active_spawn_points = 0
	before = snapshot(rejected, attacker)
	check("unaffordable choice rejects without mutation", not rejected.apply_remote_conjure_minion(
		true, attacker, Constants.Stance.ATTACK, false, chosen) and snapshot(rejected, attacker) == before)
	rejected.active_spawn_points = 3
	rejected.match_state = TCGMatchManager.MatchState.VICTORY
	before = snapshot(rejected, attacker)
	check("terminal match rejects without mutation", not rejected.apply_remote_conjure_minion(
		true, attacker, Constants.Stance.ATTACK, false, chosen) and snapshot(rejected, attacker) == before)
	rejected.free()

	var local_rejected := manager()
	local_rejected.remote_player_one = false
	local_rejected.remote_opponent = false
	var local_attacker := ready_attacker(local_rejected, &"mg_conjurer_michael", true)
	var local_choice := card(&"il_legion_recruit", true)
	local_rejected.board_state.player_graveyard.append(local_choice)
	local_rejected._current_combat_creature = local_attacker
	local_rejected.current_phase = Constants.TurnPhase.END
	var local_before := snapshot(local_rejected, local_attacker)
	check("local wrong-phase rejection preserves combat driver state",
		not local_rejected.request_conjure_minion(local_attacker, Constants.Stance.ATTACK,
			true, local_choice) and snapshot(local_rejected, local_attacker) == local_before)
	local_rejected.current_phase = Constants.TurnPhase.PLAY
	var wrong_owner := card(&"mg_conjurer_michael", false)
	local_before = snapshot(local_rejected, local_attacker)
	check("local wrong-owner attacker rejects without mutation",
		not local_rejected.request_conjure_minion(wrong_owner, Constants.Stance.ATTACK,
			true, local_choice) and snapshot(local_rejected, local_attacker) == local_before)
	for slot: int in range(local_rejected.board_state.get_front_row(true).size()):
		local_rejected.board_state.place_creature(card(&"tf_scraphopper", true),
			Constants.BoardRow.FRONT, slot, true)
	local_before = snapshot(local_rejected, local_attacker)
	check("chosen Minion rejects against full destination row without mutation",
		not local_rejected.request_conjure_minion(local_attacker, Constants.Stance.ATTACK,
			true, local_choice) and snapshot(local_rejected, local_attacker) == local_before)
	local_rejected.free()

	var mixed := manager()
	mixed.remote_player_one = false
	mixed.remote_opponent = false
	var mixed_attacker := ready_attacker(mixed, &"mg_conjurer_michael", true)
	for slot: int in range(mixed.board_state.get_front_row(true).size()):
		mixed.board_state.place_creature(card(&"tf_scraphopper", true),
			Constants.BoardRow.FRONT, slot, true)
	var blocked_minion := card(&"il_legion_recruit", false)
	var placeable_icon := card(&"mg_conjurer_michael", false)
	mixed.active_spawn_points = TCGDeckMetrics.resurrect_cost(placeable_icon.definition)
	mixed.board_state.opponent_graveyard.append(blocked_minion)
	mixed.board_state.opponent_graveyard.append(placeable_icon)
	check("null random conjure skips blocked-row corpse and commits placeable class",
		mixed.request_conjure_minion(mixed_attacker, Constants.Stance.ATTACK, false)
		and mixed.board_state.get_all_creatures(true).has(placeable_icon)
		and mixed.board_state.opponent_graveyard.has(blocked_minion)
		and mixed._state_revision == 1)
	mixed.free()

	var recycle_rejected := manager()
	var recycle_attacker := ready_attacker(recycle_rejected, &"sl_pirate_corsair", true)
	var special := card(&"sl_special_steal", false)
	recycle_rejected.board_state.opponent_graveyard.append(special)
	var recycle_before := snapshot(recycle_rejected, recycle_attacker)
	check("retired REUSE special scope rejects without mutation",
		not recycle_rejected.apply_remote_recycle_gear(true, recycle_attacker,
			Constants.Stance.DEFENSE, false, special)
		and snapshot(recycle_rejected, recycle_attacker) == recycle_before)
	for index: int in range(recycle_rejected.board_state.max_hand_size):
		recycle_rejected.board_state.player_hand.append(card(&"il_imperial_armor", true))
	var valid_gear := card(&"il_imperial_armor", false)
	recycle_rejected.board_state.opponent_graveyard.append(valid_gear)
	recycle_before = snapshot(recycle_rejected, recycle_attacker)
	check("full hand rejects without mutation", not recycle_rejected.apply_remote_recycle_gear(
		true, recycle_attacker, Constants.Stance.DEFENSE, false, valid_gear)
		and snapshot(recycle_rejected, recycle_attacker) == recycle_before)
	recycle_rejected.free()

	print("TCG GRAVEYARD ACTION ADMISSION: %s (%d failures)" % [
		"PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
