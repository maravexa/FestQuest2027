extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
var failures := 0
var completed := 0
var started := 0
var rejected := 0
var paced_result := {}
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func fixture(face: bool = false) -> TCGMatchManager:
	var source := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = source.fixture()
	source.free()
	manager.board_state.player_front_row[2].mesmerized_by = null
	if face:
		var target: TCGCardInstance = manager.board_state.opponent_front_row[2]
		manager.board_state.opponent_front_row[2] = null
		manager.board_state.opponent_graveyard.append(target)
		manager.board_state.mark_auras_dirty()
		manager.board_state.player_front_row[2].stance = Constants.Stance.ATTACK
		var other := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_legion_recruit"), true)
		manager.board_state.place_creature(other, Constants.BoardRow.FRONT, 0, true)
		other.creature_state = Constants.CreatureState.AWAKE
		other.prepare_for_combat()
	return manager
func observe(manager: TCGMatchManager, journal: RefCounted) -> void:
	manager.recovery_command_started.connect(func(_command: Dictionary) -> void: started += 1)
	manager.recovery_command_rejected.connect(func(_command: Dictionary) -> void: rejected += 1)
	manager.recovery_command_completed.connect(func(command: Dictionary) -> void:
		completed += 1
		var result: Dictionary = journal.capture_completed(command, manager)
		check("engine envelope replays " + command.type, result.ok)
		if not result.ok: print("JOURNAL REJECTION ", result.error)
	)
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func _run_paced(manager: TCGMatchManager, selected: Array[TCGCardInstance]) -> void:
	paced_result = await manager.request_direct_volley_paced(selected, 0.01)
func run() -> void:
	var manager := fixture()
	var cold := Codec.new().snapshot(manager)
	for card: TCGCardInstance in manager.board_state.player_hand:
		card.has_printed_keyword_in_stance(&"UNTARGETABLE", Constants.Stance.DEFENSE)
	check("UI-warmed keyword cache has canonical snapshot parity", Journal.state_digest(cold.state) == Journal.state_digest(Codec.new().snapshot(manager).state))
	var poisoned: Dictionary = cold.state.duplicate(true)
	poisoned.cards[0].fields._printed_kw_cache = {"a": [null, null]}
	check("malformed derived keyword cache rejected", not Codec.new().restore(poisoned).ok)
	manager.turn_time_limit = 30.0
	manager._turn_time_left = 20.0
	manager._turn_timing_active = true
	var journal := Journal.new()
	check("timed baseline", journal.begin(manager).ok)
	observe(manager, journal)
	manager._process(0.25)
	manager.request_stance(true, manager.board_state.player_front_row[2], Constants.Stance.ATTACK)
	check("timed stance recorded once", completed == 1)
	manager.request_purchase_draw()
	check("rejected request emits abort but no command", rejected == 1 and completed == 1)
	manager._process(50.0)
	check("timeout plus AI continuation emits one completion", completed == 2 and manager.is_player_turn and manager.current_phase == Constants.TurnPhase.PLAY)
	var serialized: Dictionary = JSON.parse_string(JSON.stringify(journal.export_journal().payload, "", true, true))
	var resumed := Journal.new()
	check("import verified tape for further commands", resumed.resume(serialized).ok)
	manager.recovery_command_completed.disconnect(manager.recovery_command_completed.get_connections()[0].callable)
	observe(manager, resumed)
	manager.concede(true)
	check("continued imported journal retains prefix", resumed.export_journal().payload.entries.size() == 3)
	resumed.close()
	journal.close()
	manager.free()
	# The new transaction must preserve every hit, including hits after lethal damage.
	manager = fixture(true)
	manager.board_state.opponent_hp = 1
	var first: TCGCardInstance = manager.board_state.player_front_row[0]
	var second: TCGCardInstance = manager.board_state.player_front_row[2]
	var selected: Array[TCGCardInstance] = [second, first]
	var hit_order := []
	manager.direct_damage_dealt.connect(func(card: TCGCardInstance, _side: bool, _amount: int, _element: int) -> void: hit_order.append(card))
	journal = Journal.new()
	check("volley baseline", journal.begin(manager).ok)
	observe(manager, journal)
	var invalid: Array[TCGCardInstance] = [first, first]
	var hp := manager.board_state.opponent_hp
	check("duplicate volley rejected before mutation", not manager.request_direct_volley(invalid).ok and manager.board_state.opponent_hp == hp)
	var legacy: TCGMatchManager = Codec.new().restore(Codec.new().snapshot(manager).state).manager
	for card: TCGCardInstance in legacy.board_state.get_all_creatures(true):
		while card.is_alive() and card.can_attack(): legacy.request_resolve_single_direct_attack(card)
	legacy._check_hp_death()
	legacy._state_revision += 1 # New transaction records its public commit revision.
	manager.action_gate = func() -> bool: return true
	var held_revision := manager._state_revision
	check("held tutorial gate rejects synchronous volley before mutation", not manager.request_direct_volley(selected).ok and manager.board_state.opponent_hp == hp and manager._state_revision == held_revision and not manager._direct_volley_active)
	manager.action_gate = Callable()
	var volley := manager.request_direct_volley(selected)
	check("all selected hits land after lethal", volley.ok and volley.ended and volley.hits >= 2 and hit_order[0] == first and hit_order.has(second) and manager.board_state.opponent_hp < 0)
	check("atomic volley preserves legacy events RNG and terminal state", Journal.state_digest(Codec.new().snapshot_terminal(manager).state) == Journal.state_digest(Codec.new().snapshot_terminal(legacy).state))
	legacy.free()
	journal.close()
	manager.free()
	# Pausing during pacing cannot let the turn clock race the committed volley.
	manager = fixture(true)
	manager.turn_time_limit = 30.0
	manager._turn_time_left = 20.0
	manager._turn_timing_active = true
	add_child(manager)
	manager.set_process(false)
	selected = [manager.board_state.player_front_row[0], manager.board_state.player_front_row[2]]
	var paused_once := [false]
	manager.direct_volley_hit_completed.connect(func(_card: TCGCardInstance) -> void:
		if not paused_once[0]:
			paused_once[0] = true
			manager.set_local_pause(self, true)
	)
	_run_paced(manager, selected)
	await get_tree().process_frame
	manager._process(30.0)
	check("mid-volley checkpoint rejected and clock held", not Codec.new().snapshot(manager).ok and manager._turn_time_left == 20.0)
	manager.set_local_pause(self, false)
	while paced_result.is_empty(): await get_tree().process_frame
	check("paced volley returns supported boundary", paced_result.ok and Codec.new().snapshot(manager).ok)
	manager.free()
	manager = fixture()
	var director := TutorialDirector.new()
	director._mm = manager
	director._lesson = TutorialLevels.get_level("tutorial_1")
	manager.scripted_opponent_deck = true
	manager.ai_max_spawns_per_turn = 2
	manager.action_gate = director._gate_held
	check("ordinary checkpoint still rejects tutorial", not Codec.new().snapshot(manager).ok)
	var tutorial := Codec.new().snapshot_tutorial(manager, "tutorial_1")
	check("authored tutorial checkpoint accepted", tutorial.ok)
	if tutorial.ok:
		var restored := Codec.new().restore(JSON.parse_string(JSON.stringify(tutorial.state, "", true, true)))
		check("tutorial restores flags detached from callback", restored.ok and restored.tutorial_id == "tutorial_1" and restored.manager.scripted_opponent_deck and restored.manager.ai_max_spawns_per_turn == 2 and not restored.manager.action_gate.is_valid())
		if restored.ok: restored.manager.free()
		var corrupt: Dictionary = tutorial.state.duplicate(true)
		corrupt.tutorial.max_spawns = 99
		check("tutorial authored drift rejected", not Codec.new().restore(corrupt).ok)
	manager.action_gate = func() -> bool: return false
	check("arbitrary gate cannot masquerade as tutorial", not Codec.new().snapshot_tutorial(manager, "tutorial_1").ok)
	director.free()
	manager.free()
	print("TCG ENGINE JOURNAL: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
