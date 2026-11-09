extends Node
const Coordinator = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
class FixtureBattle:
	extends Node
	var match_manager: TCGMatchManager
	var _sandbox_engaged := false
var failures := 0
var rewards := 0

func check(label: String, value: bool) -> void:
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func run() -> void:
	ProfileMgr.create_profile("TCG recovery fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var deck := DeckDefinition.new()
	deck.deck_name = "Recovery fixture"
	for i in 30: deck.card_ids.append(&"tf_scraphopper")
	var fixture := FixtureBattle.new()
	add_child(fixture)
	fixture.match_manager = TCGMatchManager.new()
	fixture.add_child(fixture.match_manager)
	fixture.match_manager.setup_match(deck, deck, AIPersonality.new(), [], false, 12345)
	fixture.match_manager.player_goes_first = true
	fixture.match_manager.start_match()
	var closed := Coordinator.new()
	closed.attach(fixture, {})
	closed.request_checkpoint()
	closed.close()
	await get_tree().process_frame
	check("closed coordinator cannot restart queued writer", not closed._writer.has_work())
	var coordinator := Coordinator.new()
	coordinator.attach(fixture, {"mode": "quickplay", "player_deck": Coordinator.deck_data(deck), "opponent_deck": Coordinator.deck_data(deck), "player_guild": 0, "opponent_guild": 1, "season_filter": []})
	coordinator.request_checkpoint()
	var stale_generation: int = coordinator._request_generation
	check("human PLAY checkpoint writes", coordinator.checkpoint())
	check("fresh durable barrier acknowledges queued autosave", not coordinator._pending and coordinator._request_generation > stale_generation)
	coordinator._flush_deferred(stale_generation)
	check("stale autosave does not restart worker", not coordinator._writer.has_work())
	coordinator.request_checkpoint()
	var new_generation: int = coordinator._request_generation
	coordinator._flush_deferred(stale_generation)
	check("stale callback preserves newer autosave", coordinator._pending and coordinator._request_generation == new_generation)
	coordinator._flush_deferred(new_generation)
	check("new autosave still submits", coordinator._writer.has_work())
	check("new autosave drains durably", coordinator._drain())
	var submitted_before: int = coordinator.autosave_totals.submitted
	# Completion before its deferred UI repaint: both requests must precede one capture.
	coordinator.request_checkpoint()
	coordinator.request_checkpoint.call_deferred()
	await wait_for_autosave(coordinator)
	check("completion before deferred repaint coalesces into one job", coordinator.autosave_totals.submitted == submitted_before + 1)
	submitted_before = int(coordinator.autosave_totals.submitted)
	# Already queued repaint before completion is the opposite signal ordering.
	coordinator.request_checkpoint.call_deferred()
	coordinator.request_checkpoint()
	await wait_for_autosave(coordinator)
	check("queued repaint before completion coalesces into one job", coordinator.autosave_totals.submitted == submitted_before + 1)
	check("autosave waits only one scheduling frame", int(coordinator.last_autosave_timings_us.scheduling_frames) == 1)
	# A real mutation after handoff still needs another fresh snapshot and durable job.
	coordinator.request_checkpoint()
	coordinator._flush_deferred(coordinator._request_generation)
	submitted_before = int(coordinator.autosave_totals.submitted)
	fixture.match_manager.current_turn += 1
	coordinator.request_checkpoint()
	await wait_for_autosave(coordinator)
	var changed: Dictionary = Coordinator.restore_payload(Coordinator.read_current().session.payload)
	check("mutation after handoff submits a fresh job", coordinator.autosave_totals.submitted == submitted_before + 1 and changed.get("ok", false) and changed.manager.current_turn == fixture.match_manager.current_turn)
	if changed.get("ok", false): changed.manager.free()
	var original_profile := str(ProfileMgr.get_profile_id())
	coordinator.request_checkpoint()
	submitted_before = int(coordinator.autosave_totals.submitted)
	ProfileMgr.create_profile("Deferred profile switch", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var other_profile := str(ProfileMgr.get_profile_id())
	await wait_for_autosave(coordinator)
	check("profile change blocks queued save without publishing to new profile", coordinator.autosave_totals.submitted == submitted_before and not Coordinator.read_current().get("found", false))
	check("original recovery profile returns", ProfileMgr.switch_profile(original_profile))
	ProfileMgr.delete_profile(other_profile)
	var saved: Dictionary = Coordinator.read_current()
	check("committed checkpoint discoverable", saved.get("found", false))
	var original_hand := fixture.match_manager.board_state.player_hand.size()
	var original_rng := fixture.match_manager.board_state.match_rng.state
	fixture.free()
	var menu: TCGMainController = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._resume_saved_match()
	await get_tree().process_frame
	await get_tree().process_frame
	var battle: CardBattleController = menu._battle_instance
	check("menu mounts real restored battle", is_instance_valid(battle) and battle.recovery_session != null)
	if battle == null:
		AudioMgr.request_quit(1)
		return
	check("resume does not redeal or reroll", battle.match_manager.board_state.player_hand.size() == original_hand and battle.match_manager.board_state.match_rng.state == original_rng)
	check("resume bypasses opening and starts paused", battle._opening_presentation == null and is_instance_valid(battle._pause_overlay) and battle.match_manager.is_local_paused())
	await wait_for_autosave(battle.recovery_session)
	var requests_before: int = battle.recovery_session.autosave_totals.requests
	battle._results._on_face_hits_finished()
	await get_tree().process_frame
	await get_tree().process_frame
	check("face presentation retirement repaints without save request", battle.recovery_session.autosave_totals.requests == requests_before)
	submitted_before = int(battle.recovery_session.autosave_totals.submitted)
	battle._refresh_presentation_only()
	battle._refresh_all()
	await get_tree().process_frame
	await wait_for_autosave(battle.recovery_session)
	check("genuine refresh upgrades queued cosmetic repaint", battle.recovery_session.autosave_totals.submitted == submitted_before + 1)
	submitted_before = int(battle.recovery_session.autosave_totals.submitted)
	battle._refresh_all()
	battle._refresh_presentation_only()
	await get_tree().process_frame
	await wait_for_autosave(battle.recovery_session)
	check("cosmetic repaint preserves queued genuine save intent", battle.recovery_session.autosave_totals.submitted == submitted_before + 1)
	var store = battle.recovery_session.store
	var temporary: String = store._path((battle.recovery_session.revision + 1) % 2) + ".tmp"
	DirAccess.make_dir_recursive_absolute(temporary)
	battle._close_pause_overlay()
	battle.match_manager.current_turn += 1 # force a changed payload past semantic no-op
	battle.recovery_session.request_checkpoint()
	await get_tree().process_frame
	await get_tree().process_frame
	for frame in 120:
		if is_instance_valid(battle._recovery_dialog): break
		await get_tree().process_frame
	check("scheduled write failure pauses and offers visible retry", battle.match_manager.is_local_paused() and is_instance_valid(battle._recovery_dialog) and battle._recovery_dialog.visible)
	var first_warning := battle._recovery_dialog
	battle.recovery_session.request_checkpoint()
	await get_tree().process_frame
	check("repeated failed autosave does not duplicate warning", battle._recovery_dialog == first_warning)
	battle.recovery_session.request_checkpoint()
	var failed_generation: int = battle.recovery_session._request_generation
	battle._save_and_return()
	check("failed synchronous barrier preserves queued retry", battle.recovery_session._pending and battle.recovery_session._request_generation == failed_generation)
	check("save failure stays mounted and visible", menu._battle_instance == battle and is_instance_valid(battle._recovery_dialog) and battle._recovery_dialog.visible)
	DirAccess.remove_absolute(temporary)
	battle._retry_checkpoint_save()
	await get_tree().process_frame
	check("Retry Save clears storage error and retains pause", battle.recovery_session.write_error.is_empty() and battle.match_manager.is_local_paused())
	battle._close_pause_overlay()
	battle.match_manager.is_player_turn = false
	battle.recovery_session.request_checkpoint()
	await get_tree().process_frame
	await get_tree().process_frame
	check("unsupported opponent boundary does not raise save warning", not battle.match_manager.is_local_paused() and not is_instance_valid(battle._recovery_dialog))
	battle.match_manager.is_player_turn = true
	battle._save_and_return()
	await get_tree().process_frame
	check("Save & Return preserves checkpoint and returns menu", menu._battle_instance == null and Coordinator.read_current().get("found", false))
	menu._resume_saved_match()
	await get_tree().process_frame
	await get_tree().process_frame
	battle = menu._battle_instance
	var before_balance := CurrencyMgr.get_currency("doubloons")
	var before_streak := StatsMgr.get_current_win_streak()
	battle._close_pause_overlay()
	var held_presentation := {"held": true}
	battle._results._face_hit_lifecycle.effects_active = func() -> bool: return held_presentation.held
	battle._results._face_hit_lifecycle.start()
	battle.match_manager.concede(false)
	battle._on_match_ended("victory")
	await get_tree().process_frame
	await get_tree().process_frame
	var terminal_record: Dictionary = Coordinator.read_current()
	check("presentation wait retains durable terminal and coalesces callbacks", terminal_record.get("found", false) and terminal_record.session.context.has("terminal") and battle._terminal_result_presenting)
	check("terminal result blocks replacement including non-Quickplay launch", not menu._allow_new_recovery_match({}, false))
	var pending_dialog := menu.get_node_or_null("PendingMatchSettlement") as StyledConfirmDialog
	check("terminal result offers finish without discard", pending_dialog != null and not pending_dialog._alt_button.visible and pending_dialog._ok_button.text == "Finish Match")
	if pending_dialog != null: pending_dialog.queue_free()
	var terminal: Dictionary = terminal_record.session.context.terminal
	var frozen_reward := int(terminal.reward)
	var session_id := str(terminal_record.session.session_id)
	var currency_temporary := ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE) + ".tmp"
	DirAccess.make_dir_recursive_absolute(currency_temporary)
	held_presentation.held = false
	await get_tree().process_frame
	await get_tree().process_frame
	check("no-spin result preview defers profile write", CurrencyMgr.get_currency("doubloons") == before_balance and StatsMgr.get_current_win_streak() == before_streak)
	battle._post_game._on_action_pressed()
	check("partial settlement preserves terminal recovery and visible retry", Coordinator.read_current().get("found", false) and is_instance_valid(battle._recovery_dialog) and battle._recovery_dialog.visible)
	check("failed transaction does not publish stats", StatsMgr.get_current_win_streak() == before_streak)
	StatsMgr.record_match_result(true)
	check("legacy stats mutator cannot overwrite pending transaction", StatsMgr.get_current_win_streak() == before_streak)
	DirAccess.remove_absolute(currency_temporary)
	# Recreate the actual menu/controller as after interruption. The pending journal
	# may already contain stats and receipt after-images; the currency file is older.
	menu.queue_free()
	await get_tree().process_frame
	menu = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._resume_saved_match()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	battle = menu._battle_instance
	check("pending terminal resumes to results without opening", is_instance_valid(battle) and battle._post_game.visible and battle._opening_presentation == null)
	check("journal recovery applies exactly one reward and result", CurrencyMgr.get_currency("doubloons") == before_balance + frozen_reward and StatsMgr.get_current_win_streak() == before_streak + 1)
	check("recovered no-spin result retains session until Continue", Coordinator.read_current().get("found", false))
	battle._on_match_ended("victory")
	var replayed: Dictionary = Coordinator.Settlement.settle(str(ProfileMgr.get_profile_id()), session_id, terminal)
	check("receipt replay cannot duplicate payout or stats", replayed.error == OK and CurrencyMgr.get_currency("doubloons") == before_balance + frozen_reward and StatsMgr.get_current_win_streak() == before_streak + 1)
	battle._post_game._on_action_pressed()
	await get_tree().process_frame
	check("Continue retires recovery after committed payout", not Coordinator.read_current().get("found", false) and menu._battle_instance == null)
	menu.queue_free()
	await get_tree().process_frame
	# Mount a graded Campaign from an ordinary PLAY checkpoint, then interrupt its
	# terminal result before the final reel receipt and mount the pending reward UI.
	fixture = FixtureBattle.new()
	add_child(fixture)
	fixture.match_manager = TCGMatchManager.new()
	fixture.add_child(fixture.match_manager)
	fixture.match_manager.setup_match(deck, deck, AIPersonality.new(), [], false, 67890)
	fixture.match_manager.player_goes_first = true
	fixture.match_manager.start_match()
	coordinator = Coordinator.new()
	var launch := {"mode": "campaign", "campaign": {"tier": "common", "season": Constants.Season.S25, "faction": 1, "multiplier": 0.5}, "player_deck": Coordinator.deck_data(deck), "opponent_deck": Coordinator.deck_data(deck), "player_guild": 0, "opponent_guild": 1, "season_filter": []}
	coordinator.attach(fixture, launch)
	check("Campaign PLAY checkpoint commits", coordinator.checkpoint())
	fixture.free()
	menu = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._resume_saved_match()
	await get_tree().process_frame
	await get_tree().process_frame
	battle = menu._battle_instance
	check("Campaign resume restores launch tier and bypasses opening", battle != null and battle.is_campaign_mode and menu._campaign_tier_id == "common" and battle._opening_presentation == null)
	battle._close_pause_overlay()
	battle.match_manager.concede(false)
	for frame in 120:
		if battle._terminal_result_settled: break
		await get_tree().process_frame
	check("Campaign result defers progression while retaining reel recovery", StatsMgr.get_campaign_wins("common") == 0 and Coordinator.read_current().get("found", false) and battle.recovery_session.remaining_spins() == 1)
	menu.queue_free()
	await get_tree().process_frame
	var campaign_balance := CurrencyMgr.get_currency("doubloons")
	menu = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._resume_saved_match()
	for frame in 120:
		await get_tree().process_frame
		if menu._battle_instance != null and menu._battle_instance._terminal_result_settled: break
	battle = menu._battle_instance
	check("Campaign terminal resumes remaining reels without duplicate reward", battle._post_game.visible and battle.recovery_session.remaining_spins() == 1 and StatsMgr.get_campaign_wins("common") == 1 and CurrencyMgr.get_currency("doubloons") == campaign_balance)
	check("Campaign custom provider stages spin before animation", battle._post_game._slot_machine.custom_spin_provider.is_valid() and battle.recovery_session.claim_spin().get("faces", []).size() == 3 and battle.recovery_session.remaining_spins() == 0)
	battle._on_back_to_menu()
	await get_tree().process_frame
	check("Campaign recovery retires only after final spin", not Coordinator.read_current().get("found", false) and menu._battle_instance == null)
	menu.queue_free()
	await get_tree().process_frame
	print("TCG SESSION RECOVERY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func wait_for_autosave(coordinator: RefCounted) -> void:
	for frame in 1200:
		if not coordinator._pending and not coordinator._queued_again and not coordinator._writer.has_work(): return
		await get_tree().process_frame
	check("autosave queue drains within fixture bound", false)
