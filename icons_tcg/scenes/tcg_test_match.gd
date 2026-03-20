## TCGTestMatch — test scene that runs an automated match to verify engine logic.
## Sets up player deck vs AI opponent with ALL_IN personality at tier 2.
## Logs all match events to verify correctness.
extends Node

var match_manager: TCGMatchManager = null

func _ready() -> void:
	# Load test resources.
	var player_deck: DeckDefinition = load("res://icons_tcg/data/test/test_player_deck.tres")
	var opponent_deck: DeckDefinition = load("res://icons_tcg/data/test/test_opponent_deck.tres")
	var ai_personality: AIPersonality = load("res://icons_tcg/data/test/test_ai_personality.tres")

	if player_deck == null or opponent_deck == null or ai_personality == null:
		push_warning("TCGTestMatch: failed to load test resources")
		return

	_log("=== Icons TCG Test Match ===")
	_log("Player deck: %s (%d cards)" % [player_deck.deck_name, player_deck.card_ids.size()])
	_log("Opponent deck: %s (%d cards)" % [opponent_deck.deck_name, opponent_deck.card_ids.size()])
	_log("AI personality: %s (tier %d)" % [ai_personality.personality_id, ai_personality.difficulty_tier])

	# Create match manager.
	match_manager = TCGMatchManager.new()
	add_child(match_manager)

	# Connect signals.
	match_manager.match_started.connect(_on_match_started)
	match_manager.turn_started.connect(_on_turn_started)
	match_manager.turn_ended.connect(_on_turn_ended)
	match_manager.match_ended.connect(_on_match_ended)
	match_manager.card_drawn.connect(_on_card_drawn)
	match_manager.card_played_on_board.connect(_on_card_played)
	match_manager.combat_resolved.connect(_on_combat_resolved)
	match_manager.card_destroyed.connect(_on_card_destroyed)

	# Set up match (no player controller = automated mode).
	var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]
	match_manager.setup_match(player_deck, opponent_deck, ai_personality, season_filter)

	# Run test validations before starting.
	_validate_heal_resolver()
	_validate_board_type_vectors()
	_validate_effect_system()

	# Start the match.
	_log("\n--- Starting match ---")
	match_manager.start_match()

func _validate_heal_resolver() -> void:
	_log("\n--- Heal Resolver Validation ---")
	# Heal on Living = positive.
	var heal_living: int = HealResolver.resolve_heal(10, Constants.LivingType.LIVING, false)
	_log("Heal(10) on Living: %d (expected 10)" % heal_living)
	assert(heal_living == 10, "Heal on Living should be positive")

	# Heal on Undead = negative (damage).
	var heal_undead: int = HealResolver.resolve_heal(10, Constants.LivingType.UNDEAD, false)
	_log("Heal(10) on Undead: %d (expected -10)" % heal_undead)
	assert(heal_undead == -10, "Heal on Undead should be negative")

	# Heal on Mech = zero.
	var heal_mech: int = HealResolver.resolve_heal(10, Constants.LivingType.MECH, false)
	_log("Heal(10) on Mech: %d (expected 0)" % heal_mech)
	assert(heal_mech == 0, "Heal on Mech should be zero")

	# Repair on Mech = positive.
	var repair_mech: int = HealResolver.resolve_heal(10, Constants.LivingType.MECH, true)
	_log("Repair(10) on Mech: %d (expected 10)" % repair_mech)
	assert(repair_mech == 10, "Repair on Mech should be positive")

	# Repair on Living = zero.
	var repair_living: int = HealResolver.resolve_heal(10, Constants.LivingType.LIVING, true)
	_log("Repair(10) on Living: %d (expected 0)" % repair_living)
	assert(repair_living == 0, "Repair on Living should be zero")

	_log("Heal resolver: ALL PASSED")

func _validate_board_type_vectors() -> void:
	_log("\n--- Board Type Vector Validation ---")
	var test_board: TCGBoardState = TCGBoardState.new()

	# Add a Living card.
	var living_def: CardDefinition = CardDatabase.get_card(&"scraphopper")
	var undead_def: CardDefinition = CardDatabase.get_card(&"bonewraith")
	var mech_def: CardDefinition = CardDatabase.get_card(&"chrome_sentinel")

	if living_def and undead_def and mech_def:
		var c1: TCGCardInstance = TCGCardInstance.from_definition(living_def, true)
		var c2: TCGCardInstance = TCGCardInstance.from_definition(undead_def, true)
		var c3: TCGCardInstance = TCGCardInstance.from_definition(mech_def, true)
		test_board.player_board.append(c1)
		test_board.player_board.append(c2)
		test_board.player_board.append(c3)

		var vec: Vector3i = test_board.get_board_type_vector(true)
		_log("Board type vector [L=%d, U=%d, M=%d] (expected [1, 1, 1])" % [vec.x, vec.y, vec.z])
		assert(vec == Vector3i(1, 1, 1), "Type vector should be [1, 1, 1]")
		_log("Board type vectors: PASSED")
	else:
		_log("Board type vectors: SKIPPED (missing card data)")

func _validate_effect_system() -> void:
	_log("\n--- Effect System Validation ---")
	var test_board: TCGBoardState = TCGBoardState.new()

	var living_def: CardDefinition = CardDatabase.get_card(&"scraphopper")
	var undead_def: CardDefinition = CardDatabase.get_card(&"bonewraith")
	var mech_def: CardDefinition = CardDatabase.get_card(&"chrome_sentinel")

	if not living_def or not undead_def or not mech_def:
		_log("Effect system: SKIPPED (missing card data)")
		return

	var healer: TCGCardInstance = TCGCardInstance.from_definition(living_def, true)
	var undead_target: TCGCardInstance = TCGCardInstance.from_definition(undead_def, false)
	var mech_target: TCGCardInstance = TCGCardInstance.from_definition(mech_def, false)

	test_board.player_board.append(healer)
	test_board.opponent_board.append(undead_target)
	test_board.opponent_board.append(mech_target)

	# Test heal on undead (should damage).
	var heal_effect: Dictionary = {"type": "heal", "base_power": 5, "target_type": "single"}
	var heal_result: Dictionary = EffectResolver.resolve_effect(heal_effect, healer, undead_target, test_board)
	_log("Heal(5) on Undead: success=%s, amount=%d" % [heal_result["success"], heal_result["actual_amount"]])
	assert(heal_result["success"], "Heal on Undead should succeed (as damage)")

	# Test repair on mech (should heal).
	mech_target.current_hp -= 5  # Damage the mech first.
	var repair_effect: Dictionary = {"type": "repair", "base_power": 5, "target_type": "single"}
	var repair_result: Dictionary = EffectResolver.resolve_effect(repair_effect, healer, mech_target, test_board)
	_log("Repair(5) on Mech: success=%s, amount=%d" % [repair_result["success"], repair_result["actual_amount"]])
	assert(repair_result["success"], "Repair on Mech should succeed")

	# Test repair on undead (should fail).
	var repair_undead: Dictionary = EffectResolver.resolve_effect(repair_effect, healer, undead_target, test_board)
	_log("Repair(5) on Undead: success=%s" % repair_undead["success"])
	assert(not repair_undead["success"], "Repair on Undead should fail")

	# Test steal.
	var steal_effect: Dictionary = {"type": "steal", "base_power": 0, "target_type": "single"}
	var steal_result: Dictionary = EffectResolver.resolve_effect(steal_effect, healer, undead_target, test_board)
	_log("Steal Undead: success=%s, is_stolen=%s, controller_is_player=%s" % [
		steal_result["success"], undead_target.is_stolen, undead_target.controller_is_player
	])
	assert(steal_result["success"], "Steal should succeed")
	assert(undead_target.is_stolen, "Card should be marked stolen")
	assert(undead_target.controller_is_player, "Controller should have flipped to player")

	_log("Effect system: ALL PASSED")

# ---------------------------------------------------------------------------
# Signal handlers (logging)
# ---------------------------------------------------------------------------

func _on_match_started() -> void:
	_log("Match started!")
	_log("Player hand: %d cards, Opponent hand: %d cards" % [
		match_manager.board_state.player_hand.size(),
		match_manager.board_state.opponent_hand.size()
	])

func _on_turn_started(turn_num: int, is_player: bool) -> void:
	var side: String = "Player" if is_player else "AI"
	_log("\n--- Turn %d (%s) ---" % [turn_num, side])
	_log("  Player board: %d | hand: %d | draw: %d" % [
		match_manager.board_state.player_board.size(),
		match_manager.board_state.player_hand.size(),
		match_manager.player_draw_pile.size()
	])
	_log("  Opponent board: %d | hand: %d | draw: %d" % [
		match_manager.board_state.opponent_board.size(),
		match_manager.board_state.opponent_hand.size(),
		match_manager.opponent_draw_pile.size()
	])

func _on_turn_ended() -> void:
	pass

func _on_match_ended(result: String) -> void:
	_log("\n=== Match Result: %s ===" % result.to_upper())
	_log("Total turns: %d" % match_manager.current_turn)
	_log("Player graveyard: %d cards" % match_manager.board_state.player_graveyard.size())
	_log("Opponent graveyard: %d cards" % match_manager.board_state.opponent_graveyard.size())

	# Verify board type vectors at end of match.
	var player_vec: Vector3i = match_manager.board_state.get_board_type_vector(true)
	var opp_vec: Vector3i = match_manager.board_state.get_board_type_vector(false)
	_log("Final player board types: [L=%d, U=%d, M=%d]" % [player_vec.x, player_vec.y, player_vec.z])
	_log("Final opponent board types: [L=%d, U=%d, M=%d]" % [opp_vec.x, opp_vec.y, opp_vec.z])

	_log("\n=== Test Match Complete ===")

func _on_card_drawn(card: TCGCardInstance, is_player: bool) -> void:
	var side: String = "Player" if is_player else "AI"
	_log("  %s draws: %s (%s)" % [side, card.definition.card_name,
		Constants.LivingType.keys()[card.definition.living_type]])

func _on_card_played(card: TCGCardInstance, is_player: bool) -> void:
	var side: String = "Player" if is_player else "AI"
	_log("  %s plays: %s (ATK:%d DEF:%d HP:%d)" % [
		side, card.definition.card_name,
		card.current_attack, card.current_defense, card.current_hp
	])

func _on_combat_resolved(attacker: TCGCardInstance, defender: TCGCardInstance, damage: int) -> void:
	_log("  Combat: %s attacks %s for %d damage (HP: %d→%d)" % [
		attacker.definition.card_name, defender.definition.card_name,
		damage, defender.current_hp + damage, defender.current_hp
	])

func _on_card_destroyed(card: TCGCardInstance) -> void:
	_log("  DESTROYED: %s → graveyard" % card.definition.card_name)

func _log(msg: String) -> void:
	push_warning(msg)
