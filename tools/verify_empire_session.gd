extends Node
const Session = preload("res://empire_icon/scripts/persistence/ei_session_coordinator.gd")
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const STARTER := "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"
var failures := 0

class FixtureWorld extends Node:
	var tick_index := 0
	var simulation_enabled := true
	var captures := 0
	var state := {"tick": 0, "nested": {"owned": [1, 2]}}
	func capture_state() -> Dictionary:
		captures += 1
		state.tick = tick_index
		return state

class DeviceMatch extends EIMatchController:
	var phases: Array[bool] = []
	func _handle_mouse_button(event: InputEventMouseButton, _camera: Camera3D, _local: Vector2) -> void:
		phases.append(event.pressed)

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _config() -> Dictionary:
	return {"map_id": "ei_island_verdant", "player_faction": Constants.GuildFaction.IMPERIAL_LEGION,
		"enemy_factions": [Constants.GuildFaction.SHADOW_LEGION], "ai_personalities": [0], "hero_deck": []}

func _block_next(session: RefCounted) -> String:
	var path: String = ProfileMgr.get_profile_dir().path_join("active_sessions/empire_icon.%d.json.tmp" % ((session.revision + 1) % 2))
	DirAccess.make_dir_recursive_absolute(path)
	return path

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	ProfileMgr.create_profile("Empire lifecycle A", STARTER)
	var owner := str(ProfileMgr.get_profile_id())
	var world := FixtureWorld.new()
	world.state.merge({"content": EIWorld.recovery_content_signature(), "map": Codec._pack({"id": "ei_island_verdant"}),
		"player": Constants.GuildFaction.IMPERIAL_LEGION, "enemies": [Constants.GuildFaction.SHADOW_LEGION],
		"factions": [{"fields": {"faction": Constants.GuildFaction.IMPERIAL_LEGION, "is_player": true}, "deck": []}],
		"ai": [{"faction": Constants.GuildFaction.SHADOW_LEGION, "fields": {"personality": 0}}], "over": false, "outcome": -1})
	add_child(world)
	var receipt: Dictionary = EmpireIconSaveManager.begin_run(&"ei_island_verdant")
	var session := Session.new()
	_check(session.attach(world, _config(), receipt), "new coordinator admits a current profile-bound attempt")
	_check(session.checkpoint(), "initial synchronous barrier is durable")
	var initial_revision: int = session.revision
	world.tick_index = Session.AUTOSAVE_TICKS - 1
	session.poll()
	_check(not session._writer.has_work() and session.revision == initial_revision, "autosave waits for bounded tick cadence")
	world.tick_index += 1
	session.poll()
	var captures: int = world.captures
	world.state.nested.owned.append(3)
	session.poll()
	_check(world.captures == captures, "one in-flight automatic job owns its detached snapshot")
	_check(session.drain(), "automatic job has a synchronous durability barrier")
	var loaded: Dictionary = Session.read_current()
	_check(loaded.session.payload.nested.owned == [1.0, 2.0], "mutation after handoff cannot alter durable automatic payload")
	_check(Session.validate_loaded(loaded).ok, "plain launch and receipt validation succeeds")
	var invalid := loaded.duplicate(true)
	invalid.session.context.config.hero_deck = ["unknown_recovery_hero"]
	_check(not Session.validate_loaded(invalid).ok, "missing hero identities reject recovery before adoption")
	invalid = loaded.duplicate(true)
	invalid.session.context.receipt.profile_id = "foreign"
	_check(not Session.validate_loaded(invalid).ok, "foreign receipt rejects recovery")
	invalid = loaded.duplicate(true)
	invalid.session.context.content = "unsupported"
	_check(not Session.validate_loaded(invalid).ok, "changed installed content rejects recovery")
	for field: String in ["map", "player", "enemies", "deck", "personality", "outcome"]:
		invalid = loaded.duplicate(true)
		match field:
			"map": invalid.session.payload.map = Codec._pack({"id": "ei_meadows_open"})
			"player": invalid.session.payload.player = Constants.GuildFaction.SHADOW_LEGION
			"enemies": invalid.session.payload.enemies = [Constants.GuildFaction.BARDS_COLLEGE]
			"deck": invalid.session.payload.factions[0].deck = ["foreign_player_deck"]
			"personality": invalid.session.payload.ai[0].fields.personality = 1
			"outcome": invalid.session.payload.over = true; invalid.session.payload.outcome = 1
		_check(not Session.validate_loaded(invalid).ok, "payload " + field + " mismatch rejects before adoption")
	_check(session.checkpoint() and not Session.loaded_is_current(loaded), "a changed durable generation invalidates an earlier admission candidate")
	var menu := EIMainController.new()
	add_child(menu)
	menu._on_play_pressed()
	_check(is_instance_valid(menu._recovery_dialog) and menu._recovery_dialog._alt_button.visible and menu._match_instance == null, "existing Play offers Resume and explicit Discard before starting a match")
	menu._recovery_dialog._on_cancel()
	await get_tree().process_frame
	_check(Session.read_current().revision == session.revision and menu._match_instance == null, "canceling production recovery admission preserves its exact generation")
	menu.queue_free()
	await get_tree().process_frame
	var competing := Session.new()
	var competing_receipt: Dictionary = EmpireIconSaveManager.begin_run(&"ei_island_verdant")
	_check(not competing.attach(world, _config(), competing_receipt), "unfinished session cannot be silently replaced")
	competing.close()
	ProfileMgr.create_profile("Empire lifecycle B", STARTER)
	var other := str(ProfileMgr.get_profile_id())
	world.tick_index += Session.AUTOSAVE_TICKS
	session.poll()
	_check(not session._writer.has_work() and not session.checkpoint() and not Session.read_current().found, "profile switching blocks foreign automatic and explicit writes")
	_check(not EmpireIconSaveManager.adopt_session_receipt(receipt).ok, "foreign profile cannot adopt a receipt")
	_check(ProfileMgr.switch_profile(owner), "initiating profile can return")
	_check(session.checkpoint(), "explicit owner barrier resumes after switching back")
	world.state.over = true
	world.state.outcome = 1
	var blocker := _block_next(session)
	var before: int = EmpireIconSaveManager.get_wins()
	_check(not session.prepare_terminal(true) and EmpireIconSaveManager.get_wins() == before, "terminal durability failure awards no progression")
	DirAccess.remove_absolute(blocker)
	_check(session.prepare_terminal(true), "terminal outcome persists before settlement")
	_check(not session.prepare_terminal(false), "persisted terminal outcome cannot change on retry")
	loaded = Session.read_current()
	_check(loaded.session.context.terminal.won and loaded.found, "interrupted terminal remains discoverable")
	var progress_blocker := ProfileMgr.get_profile_path(EmpireIconSaveManager.file_name()) + ".tmp"
	DirAccess.make_dir_recursive_absolute(progress_blocker)
	var failed: Dictionary = session.settle_terminal()
	_check(not failed.saved and Session.read_current().found and EmpireIconSaveManager.get_wins() == before, "progression write failure retains frozen terminal recovery")
	DirAccess.remove_absolute(progress_blocker)
	# Reconstruct the coordinator and transient receipt owner, as after process restart.
	session.close()
	EmpireIconSaveManager._runs.clear()
	var recovered := Session.new()
	_check(recovered.attach(world, _config(), receipt, loaded), "fresh coordinator admits retained terminal")
	blocker = _block_next(recovered)
	var retained: Dictionary = recovered.settle_terminal()
	_check(not retained.saved and EmpireIconSaveManager.get_wins() == before + 1 and Session.read_current().found, "retirement failure preserves session after once-only progression commit")
	DirAccess.remove_absolute(blocker)
	EmpireIconSaveManager.reload_from_disk()
	EmpireIconSaveManager._runs.clear()
	var retried: Dictionary = recovered.settle_terminal()
	_check(retried.saved and retried.duplicate and EmpireIconSaveManager.get_wins() == before + 1 and not Session.read_current().found, "interrupted retirement reuses committed receipt without duplicate win")
	_check(recovered.retire() and EmpireIconSaveManager.get_wins() == before + 1, "repeated retirement succeeds without reopening or rewriting the settled attempt")
	_check(not EmpireIconSaveManager.adopt_session_receipt(receipt, {"won": false}).ok, "committed outcome conflicts cannot be adopted")
	recovered.close()
	world.state.over = false
	world.state.outcome = -1
	var assisted: Dictionary = EmpireIconSaveManager.begin_run(&"ei_island_verdant")
	var practice := Session.new()
	_check(practice.attach(world, _config(), assisted), "retired session permits next attempt")
	EmpireIconSaveManager.mark_run_assisted(assisted)
	world.state.over = true
	world.state.outcome = 1
	_check(practice.prepare_terminal(true), "assisted qualification freezes durably")
	_check(practice.context.receipt.practice, "full receipt captures monotonic assisted practice state")
	EmpireIconSaveManager._runs.clear()
	var practice_result: Dictionary = practice.settle_terminal()
	_check(practice_result.saved and not practice_result.qualified and EmpireIconSaveManager.get_wins() == before + 1, "practice terminal recovery cannot award qualified progression")
	practice.close()
	ProfileMgr.switch_profile(other)
	var device := DeviceMatch.new()
	add_child(device)
	device.set_process(false)
	device._world = EIWorld.new()
	device._rig = RTSCameraRig.new()
	device._rig.self_drive = false
	device._vp.add_child(device._rig)
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused != null: focused.release_focus()
	Input.action_press("ei_select")
	device._drive_device_input(0.1)
	device._drive_device_input(0.1)
	_check(device.phases == [true] and device._device_select_dragging, "held Select keeps the authoritative selection handler pressed across aim frames")
	Input.action_release("ei_select")
	device._drive_device_input(0.1)
	_check(device.phases == [true, false] and not device._device_select_dragging, "releasing Select completes the same mouse marquee handler")
	var yaw: float = device._rig.yaw
	Input.action_press("ei_rotate_left")
	device._drive_device_input(0.1)
	Input.action_release("ei_rotate_left")
	_check(device._rig.yaw != yaw and device._touch_controls._buttons.has(&"ei_rotate_left") and device._touch_controls._buttons.has(&"ei_rotate_right"), "touch rotation buttons drive the namespaced camera axis")
	device._reset_device_input()
	_check(not device._device_select_dragging and not device._left_dragging, "focus and pause reset held selection gestures")
	device._world.free()
	device._world = null
	device.queue_free()
	await get_tree().process_frame
	var loading_host := EIMatchController.new()
	add_child(loading_host)
	loading_host.set_process(false)
	loading_host._setup_profile = owner
	loading_host._building = true
	loading_host._on_session_profile_switched(other, "Empire lifecycle B")
	ProfileMgr.switch_profile(owner)
	_check(not loading_host._setup_active(), "switching away and back during an awaited build permanently cancels its admission")
	loading_host.queue_free()
	await get_tree().process_frame
	ProfileMgr.switch_profile(other)
	var host := EIMatchController.new()
	add_child(host)
	host.set_process(false)
	host._settlement = {"saved": true}
	var saved_overlay := Control.new()
	host.add_child(saved_overlay)
	host._end_overlay = saved_overlay
	host._retry_terminal_save()
	_check(host._end_overlay == saved_overlay and not saved_overlay.is_queued_for_deletion(), "duplicate Retry activation preserves the completed result overlay")
	host._end_overlay = null
	saved_overlay.queue_free()
	host._setup_profile = owner
	host._session = Session.new()
	host._show_pause_menu()
	(host._pause_overlay as PauseOverlay)._on_resume()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(is_instance_valid(host._pause_overlay) and not host._pause_overlay.is_queued_for_deletion(), "shared Resume self-free recreates a valid foreign-profile suspension overlay")
	ProfileMgr.switch_profile(owner)
	(host._pause_overlay as PauseOverlay)._on_resume()
	await get_tree().process_frame
	_check(host._pause_overlay == null and not host._profile_suspended, "returning owner can use the ordinary shared Resume route")
	host.queue_free()
	await get_tree().process_frame
	ProfileMgr.switch_profile(other)
	# A malformed existing generation must survive both new admission and explicit discard.
	var path: String = ProfileMgr.get_profile_dir().path_join("active_sessions/empire_icon.1.json")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("retained-corrupt-empire-bytes")
	file.close()
	var corrupt := Session.read_current()
	var refused := Session.new()
	var other_receipt: Dictionary = EmpireIconSaveManager.begin_run(&"ei_island_verdant")
	_check(int(corrupt.error) != OK and not refused.attach(world, _config(), other_receipt), "corrupt bytes block new-session admission")
	_check(int(Session.discard(corrupt).error) != OK and FileAccess.get_file_as_string(path) == "retained-corrupt-empire-bytes", "corrupt generations survive discard unchanged")
	refused.close()
	world.queue_free()
	print("EMPIRE SESSION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
