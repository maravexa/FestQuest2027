extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Validation = preload("res://icons_tcg/scripts/match/tcg_play_validation.gd")
var failures := 0
var checks := 0
func check(label: String, value: bool) -> void:
	checks += 1
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func body(side := true, hp := 30) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.id = &"environment_fixture"
	definition.card_name = "Environment fixture"
	definition.hp = hp
	definition.attack = 2
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.creature_state = Constants.CreatureState.AWAKE
	card.prepare_for_combat()
	card.current_shield = 0
	card.current_defense = 0
	return card
func special(id: StringName, side := true) -> TCGCardInstance:
	return TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
func cast(id: StringName, board: TCGBoardState, side := true) -> Dictionary:
	return SpecialResolver.resolve_special(special(id, side), null, board, side)
func manager(board: TCGBoardState) -> TCGMatchManager:
	var result := TCGMatchManager.new()
	result.board_state = board
	result.rules = TCGMatchRules.standard()
	result.stats = TCGMatchStats.new()
	result.pending_sp_penalty = {true: 0, false: 0}
	return result
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Disposable profile required")
		get_tree().quit(2)
		return
	run.call_deferred()
func run() -> void:
	for rarity: int in range(4):
		var gear := CardDefinition.new()
		gear.card_class = Constants.CardClass.GEAR
		gear.rarity = rarity
		check("default gear rung %d" % rarity, TCGDeckMetrics.spawn_cost(gear) == (1 if rarity < 2 else 2))
	for definition: CardDefinition in CardDatabase.get_all_cards():
		if definition.season == Constants.Season.S25 and definition.card_class == Constants.CardClass.GEAR:
			check("authored gear " + str(definition.id), definition.spawn_point_cost == (1 if definition.rarity < 2 else 2))
	for total: int in [0, 1, 2, 3, 5]:
		check("odd split preserves %d" % total, SpecialResolver.split_environment_total(total, 0) + SpecialResolver.split_environment_total(total, 1) == total and SpecialResolver.split_environment_total(total, 0) >= SpecialResolver.split_environment_total(total, 1))
	var board := TCGBoardState.new()
	var ally := body()
	var enemy := body(false)
	board.place_creature(ally, Constants.BoardRow.FRONT, 0, true)
	board.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	var mm := manager(board)
	var before: int = enemy.current_hp
	var authored: CardDefinition = CardDatabase.get_card(&"mg_special_firestorm").duplicate(true)
	authored.special_ability.damage_modifier = 3
	authored.special_ability.stack_count = 3
	SpecialResolver.resolve_special(TCGCardInstance.create_from_definition(authored, true), null, board, true)
	check("authored odd weather defers its exact damage and pips", enemy.current_hp == before and enemy.element_stacks.is_empty() and board.environments[false].turns_remaining == 2 and board.environments[false].damage == 3 and board.environments[false].stacks == 3)
	var workflow = preload("res://icons_tcg/scripts/editor/card_save_workflow.gd")
	check("edited weather saves through actual core workflow", workflow.save_core(authored, "user://odd_weather.tres") == OK)
	var reopened: CardDefinition = load("user://odd_weather.tres")
	check("reopened core weather retains its authored split totals", SpecialResolver.effect_profile(reopened).damage == 3 and SpecialResolver.effect_profile(reopened).stacks == 3)
	check("requested flavored titles exist with explicit tier metadata", (load("res://shared/data/decks/odd/named_misha.tres") as DeckDefinition).deck_name == "ODD - Misha's Healers" and (load("res://shared/data/decks/odd/named_ram.tres") as DeckDefinition).deck_name == "ODD - Ram's Frostborn")
	mm._resolve_environment_upkeep(false)
	check("odd first pulse is larger half", enemy.current_hp == before - 2 and enemy.element_stacks.get(Constants.ElementType.FIRE, 0) == 2)
	board.finish_environment_upkeep(true)
	check("other side upkeep cannot expire weather", board.environments[false].turns_remaining == 2)
	board.finish_environment_upkeep(false)
	mm._resolve_environment_upkeep(false)
	check("odd second pulse preserves full totals", enemy.current_hp == before - 3 and enemy.element_stacks.get(Constants.ElementType.FIRE, 0) == 3)
	board.finish_environment_upkeep(false)
	check("weather expires after two affected upkeeps", board.environments[false].is_empty())
	cast(&"mg_special_blizzard", board, false)
	var weather_id: String = board.environments[true].id
	cast(&"il_special_shield_wall", board)
	check("Shield Wall leaves independent weather", board.environments[true].id == weather_id and not board.board_auras[true].is_empty())
	cast(&"mg_special_arcane_barrier", board)
	check("Barrier replaces own weather", board.side_is_protected(true) and board.environments[false].is_empty())
	check("Barrier blocks friendly and enemy targeting and attacks", not ally.is_targetable_by(true) and not ally.is_targetable_by(false) and not ally.can_attack() and board.has_face_blocker(true))
	var pools := [ally.current_hp, ally.current_shield, board.player_hp, board.player_shield]
	ally.take_damage(100)
	ally.take_true_damage(100)
	board.damage_player(true, 100)
	board.damage_player(true, 100, true)
	ally.apply_element_stack(Constants.ElementType.POISON, 3)
	check("Barrier protects all damage pools and new pips", pools == [ally.current_hp, ally.current_shield, board.player_hp, board.player_shield] and ally.element_stacks.is_empty())
	var late := body()
	board.place_creature(late, Constants.BoardRow.FRONT, 2, true)
	check("late spawn inherits protected side", late.environment_protected and not late.can_attack())
	var unchanged: Dictionary = board.environments[true].duplicate(true)
	var rng: int = board.match_rng.state
	var blocked := cast(&"mg_special_firestorm", board, false)
	check("opposing Firestorm cannot replace Barrier or consume RNG", not blocked.environment_installed and board.environments[true] == unchanged and board.match_rng.state == rng)
	var spores := cast(&"sl_special_blight_spores", board, false)
	check("Barrier blocks Blight harm and drain but preserves caster gain", int(spores.enemy_sp_penalty) == 0 and int(spores.ally_sp_bonus) == 1 and ally.element_stacks.is_empty() and ally.current_hp == pools[0])
	cast(&"mg_special_arcane_barrier", board, false)
	check("both sides can independently hold Barrier", board.side_is_protected(true) and board.side_is_protected(false))
	board.finish_environment_upkeep(true)
	check("Barrier remains through first owner upkeep", board.side_is_protected(true) and board.environments[false].turns_remaining == 2)
	board.finish_environment_upkeep(true)
	check("Barrier expires only on its second owner upkeep", not board.side_is_protected(true) and board.side_is_protected(false) and not late.environment_protected)
	board.finish_environment_upkeep(false)
	board.finish_environment_upkeep(false)
	var isolated := body()
	var arcs := TCGBoardState.new()
	arcs.match_rng.seed = 1245
	arcs.place_creature(isolated, Constants.BoardRow.FRONT, 0, true)
	var arc_manager := manager(arcs)
	isolated.current_shield = 3
	isolated.apply_element_stack(Constants.ElementType.STORM, 3)
	rng = arcs.match_rng.state
	arc_manager._resolve_storm_arc(isolated)
	check("isolated consumption shocks self shield first without RNG", isolated.current_shield == 2 and isolated.current_hp == 30 and arcs.match_rng.state == rng)
	EffectElements.decay_all_stacks(isolated)
	var prior: int = isolated.current_shield
	isolated.regenerate_shields(1)
	check("remaining Storm pips still disrupt shield recharge", int(isolated.element_stacks.get(Constants.ElementType.STORM, 0)) == 2 and isolated.current_shield == maxi(0, prior - 2))
	var left := body()
	var center := body()
	var right := body()
	var adjacent := TCGBoardState.new()
	adjacent.place_creature(left, Constants.BoardRow.FRONT, 0, true)
	adjacent.place_creature(center, Constants.BoardRow.FRONT, 1, true)
	adjacent.place_creature(right, Constants.BoardRow.FRONT, 2, true)
	var neighbor_manager := manager(adjacent)
	center.apply_element_stack(Constants.ElementType.STORM, 1)
	adjacent.match_rng.seed = 18
	var expected := RandomNumberGenerator.new()
	expected.seed = adjacent.match_rng.seed
	expected.state = adjacent.match_rng.state
	var index: int = expected.randi() % 2
	neighbor_manager._resolve_storm_arc(center)
	check("arc picks only one adjacent neighbor with match RNG", center.current_hp == 30 and left.current_hp == (29 if index == 0 else 30) and right.current_hp == (29 if index == 1 else 30) and adjacent.match_rng.state == expected.state)
	check("arc does not add or recursively consume neighbor pips", left.element_stacks.is_empty() and right.element_stacks.is_empty())
	adjacent.remove_from_board(left)
	adjacent.remove_from_board(right)
	var gap := body()
	adjacent.place_creature(gap, Constants.BoardRow.FRONT, 3, true)
	rng = adjacent.match_rng.state
	neighbor_manager._resolve_storm_arc(center)
	check("arc cannot jump a physical slot gap", center.current_hp == 29 and gap.current_hp == 30 and adjacent.match_rng.state == rng)
	center.element_stacks.clear()
	rng = adjacent.match_rng.state
	var hp_before: int = center.current_hp
	neighbor_manager._resolve_storm_arc(center)
	check("zero pips produce no shock or RNG", center.current_hp == hp_before and adjacent.match_rng.state == rng)
	center.apply_element_stack(Constants.ElementType.STORM, 1)
	center.environment_protected = true
	neighbor_manager._resolve_storm_arc(center)
	check("Barrier pauses existing Storm shocks", center.current_hp == hp_before and adjacent.match_rng.state == rng)
	center.environment_protected = false
	center.storm_regen_tax = 8
	adjacent.remove_from_board(center)
	check("leaving the board clears captured recharge tax", center.storm_regen_tax == 0)
	adjacent.place_creature(center, Constants.BoardRow.BACK, 1, true)
	hp_before = center.current_hp
	neighbor_manager._resolve_storm_arc(center)
	check("arc cannot cross rows or sides", center.current_hp == hp_before - 1 and gap.current_hp == 30)
	var one: Dictionary = {"id": "mg_special_firestorm", "name": "Odd weather", "caster_side": true, "turns_remaining": 1, "damage": 1, "stacks": 1, "element": int(Constants.ElementType.FIRE), "attack_type": int(Constants.AttackType.SPELL)}
	board.set_environment(false, one)
	rng = board.match_rng.state
	mm._resolve_environment_upkeep(false)
	check("zero second half neither damages nor advances RNG", board.match_rng.state == rng)
	var factor = preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var checkpoint_manager: TCGMatchManager = factor.fixture()
	factor.free()
	cast(&"mg_special_thunderstorm", checkpoint_manager.board_state)
	cast(&"mg_special_arcane_barrier", checkpoint_manager.board_state)
	checkpoint_manager.pending_sp_penalty[false] = 1
	var codec := Codec.new()
	var saved: Dictionary = codec.snapshot(checkpoint_manager)
	check("environment checkpoint captures", saved.ok)
	if saved.ok:
		var restored: Dictionary = codec.restore(saved.state)
		check("checkpoint restores both environments and denial alias", restored.ok and restored.manager.board_state.side_is_protected(true) and restored.manager.board_state.environments[false].get("id", "") == "mg_special_thunderstorm" and restored.manager.board_state.pending_sp_penalty[false] == 1)
		if restored.ok: restored.manager.free()
	var view: Dictionary = checkpoint_manager.board_state.build_side_view(true, false, func(_card: TCGCardInstance) -> int: return 1)
	var display := TCGBoardState.new()
	display.apply_display_side(false, view)
	check("public environment view remaps recipient side and protection", display.side_is_protected(false) and display.environments[false].caster_side == false and not display.get_all_creatures(false).is_empty() and display.get_all_creatures(false)[0].environment_protected)
	checkpoint_manager.board_state.environments[false].damage = 101
	checkpoint_manager.board_state.environments[false].stacks = 101
	var authored_large: Dictionary = codec.snapshot(checkpoint_manager)
	check("custom nonnegative weather totals retain the authoring range", authored_large.ok)
	checkpoint_manager.board_state.environments[true].turns_remaining = 0
	var malformed: Dictionary = codec.snapshot(checkpoint_manager)
	check("malformed environment duration fails closed", not malformed.ok or not codec.restore(malformed.state).ok)
	checkpoint_manager.free()
	var continuation_factory = preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var continuation: TCGMatchManager = continuation_factory.fixture()
	for slot: int in [1, 3]:
		continuation.board_state.place_creature(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_royal_guard"), false), Constants.BoardRow.FRONT, slot, false)
	continuation.board_state.get_front_row(false)[2].apply_element_stack(Constants.ElementType.STORM, 3)
	cast(&"mg_special_thunderstorm", continuation.board_state)
	var before_continuation: Dictionary = codec.snapshot(continuation)
	check("active weather continuation captures", before_continuation.ok)
	if before_continuation.ok:
		var resumed: Dictionary = codec.restore(before_continuation.state)
		check("active weather continuation restores", resumed.ok)
		if resumed.ok:
			var resumed_manager: TCGMatchManager = resumed.manager
			for active: TCGMatchManager in [continuation, resumed_manager]:
				active._resolve_environment_upkeep(false)
				for affected: TCGCardInstance in active.board_state.get_all_creatures(false): active._resolve_storm_arc(affected)
				active.board_state.finish_environment_upkeep(false)
			var uninterrupted: Dictionary = codec.snapshot(continuation)
			var continued: Dictionary = codec.snapshot(resumed_manager)
			check("weather and random neighbour arcs continue identically after restore", uninterrupted.ok and continued.ok and continuation_factory.comparable(uninterrupted.state) == continuation_factory.comparable(continued.state))
			resumed_manager.free()
	continuation.free()
	continuation_factory.free()
	var econ_factory = preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var economy: TCGMatchManager = econ_factory.fixture()
	econ_factory.free()
	economy.board_state.get_hand(true).clear()
	for index_copy: int in range(2): economy.board_state.get_hand(true).append(special(&"sl_special_blight_spores"))
	economy.active_spawn_points = 20
	economy.pending_sp_penalty = {true: 0, false: 0}
	var initial_received: int = int(economy.spawn_points_received_total[true])
	var plan: Array[Dictionary] = AIPlayScorer.score_play_actions(economy.board_state, economy.board_state.get_hand(true), 20, 0, Constants.AIPersonalityMode.CONTROL, 4, true)
	check("one plan cannot waste two Blight copies", plan.filter(func(action: Dictionary) -> bool: return action.get("card") != null and action.card.definition.id == &"sl_special_blight_spores").size() <= 1)
	check("first Blight commits", economy.request_play_special(0, null))
	check("Blight books one tax and one immediate caster gain", economy.pending_sp_penalty[false] == 1 and int(economy.spawn_points_received_total[true]) == initial_received + 1)
	var held: Dictionary = AIPlayScorer._score_special(economy.board_state.get_hand(true)[0], 0, economy.board_state, Constants.AIPersonalityMode.CONTROL)
	check("AI conserves another pending Blight", held.is_empty())
	check("human overlapping Blight remains legal", economy.request_play_special(0, null))
	check("overlap keeps one tax but both caster gains", economy.pending_sp_penalty[false] == 1 and int(economy.spawn_points_received_total[true]) == initial_received + 2)
	economy.pending_sp_penalty[false] = 0
	var again: Dictionary = AIPlayScorer._score_special(special(&"sl_special_blight_spores"), 0, economy.board_state, Constants.AIPersonalityMode.CONTROL)
	check("AI can extend denial after the next refresh consumes it", not again.is_empty())
	cast(&"mg_special_arcane_barrier", economy.board_state, false)
	var gain_before: int = int(economy.spawn_points_received_total[true])
	economy.board_state.get_hand(true).append(special(&"sl_special_blight_spores"))
	check("Blight into opposing Barrier remains a legal resource gain", economy.request_play_special(0, null) and economy.pending_sp_penalty[false] == 0 and int(economy.spawn_points_received_total[true]) == gain_before + 1)
	var own_barrier: Dictionary = cast(&"mg_special_arcane_barrier", economy.board_state)
	economy.board_state.get_hand(true).append(special(&"mg_special_firestorm"))
	var before_rng: int = economy.board_state.match_rng.state
	check("Barrier rejects outgoing damage admission without RNG", Validation.special(economy.board_state, true, 0, 20, null, null) == null and economy.board_state.match_rng.state == before_rng)
	economy.board_state.get_hand(true).append(special(&"gg_special_feast_of_champions"))
	check("Barrier blocks offensive HEAL conversion too", Validation.special(economy.board_state, true, 1, 20, null, null) == null)
	var detached := body(false)
	detached.apply_damage_over_time(Constants.ElementType.POISON, 7, 2, "Noxmist", "special")
	detached.tick_damage_over_time(true)
	check("protected caster pauses sourced damage-over-time without extending its clock", detached.current_hp == 30 and detached.damage_over_time_effects[0].turns_remaining == 1)
	var protected_body: TCGCardInstance = economy.board_state.get_all_creatures(true)[0]
	protected_body.apply_damage_over_time(Constants.ElementType.FIRE, 9, 2, "Fixture", "special")
	var protected_hp: int = protected_body.current_hp
	var protected_player_hp: int = economy.board_state.player_hp
	economy.board_state.get_deck(true).clear()
	economy.current_turn = 4
	economy.is_player_turn = true
	economy.remote_player_one = true
	economy.board_state.finish_environment_upkeep(true)
	economy._execute_draw_phase()
	check("second upkeep blocks damage-over-time and exhaustion before expiring into PLAY", protected_body.current_hp == protected_hp and economy.board_state.player_hp == protected_player_hp and not economy.board_state.side_is_protected(true) and economy.current_phase == Constants.TurnPhase.PLAY)
	economy.free()
	mm.free()
	arc_manager.free()
	neighbor_manager.free()
	print("TCG ENVIRONMENTS: %d checks; %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
