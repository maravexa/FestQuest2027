## Production battle-controller settlement, result, Retry and storage-recovery contracts.
extends Control

var failures: int = 0
var exits: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	await get_tree().process_frame
	ProfileMgr.create_profile("TD battle fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	await _battle_contract()
	await _launch_contract()
	await _shortcuts_contract()
	print("TD BATTLE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _battle_contract() -> void:
	var map: TDMapDef = TDLevelLibrary.get_level(&"td_l1_harbor_approach")
	var loadout: Array[CardDefinition] = TDRosterPolicy.resolve(TDRosterPolicy.starter_ids())
	var session := TDRunSession.new()
	session.begin(map.id, "campaign")
	var battle: TDBattleController = load("res://icons_td/scenes/td_battle.tscn").instantiate()
	add_child(battle)
	battle.setup(map, loadout, session)
	battle._field.set_process(false)
	battle.match_finished.connect(func(_level: StringName, _won: bool, _stars: int) -> void: exits += 1)
	var observed: Array[bool] = []
	IconsTDSaveManager.progress_changed.connect(func() -> void:
		observed.append(battle._overlay == null), CONNECT_ONE_SHOT)
	battle._engine._win()
	check("terminal victory saves before result overlay", observed == [true] and IconsTDSaveManager.get_stars(map.id) == 3 and battle._overlay != null)
	check("result pauses simulation and shows committed reward", battle._field.time_scale == 0.0 and battle._settlement.saved and battle._settlement.qualified)
	var original_id: String = session.get_provenance().run_id
	var ledger_size: int = IconsTDSaveManager.serialize().settled_runs.size()
	battle._on_level_won()
	check("repeated terminal callback cannot commit twice", IconsTDSaveManager.serialize().settled_runs.size() == ledger_size)
	battle._on_retry()
	battle._field.set_process(false)
	check("victory Retry starts a fresh attempt without exiting", exits == 0 and not battle._engine.game_over and battle._overlay == null and battle._run_session.get_provenance().run_id != original_id)
	check("Retry preserves map roster and mode", battle._engine.map_def.id == map.id and battle._engine.loadout == loadout and battle._run_session.get_provenance().mode == "campaign")
	await get_tree().process_frame
	battle._engine.forfeit()
	check("forfeit settles a terminal loss", battle._engine.game_over and not battle._engine.won and battle._settlement.saved)
	original_id = battle._run_session.get_provenance().run_id
	battle._on_retry()
	battle._field.set_process(false)
	check("defeat Retry also creates a fresh attempt", exits == 0 and not battle._engine.game_over and battle._run_session.get_provenance().run_id != original_id)
	await get_tree().process_frame
	var path: String = ProfileMgr.get_profile_path(IconsTDSaveManager.FILE_NAME)
	DirAccess.make_dir_absolute(path + ".tmp")
	battle._engine._win()
	check("failed save leaves a recoverable terminal result", battle._has_unsaved_result() and battle._overlay != null and battle._result_opts(true, 3).reward_lines[0] == "Progress not saved")
	check("failed save provides Retry Save action", _has_button(battle._overlay, "Retry Save"))
	battle._leave_result()
	var leave_dialog: StyledConfirmDialog = battle._unsaved_confirm
	battle._on_retry()
	check("unsaved navigation waits behind one confirmation", exits == 0 and battle._unsaved_confirm == leave_dialog and leave_dialog.visible and battle._engine.game_over)
	leave_dialog._on_cancel()
	check("keeping an unsaved result preserves the attempt", exits == 0 and battle._engine.game_over and battle._has_unsaved_result())
	await get_tree().process_frame
	DirAccess.remove_absolute(path + ".tmp")
	battle._retry_result_save()
	check("Retry Save commits same pending result", battle._settlement.saved and not battle._has_unsaved_result())
	ledger_size = IconsTDSaveManager.serialize().settled_runs.size()
	battle._retry_result_save()
	check("repeated save recovery cannot duplicate ledger", IconsTDSaveManager.serialize().settled_runs.size() == ledger_size)
	battle._leave_result()
	battle._leave_result()
	check("Continue reports completed result once", exits == 1)
	battle.queue_free()
	await get_tree().process_frame
	var quick := TDRunSession.new()
	quick.begin(&"td_l2_market_row", "quickplay")
	battle = TDBattleController.new()
	add_child(battle)
	battle.setup(TDLevelLibrary.get_level(&"td_l2_market_row"), loadout, quick)
	battle._field.set_process(false)
	battle._engine._win()
	check("Quick Play victory never grants Campaign stars", not battle._settlement.qualified and IconsTDSaveManager.get_stars(&"td_l2_market_row") == 0)
	check("practice result explains qualification", battle._result_opts(true, 3).rewards_empty.contains("Practice"))
	battle.queue_free()
	await get_tree().process_frame

func _launch_contract() -> void:
	ProfileMgr.create_profile("TD actual launch regression", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	DevTools.set_dev_tools_enabled(true)
	var launch: TDMainController = load("res://icons_td/scenes/td_main.tscn").instantiate()
	add_child(launch)
	await get_tree().process_frame
	check("TD title menu moves editors into Mods", launch._map_editor_button == null)
	launch._mods_btn.pressed.emit()
	await get_tree().process_frame
	var mods: UnifiedMods = launch._mods_instance
	mods._editors_button.pressed.emit()
	await get_tree().create_timer(0.35).timeout
	var console: DevConsoleController = mods._profile_bar._dev_console_overlay
	var particle_action := console.find_child("EditorEntry_particle_editor", true, false) as Button
	check("contextual Editors catalogue exposes the Particle Editor", particle_action != null)
	if particle_action != null: particle_action.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var particle = get_viewport().get_meta(&"owned_ui_overlay_host").top_modal()
	check("Mods opens the editor with TD tower preview", particle != null and particle.context == &"icons_td" and particle.card_preview_factory.is_valid())
	particle.queue_free()
	await get_tree().process_frame
	console.back_requested.emit()
	await get_tree().process_frame
	mods.back_requested.emit()
	await get_tree().process_frame
	launch._start_battle(TDLevelLibrary.get_level(&"td_l1_harbor_approach"), "campaign")
	var launched: TDBattleController = launch._battle_instance
	launched._field.set_process(false)
	check("actual menu launch stays qualified with tools visible", not launched._run_session.get_provenance().developer)
	launched._engine._win()
	IconsTDSaveManager.reload_from_disk()
	check("actual Harbor victory persists three stars", launched._settlement.saved and launched._settlement.qualified and IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 3)
	var campaign: TDCampaignController = load("res://icons_td/scenes/td_campaign.tscn").instantiate()
	add_child(campaign)
	check("saved Harbor victory advances one of five Common wins", campaign._poster_row.get_node("Level_td_l2_market_row").disabled and IconsTDSaveManager.get_campaign_wins(&"td_l1_harbor_approach") == 1)
	campaign.queue_free()
	launch.queue_free()
	DevTools.set_dev_tools_enabled(false)
	await get_tree().process_frame
	var special: CardDefinition = CardDatabase.get_card(&"mg_special_recall")
	CardCollectionMgr.owned_cards[special.id] = {"count": 1, "source": "fixture", "date_acquired": "fixture"}
	IconsTDSaveManager.set_deck([special.id])
	var main: TDMainController = load("res://icons_td/scenes/td_main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main._start_battle(TDLevelLibrary.get_level(&"td_l1_harbor_approach"), "campaign")
	check("Special-only roster cannot launch or hide menu", main._battle_instance == null and main._menu_container.visible)
	check("launch rejection explains required Icon", _has_button(main, "Close"))
	IconsTDSaveManager.set_deck([])
	check("empty roster resolves only owned starter Icons", not main._resolve_tower_deck().is_empty() and main._resolve_tower_deck().size() <= 4)
	CardCollectionMgr.owned_cards.clear()
	main._start_battle(TDLevelLibrary.get_level(&"td_l1_harbor_approach"), "campaign")
	check("empty collection cannot launch free database towers", main._battle_instance == null and main._resolve_tower_deck().is_empty())
	main.queue_free()
	await get_tree().process_frame

func _has_button(node: Node, text: String) -> bool:
	if node is Button and node.text.to_upper() == text.to_upper():
		return true
	for child: Node in node.get_children():
		if _has_button(child, text):
			return true
	return false

func _shortcuts_contract() -> void:
	ProfileMgr.create_profile("TD shortcut fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var cards: Array[CardDefinition] = [TDRosterPolicy.resolve(TDRosterPolicy.starter_ids())[0]]
	for id: StringName in [&"il_special_bombard", &"mg_special_blizzard", &"mg_special_firestorm", &"mg_special_recall"]: cards.append(CardDatabase.get_card(id))
	var map: TDMapDef = TDLevelLibrary.get_level(&"td_l1_harbor_approach").duplicate(true)
	map.start_essence = 5000
	var battle: TDBattleController = load("res://icons_td/scenes/td_battle.tscn").instantiate()
	add_child(battle)
	battle.setup(map, cards)
	battle._field.set_process(false)
	await _key(KEY_1)
	check("Special shortcut cannot buy before the first Icon", battle._engine.essence == 5000 and not battle._engine.get_special_info(cards[1]).unlocked and battle._field.selected_card == null)
	battle._palette._on_pressed(1)
	check("Special click cannot spend the first tower's Essence", battle._engine.essence == 5000 and not battle._engine.get_special_info(cards[1]).unlocked)
	battle._engine.try_place_tower(Vector2i(0, 0), cards[0])
	for index: int in 4:
		await _key(KEY_1 + index)
		check("Special shortcut arms slot %d" % (index + 1), battle._field.selected_card == cards[index + 1] and battle._engine.get_special_info(cards[index + 1]).unlocked)
	await _key(KEY_4)
	check("repeated shortcut keeps Special armed", battle._field.selected_card == cards[4] and battle._engine.essence == 4200)
	MiniGameSettings.rebind(&"td", &"td_special_1", KEY_5)
	await _key(KEY_1)
	check("old Special key stops acting after a remap", battle._field.selected_card == cards[4])
	await _key(KEY_5)
	check("remapped namespaced Special action acts immediately", battle._field.selected_card == cards[1])
	MiniGameSettings.rebind(&"td", &"td_start_wave", KEY_W)
	await _key(KEY_SPACE)
	check("old wave key stops acting after a remap", battle._engine.wave_index == -1)
	await _key(KEY_W)
	check("remapped namespaced wave action starts a wave", battle._engine.wave_index == 0)
	await _key(KEY_W)
	check("wave action cannot skip an unspawned queue", battle._engine.wave_index == 0)
	battle._engine._wave_director._spawn_index = battle._engine._wave_director._spawn_queue.size()
	battle._engine._spawn_one({"wave_index": 0, "speed": 0.0})
	await _key(KEY_W)
	check("remapped wave action dispatches next wave with risk bonus", battle._engine.wave_index == 1 and battle._engine.enemies.size() == 1 and battle._engine.essence == 4202)
	var target: TDEnemy = battle._engine.enemies[0]
	target.inst.current_hp = 1000
	check("unlocked Special casts through the battle engine", battle._engine.try_cast_special(cards[1], target.world_pos))
	battle._engine.special_state.tick(battle._engine, 10.0)
	battle._palette.update_state(battle._engine.essence, {}, battle._engine.next_tower_cost(), battle._engine)
	check("portrait donut tracks simulation recharge", battle._palette._cooldown_rings[1].visible and is_equal_approx(battle._palette._cooldown_rings[1].progress, 1.0 / 3.0))
	var capture: String = OS.get_environment("TD_BATTLE_CAPTURE_DIR")
	if not capture.is_empty():
		await RenderingServer.frame_post_draw
		check("capture Special cooldown portrait", get_viewport().get_texture().get_image().save_png(capture.path_join("td-special-cooldown.png")) == OK)
	var input := LineEdit.new()
	battle.add_child(input)
	await _key(KEY_4)
	input.grab_focus()
	await _key(KEY_5)
	check("text input keeps remapped Special keys", battle._field.selected_card == cards[4] and input.text == "5")
	input.release_focus()
	var speed_before_tab: float = battle._selected_speed
	await _key(KEY_TAB)
	check("Tab remains focus traversal and never toggles TD speed", battle._selected_speed == speed_before_tab)
	battle._show_pause_overlay()
	await _key(KEY_5)
	check("pause blocks Special shortcuts and freezes cooldown time", battle._field.selected_card == cards[4] and battle._field.time_scale == 0.0)
	check("pause supplies the IconsTD particle context and Icon catalogue",
		battle._pause_overlay._particle_context == &"icons_td"
		and battle._pause_overlay._particle_cards is Callable
		and (battle._pause_overlay._particle_cards as Callable).call().all(func(card: CardDefinition) -> bool:
			return card.card_class == Constants.CardClass.ICON))
	battle._pause_overlay._on_particles()
	await get_tree().process_frame
	await get_tree().process_frame
	var particle_editor: Control = get_viewport().find_child("ParticleEditor", true, false) as Control
	check("TD pause opens the shared Particle Editor with its tower-square toggle",
		particle_editor != null and particle_editor.context == &"icons_td"
		and particle_editor._backdrop_toggle != null and particle_editor._backdrop_toggle.button_pressed)
	if particle_editor != null:
		particle_editor._set_card(cards[0])
		await get_tree().process_frame
		check("TD particle preview uses a real square portrait over the three-by-three field",
			particle_editor._card_host.size == Vector2(360, 360)
			and is_equal_approx(particle_editor._preview_emission_extent(), 120.0)
			and particle_editor._card_host.get_child_count() == 1
			and particle_editor._card_host.get_child(0).get_script().resource_path.ends_with("td_particle_tower_preview.gd")
			and particle_editor.find_child("SaveParticlePreset", true, false).text == "SAVE TO MOD")
		particle_editor.queue_free()
	MiniGameSettings.reset_controls(&"td")
	battle.queue_free()
	await get_tree().process_frame

func _key(code: int) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.unicode = code
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().process_frame
	key = InputEventKey.new()
	key.keycode = code
	Input.parse_input_event(key)
	await get_tree().process_frame
