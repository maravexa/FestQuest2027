extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Menu = preload("res://mods/iconic_elements/scripts/menu.gd")
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const LegacyLibrary = preload("res://mods/iconic_elements/scripts/card_editor.gd")
const CollectionView = preload("res://mods/iconic_elements/scripts/collection_view.gd")
var failures := 0
var checks := 0

class ProbeView extends Control:
	var state: RefCounted
	var revisions: Array[int] = []
	var frames: Array[int] = []
	func refresh() -> void:
		revisions.append(int(state.revision))
		frames.append(Engine.get_process_frames())
	func _notice(_message: String, _kind: String) -> void:
		pass

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Mod presentation API: " + message)

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	ProfileMgr.create_profile("Mod Presentation API", "res://icons_tcg/data/test/test_player_deck.tres")
	ModLoader.set_mod_enabled("iconic_elements", true)
	var bar_host := Control.new()
	add_child(bar_host)
	var bar := CombatLogController.new()
	bar.show_speed_button = true
	bar_host.add_child(bar)
	bar.attach_overlay(bar_host, CombatLogController.bar_height())
	var changes: Array[int] = []
	bar.animation_speed_changed.connect(func(level: int) -> void: changes.append(level))
	for level: int in 3:
		MiniGameSettings.set_video(&"tcg", &"animation_speed", level)
		check(bar.animation_delay() == [0.0, 0.5, 1.0][level], "bar exposes the three default delays")
		check(CardBattleController.animation_delay() == bar.animation_delay(), "core and mod timing agree")
		check(bar.animation_duration(0.4) == [0.0, 0.4, 0.8][level], "animation durations follow shared speed")
		bar._speed_btn.cycle()
		check(MatchAnimation.speed_index() == posmod(level - 1, 3), "actual top-bar button cycles shared setting")
	check(not changes.is_empty(), "bar publishes speed changes for mods")
	bar_host.queue_free()
	var results := PostGameController.new()
	results.configure_reward_source({"guard": func() -> bool: return false, "spins": 7})
	add_child(results)
	results.show_results("defeat", Constants.GuildFaction.MAGES_GUILD, Constants.GuildFaction.MAGES_GUILD, 0, null, {})
	check(results._slot_machine.payout_guard.is_valid() and results._slot_machine.spin_count_override == 7, "shared results apply alternate reward hooks")
	results.configure_reward_source({})
	results.show_results("defeat", Constants.GuildFaction.MAGES_GUILD, Constants.GuildFaction.MAGES_GUILD, 0, null, {})
	check(not results._slot_machine.payout_guard.is_valid() and results._slot_machine.spin_count_override == -1, "empty reward configuration resets a reused screen to core defaults")
	results.queue_free()
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	var collection: RefCounted = load("res://mods/iconic_elements/scripts/collection_service.gd").new()
	collection.configure(catalog)
	check(collection.choose_starter(6) == OK, "fixture selects starter")
	var legacy := LegacyLibrary.new()
	check(legacy is CollectionView, "legacy library path delegates to active shared browser")
	legacy.free()
	var menu := Menu.new()
	add_child(menu)
	await get_tree().process_frame
	var decks: Array = [catalog.starter_deck(6), catalog.starter_deck(7)]
	var expected := Match.new()
	check(expected.start(catalog.cards, decks, [6, 7], 2027, 0), "reference native match starts")
	check(expected.end_turn(0), "reference ends player turn")
	expected.ai_turn()
	var actual := Match.new()
	check(actual.start(catalog.cards, decks, [6, 7], 2027, 0), "paced native match starts with identical seed")
	menu.match_state = actual
	var view := ProbeView.new()
	view.state = actual
	menu._mount_overlay(view)
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 2)
	menu._on_action({"type": "end_turn"})
	check(menu._play_pending and actual.turn == 1, "Fastest still returns control before AI executes")
	var deadline := Time.get_ticks_msec() + 10000
	while menu._play_pending and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(not menu._play_pending and actual.state_hash == expected.state_hash, "frame-paced AI reaches the same native state as synchronous reference")
	var yielded := view.frames.size() >= 2
	for index: int in range(1, view.frames.size()):
		yielded = yielded and view.frames[index] > view.frames[index - 1]
	check(yielded, "every visible AI move gets a distinct frame")
	menu._close_overlay()
	await get_tree().process_frame
	# Changing the live preference updates the pending delay to the Elements speed-3 cadence.
	var accelerated := Match.new()
	accelerated.start(catalog.cards, decks, [6, 7], 88, 0)
	menu.match_state = accelerated
	var accelerated_view := ProbeView.new()
	accelerated_view.state = accelerated
	menu._mount_overlay(accelerated_view)
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 0)
	menu._on_action({"type": "end_turn"})
	var waiting_revision: int = accelerated.revision
	await get_tree().process_frame
	check(accelerated.revision == waiting_revision, "Slow keeps the AI waiting between visible actions")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 2)
	await get_tree().create_timer(Timing.handoff_delay() + 0.2).timeout
	check(accelerated.revision > waiting_revision, "speed change applies to the current pending delay")
	menu._close_overlay()
	await get_tree().process_frame
	# Closing during Slow delay must invalidate the pending coroutine before it commits a move.
	var canceled := Match.new()
	canceled.start(catalog.cards, decks, [6, 7], 77, 0)
	menu.match_state = canceled
	var closing_view := ProbeView.new()
	closing_view.state = canceled
	menu._mount_overlay(closing_view)
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 0)
	menu._on_action({"type": "end_turn"})
	var before: int = canceled.revision
	menu._close_overlay()
	for index: int in 4:
		await get_tree().process_frame
	check(canceled.revision == before and not menu._play_pending, "closing view cancels delayed AI without another native action")
	var paused := Match.new()
	paused.start(catalog.cards, decks, [6, 7], 100, 0)
	menu.match_state = paused
	var pause_view := Battle.new()
	pause_view.configure(catalog, paused)
	menu._mount_overlay(pause_view)
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 2)
	menu._on_action({"type": "end_turn"})
	pause_view._show_pause_overlay()
	var paused_revision: int = paused.revision
	for index: int in 5:
		await get_tree().process_frame
	check(paused.revision == paused_revision and menu._play_pending, "actual PauseOverlay suspends fastest AI without committing another action")
	check(pause_view.is_presenting_actions(), "pause fixture overlaps the real opening presentation")
	# Opening presentation and pause are independent gates. Let the real coin
	# finish while paused so resuming tests pause, not an unrelated frame budget.
	var opening_deadline := Time.get_ticks_msec() + 10000
	while pause_view.is_presenting_actions() and Time.get_ticks_msec() < opening_deadline:
		await get_tree().process_frame
	check(not pause_view.is_presenting_actions(), "opening presentation completes within its bounded fixture deadline")
	check(paused.revision == paused_revision and menu._play_pending, "finishing presentation does not release AI while pause remains open")
	pause_view._pause_overlay._on_resume()
	await get_tree().create_timer(Timing.handoff_delay() + 0.2).timeout
	check(paused.revision > paused_revision, "resuming the actual pause overlay releases pending AI")
	# Hold a presentation tail through the production remove-child/queue-free close path.
	pause_view._timeline.effects_active = func() -> bool: return true
	pause_view._timeline.start()
	var refresh_before_close: int = pause_view._refresh_generation
	menu._close_overlay()
	check(pause_view._refresh_generation == refresh_before_close,
		"closing an active presentation does not refresh the detached battle view")
	await get_tree().process_frame
	# Profile ownership is checked before a pending action, not only by deferred UI teardown.
	var switched := Match.new()
	switched.start(catalog.cards, decks, [6, 7], 99, 0)
	menu.match_state = switched
	var switched_view := ProbeView.new()
	switched_view.state = switched
	menu._mount_overlay(switched_view)
	menu._on_action({"type": "end_turn"})
	var switched_revision: int = switched.revision
	ProfileMgr.create_profile("Mod Presentation Other", "res://icons_tcg/data/test/test_player_deck.tres")
	for index: int in 4:
		await get_tree().process_frame
	check(switched.revision == switched_revision, "switching profile cancels pending AI before another native action")
	menu.queue_free()
	await get_tree().process_frame
	print("MOD PRESENTATION API: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
