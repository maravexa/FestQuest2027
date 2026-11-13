extends Node
## Included only in a separately identified full-product diagnostic export.
const Identity = preload("res://shared/persistence/recovery_build_identity.gd")
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const Session = preload("res://empire_icon/scripts/persistence/ei_session_coordinator.gd")
const STARTER := "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"
const MINI_SCENE := "res://icons_mini/scenes/mini_main.tscn"
const FIXTURE_ROOT := "res://empire_export_validation/"
var failures := 0
var source_probe := false

func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2)
		return
	_run.call_deferred()

func _frames(count: int = 3) -> void:
	for i in count: await get_tree().process_frame

func _run() -> void:
	var selected := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--empire-product-case="): selected = argument.trim_prefix("--empire-product-case=")
		source_probe = source_probe or argument == "--empire-product-source-check"
	_check(source_probe == OS.has_feature("editor"), "compiled product required; explicit source probes are labeled separately")
	_check(BuildProfile.is_icons_mini() and not BuildProfile.is_mini_2d() and BuildProfile.has_3d(), "actual full Mini3D feature/capability contract")
	_check(BuildProfile.ships_season_slug("s25") and not BuildProfile.ships_season_slug("s26"), "actual S25 product season contract")
	_check(PluginLoader.get_plugin(&"empire_icon") != null, "production autoload/plugin registry exposes Empire")
	_check(ResourceLoader.exists("res://empire_icon/scenes/ei_main.tscn"), "Empire production menu resource resolves")
	var identity := Identity.source_hashes(Codec.RULES_SOURCES)
	_check(identity.size() == Codec.RULES_SOURCES.size() + (0 if Identity.SELF_PATH in Codec.RULES_SOURCES else 1), "complete Empire source identity resolves")
	_check(not Codec.content_signature().is_empty(), "installed world content has a nonempty authoritative identity")
	if not source_probe:
		var packaged := Identity.packaged_manifest()
		_check(not packaged.is_empty(), "compiled RecoveryBuildIdentity validates injected provenance")
		for path: String in Codec.RULES_SOURCES:
			_check(not FileAccess.file_exists(path) and ResourceLoader.exists(path), "production source is stripped and remapped: " + path)
			_check(identity.get(path) == packaged.get("sources", {}).get(path), "compiled source identity matches packaged input: " + path)
	var model_cards := 0
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if card.model_scene != null: model_cards += 1
	_check(model_cards > 0, "full product retains authored card models")
	print("EMPIRE PRODUCT PROVENANCE: %s (%d failures; %s)" % ["PASS" if failures == 0 else "FAIL", failures, "source probe" if source_probe else "compiled export"])
	if failures > 0:
		_finish("provenance")
		return
	var fixture_scenes := {"world-restart": "verify_empire_restart.tscn",
		"session-restart": "verify_empire_session_restart.tscn",
		"save-performance": "verify_empire_save_performance.tscn"}
	if selected in fixture_scenes:
		var path: String = FIXTURE_ROOT + str(fixture_scenes[selected])
		var error := get_tree().change_scene_to_file(path)
		_check(error == OK, "included exported recovery fixture starts")
		if error != OK: _finish(selected)
		else: queue_free() # Existing fixture owns completion, cleanup and its exact marker.
		return
	if selected == "launch":
		await _launch_flow()
		_finish("launch")
	elif selected == "provenance": _finish("provenance")
	else:
		_check(false, "explicit supported product case required")
		_finish("unknown")

func _wait_match(menu: EIMainController) -> EIMatchController:
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		if not is_instance_valid(menu): return null
		var match_node := menu._match_instance as EIMatchController
		# Diagnostic scheduling owns elapsed time while setup awaits its loading veil.
		# World construction/restoration still uses the production coroutine unchanged.
		if is_instance_valid(match_node) and match_node._world != null:
			match_node._world.set_process(false)
		if is_instance_valid(match_node) and not match_node._building and match_node._session != null:
			return match_node
		await get_tree().process_frame
	return null

func _launch_flow() -> void:
	ProfileMgr.create_profile("Empire packaged Play admission", STARTER)
	_check(ProfileMgr.has_profile(), "diagnostic Play uses a real new isolated profile")
	_check(get_tree().change_scene_to_file(MINI_SCENE) == OK, "ordinary Mini3D launcher mounts")
	await _frames(5)
	var launcher: Node = get_tree().current_scene
	_check(is_instance_valid(launcher) and launcher.has_method("_launch_game"), "actual launcher controller is active")
	if not is_instance_valid(launcher) or not launcher.has_method("_launch_game"): return
	var offered := false
	for info: Dictionary in launcher.get("_games"):
		if info.game_id == &"empire_icon": offered = true
	_check(offered, "ordinary launcher carousel offers Empire")
	launcher.call("_launch_game", &"empire_icon")
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline and not get_tree().current_scene is EIMainController:
		await get_tree().process_frame
	var menu := get_tree().current_scene as EIMainController
	_check(menu != null, "ordinary launcher route reaches the Empire menu")
	if menu == null: return
	menu._show_setup()
	var play: Button = _find_button(menu._setup, "PLAY")
	_check(play != null and play.visible and not play.disabled, "existing Skirmish Play action is usable")
	if play == null: return
	play.pressed.emit()
	var match_node := await _wait_match(menu)
	_check(match_node != null, "existing Play admits a real full-product world and session")
	if match_node == null: return
	match_node.set_process(false)
	match_node._world.simulation_enabled = false
	match_node._world.set_process(false)
	_check(match_node._world.player_state().hq != null and match_node._world._units.size() > 0, "production world owns HQ and live units")
	_check(match_node._session.revision > 0 and Session.read_current().found, "ordinary Play makes its initial world checkpoint durable")
	match_node._show_pause_menu()
	_check(match_node._pause_overlay != null and not match_node._world.simulation_enabled, "production pause exposes controls and stops simulation")
	var saved := Session.read_current()
	_check(saved.found and Session.validate_loaded(saved).ok, "production pause checkpoint remains recoverable")
	# Leave a retained world without settling it, then use the existing Play/Resume dialog.
	# This is fixture teardown, not a new navigation control or a product interruption claim.
	match_node._close_session()
	menu._match_instance = null
	match_node.queue_free()
	await _frames(5)
	menu._show_setup()
	play.pressed.emit()
	await _frames()
	_check(menu._recovery_dialog != null and menu._match_instance == null, "existing Play discovers retained recovery before new admission")
	if menu._recovery_dialog == null: return
	menu._recovery_dialog.alt_chosen.emit()
	match_node = await _wait_match(menu)
	_check(match_node != null, "existing Resume reconstructs the retained production match")
	if match_node == null: return
	match_node.set_process(false)
	match_node._world.simulation_enabled = false
	match_node._world.set_process(false)
	_check(match_node._world.tick_index == int(saved.session.payload.tick), "Play/Resume restores the exact committed tick before advancing")
	_check(EmpireIconSaveManager.get_wins() == 0, "live checkpoint/resume does not award terminal progression")
	match_node._close_session()
	menu._match_instance = null
	match_node.queue_free()
	await _frames(5)
	_check(get_tree().change_scene_to_file(MINI_SCENE) == OK, "diagnostic teardown returns to the unmodified launcher scene")
	await _frames(5)

func _find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text: return node as Button
	for child: Node in node.get_children():
		var found := _find_button(child, text)
		if found != null: return found
	return null

func _finish(selected: String) -> void:
	# Match fixtures normally own these static model templates. This probe owns its
	# diagnostic launch instances, so release their cached templates after scene teardown.
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	print("EMPIRE PRODUCT %s: %s (%d failures)" % [selected.to_upper(), "PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
