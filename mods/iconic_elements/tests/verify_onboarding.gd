extends Node
## Disposable-profile contracts for the shared starter browser and every mod entry gate.
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Starter = preload("res://mods/iconic_elements/scripts/starter_picker.gd")
const Menu = preload("res://mods/iconic_elements/scripts/menu.gd")
const CORE_STARTER := "res://icons_tcg/data/test/test_player_deck.tres"
var checks := 0
var failures := 0
var capture_dir := ""

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Elements onboarding requires an isolated TCG_CONTRACT_USER_ROOT.")
		get_tree().quit(2)
		return
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Elements onboarding: " + message)

func frames() -> void:
	for _index: int in 8:
		await get_tree().process_frame

func capture(label: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await frames()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))

func picker() -> Control:
	var candidates := get_tree().get_nodes_in_group("iconic_elements_starter")
	return candidates[0] if not candidates.is_empty() else null

func new_profile(label: String) -> String:
	ProfileMgr.create_profile(label, CORE_STARTER)
	return ProfileMgr.get_profile_id()

func file_text() -> String:
	return FileAccess.get_file_as_string(ProfileMgr.get_profile_path(Collection.FILE_NAME))

func write_state(state: Dictionary) -> void:
	var file := FileAccess.open(ProfileMgr.get_profile_path(Collection.FILE_NAME), FileAccess.WRITE)
	file.store_string(JSON.stringify(state, "\t"))
	file.close()

func no_windows(node: Node) -> bool:
	for child: Node in node.get_children():
		if child is Window or not no_windows(child):
			return false
	return true

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	new_profile("First Elementalist")
	var catalog := TCGModContext.elements_catalog()
	var service := Collection.new()
	service.configure(catalog)
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == 0 and service.progression_state().score == 0 and not service.level_unlocked(6), "new mod progression starts without shared-currency conversion or unlocked challenges")
	check(service.needs_starter() and service.owned_cards().is_empty() and service.saved_decks().is_empty(), "fresh profile has no automatic cards or decks")
	check(not FileAccess.file_exists(ProfileMgr.get_profile_path(Collection.FILE_NAME)), "opening collection does not allocate a save")
	check(service.choose_starter(0) == ERR_INVALID_PARAMETER and service.choose_starter(13) == ERR_INVALID_PARAMETER, "only twelve real elements can be chosen")
	var original_collection := FileAccess.get_file_as_string(ProfileMgr.get_profile_path("collection.json"))
	check(service.choose_starter(7) == OK, "confirm original Water starter")
	var expected := Collection.count_cards(catalog.starter_deck(7))
	check(service.owned_cards() == expected and service.saved_decks().size() == 1 and service.active_deck().cards == catalog.starter_deck(7), "chosen starter grants its exact cards and one saved deck")
	check(service.active_deck().mark == 7 and service.active_deck().portrait_card_id in service.active_deck().cards, "starter stores its element and a portrait from its deck")
	var first_save := file_text()
	check(service.choose_starter(6) == ERR_ALREADY_EXISTS and file_text() == first_save, "repeated confirmation cannot grant another starter")
	var restored := Collection.new()
	restored.configure(catalog)
	check(restored.error.is_empty() and not restored.needs_starter() and restored.active_deck().mark == 7, "JSON reload preserves completed choice")
	check(FileAccess.get_file_as_string(ProfileMgr.get_profile_path("collection.json")) == original_collection, "Elements starter never changes the core collection")

	new_profile("Pending Grant")
	check(service.choose_starter(1) == ERR_UNAUTHORIZED, "stale service cannot grant across profiles")
	service.configure(catalog)
	check(service.grant_cards(["etg_v_1603"]) == OK and service.needs_starter(), "explicit pending rewards do not silently select a starter")
	check(service.choose_starter(6) == OK and service.owned_count("etg_v_1603") == int(Collection.count_cards(catalog.starter_deck(6)).get("etg_v_1603", 0)) + 1, "confirmation preserves copies already granted")

	var legacy_id := new_profile("Established Elementalist")
	var legacy := {"version": 1, "owned": {}, "decks": [], "active": "ie_player_starter_6"}
	for element: int in range(1, 13):
		var source: Dictionary = catalog.starter_definition(element)
		var counts := Collection.count_cards(source.cards)
		for id: String in counts:
			legacy.owned[id] = maxi(int(legacy.owned.get(id, 0)), int(counts[id]))
		legacy.decks.append({"id": "ie_player_starter_%d" % element, "name": source.name, "mark": element, "cards": source.cards, "portrait_card_id": source.cards[0], "valid": true, "group": "player"})
	legacy.decks[5].name = "My Existing Fire Deck"
	legacy.owned.etg_v_1603 = int(legacy.owned.get("etg_v_1603", 0)) + 12
	write_state(legacy)
	var old_data: Dictionary = JSON.parse_string(file_text())
	service.configure(catalog)
	var migrated: Dictionary = JSON.parse_string(file_text())
	check(service.error.is_empty() and not service.needs_starter() and int(migrated.version) == 2, "valid legacy saves migrate as established")
	check(old_data.owned == migrated.owned and old_data.decks == migrated.decks and old_data.active == migrated.active, "migration preserves every saved copy, deck, identity and active choice")
	check(migrated.has("progression") and migrated.progression.score == 0 and service.owned_cards() == old_data.owned, "legacy migration initializes quests without reconstructing wins or replacing possessions")
	var migrated_text := file_text()
	restored.configure(catalog)
	check(file_text() == migrated_text and restored.choose_starter(1) == ERR_ALREADY_EXISTS, "established reload is read-only and never grants a new starter")

	# Core starter remains the default factory, with username gating and its tutorial decision.
	var core := ProfileCreatorOverlay.new()
	core.allow_cancel = true
	add_child(core)
	await frames()
	check(core.collect_username and core._name_edit.visible and core._confirm.disabled and core._confirm.text == "Start Playing", "core starter keeps username and its normal action")
	check(core._preview_panel.get_script() == preload("res://icons_tcg/ui/card_detail_creature_panel.gd"), "core preview factory remains unchanged")
	await capture("core-starter")
	core._name_edit.text = "Core Regression"
	core._refresh_confirm()
	check(not core._confirm.disabled, "core confirmation still requires a username and starter")
	var created: Array = []
	core.created.connect(func(username: String, path: String, tutorial: bool) -> void: created.assign([username, path, tutorial]))
	core._confirm.pressed.emit()
	check(core._choosing_tutorial and created.is_empty(), "core starter still asks its separate tutorial decision")
	core._finish_creation(false)
	check(created.size() == 3 and created[0] == "Core Regression" and str(created[1]).begins_with(ProfileCreatorOverlay.STARTER_DECK_DIR) and created[2] == false, "core creation signal retains username, path and tutorial choice")
	core.queue_free()
	await frames()

	new_profile("New Mod Launch")
	ModLoader.set_mod_enabled("iconic_elements", true)
	var main: TCGMainController = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(main)
	await frames()
	var start: Control = picker()
	var continuation_calls := [0, 0]
	var on_resume := func() -> void: continuation_calls[0] += 1
	var on_cancel := func() -> void: continuation_calls[1] += 1
	check(start != null and start is ProfileCreatorOverlay and start.get_script() == Starter, "opening the modded main scene automatically uses the shared starter component")
	if start != null:
		check(not start._name_edit.visible and not start._choosing_tutorial and start._confirm.text == "CHOOSE STARTER" and not start._confirm.disabled, "mod chooser hides username and confirms the existing profile")
		check(no_windows(start), "starter chooser uses only in-game controls")
		check(start._guilds.size() == 12 and start._picker_column.get_child_count() == 1 and start._preview_panel.get_script() == preload("res://mods/iconic_elements/scripts/detail_panel.gd"), "shared carousel contains original starters and native detail preview")
		start._show_page(-1)
		check(start._chosen_element == 12, "left carousel wraps to Aether")
		start._show_page(12)
		check(start._chosen_element == 1, "right carousel wraps to Entropy")
		start._show_page(5)
		await capture("starter-fire")
		start._show_page(6)
		await capture("starter-water")
		TCGModContext.ensure_elements_starter(main)
		TCGModContext.ensure_elements_starter(main, on_resume, on_cancel)
		TCGModContext.ensure_elements_starter(main, on_resume, on_cancel)
		check(get_tree().get_nodes_in_group("iconic_elements_starter").size() == 1, "concurrent entry routes share one pending picker")
		start.canceled.emit()
	await frames()
	check(picker() == null and main._elements_instance == null and not FileAccess.file_exists(ProfileMgr.get_profile_path(Collection.FILE_NAME)), "cancel returns to main without allocating cards or a deck")
	check(continuation_calls == [0, 1], "joined cancellation continuations run once without resuming canceled entries")
	main._offer_ruleset_onboarding()
	await frames()
	check(picker() == null, "returning to main after cancel does not immediately reopen the picker")
	main._campaign_btn.pressed.emit()
	await frames()
	check(picker() != null and main._elements_instance == null, "intentional Campaign entry prompts again before opening levels")
	if picker() != null:
		picker()._show_page(5)
		picker()._confirm.pressed.emit()
	await frames()
	check(picker() == null and main._elements_instance != null and main._elements_instance.selected_mark == 6, "confirmation resumes Campaign with the chosen starter")
	if main._elements_instance != null:
		main._elements_instance._close()
	await frames()
	service.configure(catalog)
	check(service.saved_decks().size() == 1 and service.active_deck().cards == catalog.starter_deck(6), "actual picker action saved exactly the selected starter")
	main._quickplay_btn.pressed.emit()
	await frames()
	check(picker() == null and main._guild_select_instance != null, "established profile enters Quickplay without repeating onboarding")
	if main._guild_select_instance != null:
		main._guild_select_instance.back_requested.emit()
	await frames()

	ProfileMgr.switch_profile(legacy_id)
	await frames()
	check(picker() == null, "switching into legacy progress never prompts")
	new_profile("Switched Fresh")
	await frames()
	check(picker() != null, "switching to a fresh profile automatically prompts")
	if picker() != null:
		picker().canceled.emit()
	await frames()
	main._profile_bar.activate_shop_button()
	await frames()
	check(picker() != null, "Shop intentional entry also gates a fresh profile")
	if picker() != null:
		picker().canceled.emit()
	await frames()
	ModLoader.set_mod_enabled("iconic_elements", false)
	await frames()
	ModLoader.set_mod_enabled("iconic_elements", true)
	await frames()
	check(picker() != null, "enabling the mod automatically offers the starter")
	if picker() != null:
		var stale_picker: Control = picker()
		ProfileMgr.switch_profile(legacy_id)
		stale_picker._on_confirm()
	await frames()
	check(picker() == null and file_text() == migrated_text, "profile switching dismisses a pending picker and cannot grant into another profile")
	await verify_handoffs(main, legacy_id)
	main.queue_free()
	await frames()

	new_profile("Direct Mod Entry")
	var direct := Menu.new()
	var returned := [false]
	direct.closed.connect(func() -> void: returned[0] = true)
	add_child(direct)
	await frames()
	check(picker() != null and direct._menu == null, "direct mod-menu entry uses the same gate before building its controls")
	if picker() != null:
		picker().canceled.emit()
	await frames()
	check(returned[0] and not FileAccess.file_exists(ProfileMgr.get_profile_path(Collection.FILE_NAME)), "canceling direct entry returns to its host without allocating progress")
	direct.queue_free()
	await frames()
	print("ICONIC ELEMENTS ONBOARDING: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func verify_handoffs(main: TCGMainController, legacy_id: String) -> void:
	main._campaign_btn.pressed.emit()
	await frames()
	var campaign: Control = main._elements_instance
	new_profile("Campaign Pending B")
	await frames()
	check(picker() != null and main._elements_instance == campaign, "active Campaign waits for the switched profile's starter")
	new_profile("Campaign Pending C")
	await frames()
	check(picker() != null and picker().profile_scope == ProfileMgr.get_profile_dir() and main._elements_instance == campaign, "replacing a pending profile keeps Campaign and retires the stale chooser")
	if picker() != null:
		picker()._show_page(7)
		picker()._confirm.pressed.emit()
	await frames()
	check(main._elements_instance == campaign and campaign.collection.active_deck().mark == 8 and campaign.selected_mark == 8, "pending Campaign continuation reloads the newly chosen deck")
	campaign._close()
	await frames()
	main._quickplay_btn.pressed.emit()
	await frames()
	var quickplay: Control = main._guild_select_instance
	new_profile("Quickplay Pending")
	await frames()
	check(picker() != null and main._guild_select_instance == quickplay, "active Quickplay waits behind the shared starter gate")
	if picker() != null:
		picker()._show_page(3)
		picker()._confirm.pressed.emit()
	await frames()
	check(main._guild_select_instance == quickplay and quickplay.collection.active_deck().mark == 4 and quickplay._original_decks.has("ie_player_starter_4"), "Quickplay continuation refreshes its deck grid for the new profile")
	quickplay.back_requested.emit()
	await frames()

	new_profile("Root Gate Join")
	await frames()
	var root_picker := picker()
	var joined := Menu.new()
	add_child(joined)
	await frames()
	check(picker() == root_picker and joined._menu == null, "child entry joins an existing root-owned picker")
	var completions := [0]
	var resume := func() -> void: completions[0] += 1
	TCGModContext.ensure_elements_starter(main, resume)
	TCGModContext.ensure_elements_starter(main, resume)
	if picker() != null:
		picker()._confirm.pressed.emit()
	await frames()
	check(joined._menu != null and joined.collection.active_deck().mark == 1 and completions[0] == 1, "joined child builds once after confirmation and duplicate continuations run once")
	joined.queue_free()
	await frames()

	var disabled_id := new_profile("Core Only Destination")
	await frames()
	ModLoader.set_mod_enabled("iconic_elements", false)
	await frames()
	check(picker() == null, "disabling the mod dismisses a pending starter")
	ProfileMgr.switch_profile(legacy_id)
	await frames()
	main._campaign_btn.pressed.emit()
	await frames()
	ProfileMgr.switch_profile(disabled_id)
	await frames()
	check(not TCGModContext.elements_enabled() and picker() == null and main._elements_instance == null, "switching Campaign into a disabled-mod profile closes the flow without prompting")
	ProfileMgr.switch_profile(legacy_id)
	await frames()
	main._multiplayer_btn.pressed.emit()
	await frames()
	check(main._elements_instance != null and get_tree().root.get_node_or_null(NodePath(str(MultiplayerSession.SESSION_NODE_NAME))) != null, "PVP opens its profile-specific session")
	ProfileMgr.switch_profile(disabled_id)
	await frames()
	check(main._elements_instance == null and get_tree().root.get_node_or_null(NodePath(str(MultiplayerSession.SESSION_NODE_NAME))) == null, "switching profiles closes PVP and releases its previous session")
	ProfileMgr.switch_profile(legacy_id)
	await frames()
	main._multiplayer_btn.pressed.emit()
	await frames()
	ModLoader.set_mod_enabled("iconic_elements", false)
	await frames()
	check(main._elements_instance == null and get_tree().root.get_node_or_null(NodePath(str(MultiplayerSession.SESSION_NODE_NAME))) == null, "disabling the mod closes PVP through its normal cleanup")
	ModLoader.set_mod_enabled("iconic_elements", true)
	await frames()
