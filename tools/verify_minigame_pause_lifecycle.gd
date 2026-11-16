extends Node
## Real tree notifications and engine continuations in disposable user storage.
class BattleOwner:
	extends CardBattleController
	func _ready() -> void:
		add_to_group(&"minigame_back_owners")
		set_process_input(false)

var failures := 0
var tutorial_held := false
var gate_passed := false

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		push_error("Disposable profile required")
		AudioMgr.request_quit(1)
		return
	run.call_deferred()

func manager() -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for i in 30: deck.card_ids.append(&"tf_scraphopper")
	var value := TCGMatchManager.new()
	# Set up a stopped remote seat, then explicitly opt into local simulation.
	value.setup_match(deck, deck, AIPersonality.new(), [], true, 314159, true)
	value.player_goes_first = false
	value.start_match()
	value.remote_opponent = false
	value.remote_player_one = false
	add_child(value)
	return value

func pass_gate(value: TCGMatchManager) -> void:
	await value._await_action_gate()
	gate_passed = true

func run() -> void:
	check("Android Back cannot auto-quit", not get_tree().quit_on_go_back)
	var value := manager()
	var view := BattleOwner.new()
	view.match_manager = value
	add_child(view)
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	check("Back closes local gate synchronously", value.is_local_paused())
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	await get_tree().process_frame
	var overlay := view._pause_overlay
	check("Back and background mount one reachable pause", is_instance_valid(overlay) and overlay.is_inside_tree())
	var count := 0
	for child in view.find_children("*", "PauseOverlay", true, false):
		if child is PauseOverlay: count += 1
	check("Repeated notifications coalesce", count == 1)
	await get_tree().process_frame
	var nested := StyledConfirmDialog.new()
	nested.setup("Keep playing", "", "OK", "Cancel")
	overlay.add_child(nested)
	nested.canceled.connect(nested.queue_free)
	nested.popup()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await get_tree().process_frame
	await get_tree().process_frame
	check("Back dismisses only nested popup", not is_instance_valid(nested) and view._pause_overlay == overlay)
	check("Nested Back preserves game-owned pause hold", value.is_local_paused())
	value.turn_time_limit = 60.0
	value._turn_time_left = 40.0
	value._turn_timing_active = true
	value._process(2.0)
	check("Local pause freezes clock", value.get_turn_time_left() == 40.0)
	var another := Node.new()
	add_child(another)
	value.set_local_pause(another, true)
	tutorial_held = true
	value.action_gate = func() -> bool: return tutorial_held
	pass_gate(value)
	overlay.resumed.emit()
	check("Resume preserves independent pause owner", value.is_local_paused() and not gate_passed)
	another.free()
	check("Owner teardown releases only its hold", not value.is_local_paused() and not gate_passed)
	tutorial_held = false
	value.action_gate_released.emit()
	check("Tutorial release resumes composed gate", gate_passed)
	value._process(2.0)
	check("Resume restarts local clock", value.get_turn_time_left() == 38.0)
	value.remote_opponent = true
	view._show_pause_overlay()
	value._process(2.0)
	check("LAN menu never stops authoritative clock", not value.is_local_paused() and value.get_turn_time_left() == 36.0)
	view._close_pause_overlay()
	value.remote_opponent = false
	view.request_system_pause()
	view.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check("Scene exit releases hold and cancels deferred menu", not value.is_local_paused())
	value.queue_free()
	await test_rematch_gate()
	await test_timer_pause()
	print("MINIGAME PAUSE LIFECYCLE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func test_timer_pause() -> void:
	var value := manager()
	var card := CardDefinition.new()
	card.id = &"pause_fixture"
	card.card_class = Constants.CardClass.MINION
	card.hp = 20
	card.attack = 2
	card.speed = 1
	card.attack_ability = CardAbility.new()
	card.defense_ability = CardAbility.new()
	var instance := TCGCardInstance.create_from_definition(card, false)
	value.board_state.opponent_hand.clear()
	value.board_state.add_to_hand(instance, false)
	value.active_spawn_points = 10
	value.ai_action_delay = 0.05
	value._run_ai_play_phase(false)
	value.set_local_pause(self, true)
	var rng_before := value.board_state.match_rng.state
	await get_tree().create_timer(0.09).timeout
	check("Pause during already-running AI delay prevents next commit", value.board_state.opponent_hand.has(instance) and value.board_state.get_all_creatures(false).is_empty())
	check("Held AI delay preserves rules RNG", value.board_state.match_rng.state == rng_before)
	value.set_local_pause(self, false)
	await get_tree().create_timer(0.09).timeout
	check("Resume commits pending AI action", not value.board_state.opponent_hand.has(instance) and value.board_state.get_creature_count(false) == 1)
	value.concede(false)
	value.queue_free()
	await get_tree().process_frame

func test_rematch_gate() -> void:
	var value := manager()
	value.set_local_pause(self, true)
	gate_passed = false
	pass_gate(value)
	var deck := DeckDefinition.new()
	for i in 30: deck.card_ids.append(&"tf_scraphopper")
	value.setup_match(deck, deck, AIPersonality.new(), [], false, 991)
	value.set_local_pause(self, true)
	await get_tree().process_frame
	check("Rematch retires old waiter even with a new pause hold", gate_passed and value.is_local_paused())
	value.set_local_pause(self, false)
	value.queue_free()
