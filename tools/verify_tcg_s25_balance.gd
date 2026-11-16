extends Node

var failures := 0
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func body(id: StringName, side: bool = true) -> TCGCardInstance:
	var c := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
	c.creature_state = Constants.CreatureState.AWAKE
	return c
func _ready() -> void:
	await get_tree().process_frame
	for definition: CardDefinition in CardDatabase.get_all_cards():
		if definition.season == Constants.Season.S25:
			check("authored price " + str(definition.id), definition.spawn_point_cost >= 1 and definition.spawn_point_cost <= 5 and TCGDeckMetrics.spawn_cost(definition) == definition.spawn_point_cost)
	var board := TCGBoardState.new()
	var recruit := body(&"il_legion_recruit")
	board.turn_spawn_cost_reduction_scopes[true] = [{"card_class": Constants.CardClass.MINION, "faction": Constants.GuildFaction.IMPERIAL_LEGION, "amount": 20}]
	check("Recruit floor and quote do not consume budget", board.spawn_cost_for(recruit, true) == 1 and board.recruit_savings_remaining[true] == 2)
	board.consume_recruit_savings(recruit, true, board.spawn_cost_for(recruit, true))
	board.consume_recruit_savings(recruit, true, board.spawn_cost_for(recruit, true))
	check("Recruit stops after two savings and remains side-local", board.spawn_cost_for(recruit, true) == 2 and board.spawn_cost_for(recruit, false) == 2)
	var legacy := CardDefinition.new()
	legacy.card_class = Constants.CardClass.ICON
	check("legacy custom Icon price remains three", TCGDeckMetrics.spawn_cost(legacy) == 3)
	# Actual editor persistence -> JSON on disk -> actual ModLoader converter.
	var draft: CardDefinition = CardDatabase.get_card(&"il_blademaster_rio").duplicate(true)
	draft.card_name = "Balance Round Trip"
	draft.spawn_point_cost = 4
	draft.defense_ability.keyword = &"RESIST_RANGED"
	draft.defense_ability.keyword_value = 33
	draft.passive_ability.keyword = &"MOMENTUM_CANCEL"
	draft.passive_ability.keyword_value = 2
	draft.keywords.append(&"MOMENTUM_CANCEL")
	var workflow = preload("res://icons_tcg/scripts/editor/card_save_workflow.gd")
	var saved: Dictionary = workflow.save_mod(draft, null, "balance_test", "user://balance_test_mod")
	check("editor saves custom card to disk", saved.error == OK)
	var loaded: Dictionary = workflow.load_mod_cards("user://balance_test_mod")
	check("editor reopens one custom card", loaded.error == OK and loaded.cards.size() == 1)
	var converted: CardDefinition = ModLoader._convert_mod_card(loaded.cards[0], "balance_test")
	check("ModLoader preserves authored price and resistance", converted != null and converted.spawn_point_cost == 4 and converted.defense_ability.keyword == &"RESIST_RANGED" and converted.defense_ability.keyword_value == 33)
	check("custom Momentum Cancel keyword/count survives real mod save/reopen", converted.passive_ability.keyword == &"MOMENTUM_CANCEL" and converted.passive_ability.keyword_value == 2)
	var prepared: CardDefinition = workflow.prepare_core_card(draft, draft, "balance_round_trip", [])
	check("core editor copy preserves authored price", prepared.spawn_point_cost == 4)
	check("core workflow saves a detached resource in the test profile", workflow.save_core(prepared, "user://balance_core_card.tres") == OK)
	var core_reloaded: CardDefinition = load("user://balance_core_card.tres")
	check("core resource reload preserves price and resistance", core_reloaded.spawn_point_cost == 4 and core_reloaded.defense_ability.keyword == &"RESIST_RANGED" and core_reloaded.defense_ability.keyword_value == 33)
	check("custom Momentum Cancel keyword/count survives core save/reopen", core_reloaded.passive_ability.keyword == &"MOMENTUM_CANCEL" and core_reloaded.passive_ability.keyword_value == 2)
	var payload: Dictionary = loaded.cards[0].duplicate(true)
	payload.spawn_point_cost = 99
	check("invalid custom price rejected", not CustomCardCodec.validate_authored_json(payload).is_empty())
	# Shared consumer: TD uses its own Essence placement cost and the same authored combat stats.
	var tower = preload("res://icons_td/scripts/sim/td_tower.gd").new(converted)
	var before: int = tower.get_damage()
	converted.spawn_point_cost = 1
	check("TD combat independent of TCG price", tower.get_damage() == before and before > 0)
	var names := ["ram", "mik", "mara", "misha", "rachel", "charlie", "rio", "squatch"]
	for tier: String in ["common", "odd", "rare", "exotic", "tournament"]:
		for name: String in names:
			var deck: DeckDefinition = load("res://shared/data/decks/%s/named_%s.tres" % [tier, name])
			check(tier + " named " + name, deck.card_ids.size() == 40 and deck.validate(Constants.DeckMode.STANDARD, CardDatabase).valid and deck.profile_card_id in deck.card_ids and AIPersonality.tier_for_deck(deck) == {"common":1,"odd":2,"rare":3,"exotic":4,"tournament":4}[tier])
	var deck: DeckDefinition = load("res://shared/data/decks/exotic/named_squatch.tres")
	var manager := TCGMatchManager.new()
	manager.setup_match(deck, deck, AIPersonality.new(), [], true, 18481, true)
	manager.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	manager.current_phase = Constants.TurnPhase.PLAY
	manager.is_player_turn = true
	manager.spawn_point_banks[true] = 4
	manager.pending_sp_penalty[true] = 7
	for slot: int in range(2):
		var tax := body(&"sl_mushroom_spirit_taylor", false)
		tax.stance = Constants.Stance.ATTACK
		manager.board_state.place_creature(tax, Constants.BoardRow.BACK, slot, false)
	var taxes: Array[Dictionary] = manager.get_player_economy_effects(true)
	check("economy inspector quotes the combined capped tax", taxes.size() == 1 and taxes[0].amount == -1)
	manager._execute_draw_phase()
	check("stacked standing and one-shot denial preserves bank and two base income", manager.active_spawn_points == 6 and manager.pending_sp_penalty[true] == 0)
	manager.board_state.get_back_row(false).fill(null)
	var squatch := body(&"sl_bonehunter_squatch")
	manager.board_state.place_creature(squatch, Constants.BoardRow.BACK, 0, true)
	manager._resolve_bonehunter(body(&"sl_skeleton_warrior", false))
	manager._resolve_bonehunter(body(&"sl_pirate_grunt"))
	check("Squatch ignores enemy and non-Skeleton deaths", squatch.overshield == 0)
	for i in range(9): manager._resolve_bonehunter(body(&"sl_skeleton_warrior"))
	check("Squatch stores at most four overshield", squatch.overshield == 4)
	manager.ai_controller.personality.difficulty_tier = 3
	var icon := body(&"mg_arch_mage_mara")
	var icon_hand: Array[TCGCardInstance] = [icon]
	manager.active_spawn_points = 3
	check("advanced S25 AI reserves two SP toward a five-SP Icon", manager._ai_icon_reserve(icon_hand, true) == 2)
	manager.active_spawn_points = 5
	var icon_plan: Dictionary = manager._decide_ai_play(icon_hand, true)
	check("affordable saving goal is first spawn action", not icon_plan.actions.is_empty() and icon_plan.actions[0].card == icon and icon_plan.actions[0].type == "spawn")
	manager.board_state.player_hp = 20
	check("emergency defense releases Icon reserve", manager._ai_icon_reserve(icon_hand, true) == 0)
	manager.board_state.player_hp = 100
	manager.ai_controller.personality.difficulty_tier = 2
	check("introductory AI retains legacy planning", manager._ai_icon_reserve(icon_hand, true) == 0)
	manager.free()
	var factory = preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var checkpoint_manager: TCGMatchManager = factory.fixture()
	factory.free()
	checkpoint_manager.board_state.recruit_savings_remaining[true] = 0
	var codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd").new()
	var saved_match: Dictionary = codec.snapshot(checkpoint_manager)
	check("balance checkpoint captures spent Recruit budget", saved_match.ok)
	if saved_match.ok:
		var restored: Dictionary = codec.restore(saved_match.state)
		check("balance checkpoint restores spent budget without refill", restored.ok and restored.manager.board_state.recruit_savings_remaining[true] == 0)
		if restored.ok: restored.manager.free()
	checkpoint_manager.free()
	print("TCG S25 BALANCE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
