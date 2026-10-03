## Profile-owned named TD decks, independent portraits and the shared builder workflow.
## Requires disposable XDG storage; restart stages intentionally share only that fixture profile.
extends Control

const STARTER: String = "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"
const JASON: StringName = &"il_beast_tamer_jason"
const APPA: StringName = &"il_appa_goldfang"
const CRISSI: StringName = &"il_fairy_princess_crissi"
const TONY: StringName = &"il_royal_captain_tony"
const ARROWS: StringName = &"il_special_arrow_volley"
const MISSING: StringName = &"fixture_unavailable_td_icon"
@export var restart_stage: int = 0
var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition: failures += 1

func _ready() -> void:
	await get_tree().process_frame
	var root_path: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root_path.is_empty() or not OS.get_user_data_dir().begins_with(root_path + "/"):
		check("Disposable user-data root is required", false)
		get_tree().quit(2)
		return
	if restart_stage == 2:
		_restart_read()
	elif ProfileMgr.has_profile():
		check("Writer starts without an existing profile", false)
	elif restart_stage == 1:
		_restart_write()
	else:
		_backend()
		await _builder()
	await get_tree().process_frame
	var marker: String = "TD NAMED DECKS RESTART" if restart_stage == 2 else ("TD NAMED DECKS WRITE" if restart_stage == 1 else "TD NAMED DECKS")
	print("%s: %s (%d failures)" % [marker, "PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func path() -> String:
	return ProfileMgr.get_profile_path(IconsTDSaveManager.FILE_NAME)

func write_state(state: Dictionary) -> void:
	var file := FileAccess.open(path(), FileAccess.WRITE)
	file.store_string(JSON.stringify(state))
	file.close()
	IconsTDSaveManager.reload_from_disk()

func _backend() -> void:
	ProfileMgr.create_profile("TD named backend", STARTER)
	var owner: String = ProfileMgr.get_profile_id()
	write_state({"version": 2, "profile_id": owner, "deck": [JASON, APPA, CRISSI, TONY, MISSING], "reserve_ids": ["prior_reserve"], "stats": {"boss_kills": 7}})
	var migrated: DeckDefinition = IconsTDSaveManager.get_active_named_deck()
	check("Flat legacy roster becomes the active named TD Deck", migrated != null and migrated.deck_name == "TD Deck" and migrated.card_ids == [JASON, APPA, CRISSI, TONY])
	check("Legacy migration retains unavailable IDs, prior reserves and progress", IconsTDSaveManager.get_reserve_ids().has(str(MISSING)) and IconsTDSaveManager.get_reserve_ids().has("prior_reserve") and IconsTDSaveManager.get_stat("boss_kills") == 7)
	check("Legacy migration commits through the normal save boundary", IconsTDSaveManager.set_deck([JASON, APPA, CRISSI, TONY]))
	IconsTDSaveManager.reload_from_disk()
	check("Migrated named deck and reserves survive disk reload", IconsTDSaveManager.get_named_decks().size() == 1 and IconsTDSaveManager.get_reserve_ids().has(str(MISSING)))
	check("First named deck is saved and selected", IconsTDSaveManager.save_named_deck(" Alpha ", [JASON], JASON) and IconsTDSaveManager.get_active_named_deck().deck_name == "Alpha")
	check("Second named deck retains a distinct composition", IconsTDSaveManager.save_named_deck("Beta", [APPA, CRISSI, ARROWS], APPA) and IconsTDSaveManager.get_named_deck(&"Alpha").card_ids == [JASON])
	check("Active selection drives the legacy roster view", IconsTDSaveManager.get_deck() == [APPA, CRISSI, ARROWS] and IconsTDSaveManager.select_named_deck(&"Alpha") and IconsTDSaveManager.get_deck() == [JASON])
	var invalid_before: String = JSON.stringify(IconsTDSaveManager.serialize())
	check("Missing selection and illegal named compositions are rejected", not IconsTDSaveManager.select_named_deck(&"Missing") and not IconsTDSaveManager.save_named_deck("", [JASON]) and not IconsTDSaveManager.save_named_deck("Special only", [ARROWS]) and not IconsTDSaveManager.save_named_deck("Duplicate", [JASON, JASON]))
	check("Rejected edits leave the selected saved decks unchanged", JSON.stringify(IconsTDSaveManager.serialize()) == invalid_before)
	var tcg := DeckDefinition.new()
	tcg.deck_name = "Alpha"
	tcg.card_ids = [APPA, TONY]
	tcg.profile_card_id = APPA
	DeckMgr.save_deck(tcg)
	check("TD portrait saves independently of pending composition", IconsTDSaveManager.set_named_deck_portrait(&"Alpha", CRISSI, [JASON, CRISSI]) and IconsTDSaveManager.get_named_deck(&"Alpha").card_ids == [JASON])
	IconsTDSaveManager.reload_from_disk()
	var alpha: DeckDefinition = IconsTDSaveManager.get_named_deck(&"Alpha")
	check("Absent portrait preference survives but display falls back to a saved Icon", alpha.profile_card_id == CRISSI and alpha.get_profile_card_id(CardDatabase) == JASON)
	check("Same-name TCG deck retains its own cards and portrait", DeckMgr.get_deck(&"Alpha").card_ids == [APPA, TONY] and DeckMgr.get_deck(&"Alpha").profile_card_id == APPA and alpha.get_meta("use_local_portrait", false))
	var displayed: DeckDefinition = alpha.duplicate(false) as DeckDefinition
	displayed.card_ids = [JASON, APPA]
	displayed.profile_card_id = JASON
	var grid = load("res://icons_tcg/ui/deck_picker_grid.gd").new()
	var tile: Button = grid._make_deck_tile({"deck": displayed, "key": "Alpha"})
	grid.add_child(tile)
	var picture: TextureRect = tile.get_child(0)
	check("Shared TD deck tile ignores the conflicting same-name TCG portrait", DeckMgr.resolve_profile_card_id(displayed) == APPA and picture.texture == CardDatabase.get_card_texture(JASON))
	grid.free()
	check("Non-Icon portraits are rejected", not IconsTDSaveManager.set_named_deck_portrait(&"Alpha", ARROWS, [JASON, ARROWS]))
	var state_before: String = JSON.stringify(IconsTDSaveManager.serialize())
	var bytes_before: String = FileAccess.get_file_as_string(path())
	check("Write-failure fixture blocks the temporary file", DirAccess.make_dir_absolute(path() + ".tmp") == OK)
	check("Failed named save retains existing records", not IconsTDSaveManager.save_named_deck("Gamma", [TONY]))
	check("Failed selection preserves the active deck", not IconsTDSaveManager.select_named_deck(&"Beta"))
	check("Failed deletion preserves the saved deck", not IconsTDSaveManager.delete_named_deck(&"Alpha"))
	check("Failed portrait write preserves its prior preference", not IconsTDSaveManager.set_named_deck_portrait(&"Alpha", APPA, [JASON, APPA]))
	check("All failed writes preserve memory and committed bytes", JSON.stringify(IconsTDSaveManager.serialize()) == state_before and FileAccess.get_file_as_string(path()) == bytes_before)
	DirAccess.remove_absolute(path() + ".tmp")
	check("Inactive deletion does not alter active composition", IconsTDSaveManager.delete_named_deck(&"Beta") and IconsTDSaveManager.get_active_named_deck().deck_name == "Alpha")
	check("Deleting the active deck selects a remaining named deck", IconsTDSaveManager.delete_named_deck(&"Alpha") and IconsTDSaveManager.get_active_named_deck().deck_name == "TD Deck")
	check("Deleting the final named deck clears the active roster and retains reserves", IconsTDSaveManager.delete_named_deck(&"TD Deck") and IconsTDSaveManager.get_active_named_deck() == null and IconsTDSaveManager.get_deck().is_empty() and IconsTDSaveManager.get_reserve_ids().has(str(MISSING)))
	# An unavailable ID may exist only in a named record, not in the old flat roster.
	write_state({"version": 2, "profile_id": owner, "decks": {"Recovered": {"card_ids": [JASON, MISSING]}}, "active_deck": "Recovered"})
	check("Unavailable named-deck IDs move to that record's reserve", IconsTDSaveManager.serialize().decks.Recovered.reserve_ids.has(str(MISSING)))
	check("Editing a recovered deck preserves its unavailable IDs", IconsTDSaveManager.save_named_deck("Recovered", [JASON, APPA]) and _has_recovery_id(MISSING))

func _has_recovery_id(id: StringName) -> bool:
	var state: Dictionary = IconsTDSaveManager.serialize()
	if state.reserve_ids.has(str(id)): return true
	for record: Dictionary in state.decks.values():
		if record.get("reserve_ids", []).has(str(id)): return true
	return false

func _builder() -> void:
	ProfileMgr.create_profile("TD named UI A", STARTER)
	var owner: String = ProfileMgr.get_profile_id()
	var editor: DeckBuilderController = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	editor.roster_mode = true
	editor.roster_limit = 8
	editor.roster_class_limits = {Constants.CardClass.ICON: 4, Constants.CardClass.SPECIAL: 4}
	editor.roster_eligibility = TDRosterPolicy.is_eligible
	editor.roster_get = IconsTDSaveManager.get_deck
	editor.roster_set = IconsTDSaveManager.set_deck
	editor.roster_deck_library = IconsTDSaveManager
	editor.game_context = DevCheats.Game.ICONS_TD
	add_child(editor)
	await get_tree().process_frame
	await get_tree().process_frame
	check("Packed production builder fills the fixture viewport", size.is_equal_approx(get_viewport_rect().size) and editor.size.is_equal_approx(size))
	var workflow: Node = editor._roster_workflow
	check("TD builder mounts named deck controls and an eight-card header", workflow != null and workflow.header._limit == 8 and workflow.header.portrait_size == 64)
	workflow.name_edit.text = "UI Alpha"
	editor._on_inventory_card_double_clicked(CardDatabase.get_card(JASON))
	editor._save_button.pressed.emit()
	check("Actual Save Deck control creates the named active composition", IconsTDSaveManager.get_active_named_deck().deck_name == "UI Alpha" and IconsTDSaveManager.get_deck() == [JASON] and editor._status_label.text.begins_with("Saved"))
	editor._on_inventory_card_double_clicked(CardDatabase.get_card(CRISSI))
	workflow.header.portrait_selected.emit(CRISSI)
	check("Actual portrait action saves preference without pending cards", IconsTDSaveManager.get_named_deck(&"UI Alpha").profile_card_id == CRISSI and IconsTDSaveManager.get_named_deck(&"UI Alpha").card_ids == [JASON])
	check("Working composition displays the pending Icon portrait", workflow.header._deck.get_profile_card_id(CardDatabase) == CRISSI and editor._deck_card_ids == [JASON, CRISSI])
	await _modal_input_guards(editor, workflow)
	editor._controls_tab_btn.pressed.emit()
	check("Named deck controls page exposes the name field and Save action", workflow.name_edit.is_visible_in_tree() and editor._save_button.is_visible_in_tree())
	await _capture("named_builder")
	await _capture("named_controls")
	workflow.header.portrait_button.pressed.emit()
	check("Portrait picker exposes Icons in the working composition", workflow.header.is_tray_open() and workflow.header.icon_choices() == [JASON, CRISSI])
	await _capture("portrait_picker")
	workflow.header.close_tray()
	var new_button: Button = _button(editor._deck_controls_row, "New Deck")
	check("Shared New Deck control is available", new_button != null)
	new_button.pressed.emit()
	check("New Deck clears only the draft", editor._deck_card_ids.is_empty() and IconsTDSaveManager.get_deck() == [JASON])
	workflow.name_edit.text = "UI Beta"
	editor._on_inventory_card_double_clicked(CardDatabase.get_card(APPA))
	editor._save_button.pressed.emit()
	check("Second UI save preserves the first named deck", IconsTDSaveManager.get_named_decks().size() == 2 and IconsTDSaveManager.get_deck() == [APPA])
	workflow.picker._open_picker()
	await _capture("saved_deck_picker")
	check("TD picker does not offer TCG Standard or XL formats", workflow.picker._layer.get_child(0)._grid._size_buttons.is_empty())
	workflow.picker._close_picker()
	_pick(workflow, "UI Alpha")
	check("Actual saved picker restores cards and active next-match selection", editor._deck_card_ids == [JASON] and IconsTDSaveManager.get_active_named_deck().deck_name == "UI Alpha")
	check("Portrait falls back when its pending Icon was not saved", workflow.header._deck.get_profile_card_id(CardDatabase) == JASON)
	editor._on_inventory_card_double_clicked(CardDatabase.get_card(CRISSI))
	check("Returning the preferred Icon restores its portrait before composition save", workflow.header._deck.get_profile_card_id(CardDatabase) == CRISSI)
	editor._save_button.pressed.emit()
	check("Composition save retains the independently saved portrait", IconsTDSaveManager.get_deck() == [JASON, CRISSI] and IconsTDSaveManager.get_active_named_deck().profile_card_id == CRISSI)
	editor._on_inventory_card_double_clicked(CardDatabase.get_card(APPA))
	var bytes_before: String = FileAccess.get_file_as_string(path())
	DirAccess.make_dir_absolute(path() + ".tmp")
	editor._save_button.pressed.emit()
	check("Builder reports failed persistence and retains the pending draft", not editor._status_label.text.begins_with("Saved") and editor._deck_card_ids == [JASON, CRISSI, APPA] and IconsTDSaveManager.get_deck() == [JASON, CRISSI] and FileAccess.get_file_as_string(path()) == bytes_before)
	DirAccess.remove_absolute(path() + ".tmp")
	workflow.header.portrait_button.pressed.emit()
	workflow.picker._open_picker()
	ProfileMgr.create_profile("TD named UI B", STARTER)
	var second_owner: String = ProfileMgr.get_profile_id()
	check("Profile switch discards foreign draft and closes portrait picker", editor._deck_card_ids.is_empty() and not workflow.header.is_tray_open() and workflow.name_edit.text.is_empty())
	check("Profile switch closes the saved-deck picker before old entries can be selected", workflow.picker._layer == null)
	workflow.name_edit.text = "UI Alpha"
	editor._on_inventory_card_double_clicked(CardDatabase.get_card(TONY))
	editor._save_button.pressed.emit()
	check("Another profile can own the same deck name independently", IconsTDSaveManager.get_deck() == [TONY] and IconsTDSaveManager.get_named_decks().size() == 1)
	ProfileMgr.switch_profile(owner)
	check("Switching back reloads only the first profile's committed selection", editor._deck_card_ids == [JASON, CRISSI] and workflow.header._deck.get_profile_card_id(CardDatabase) == CRISSI and IconsTDSaveManager.get_named_decks().size() == 2)
	ProfileMgr.switch_profile(second_owner)
	check("A discarded draft never overwrote the second profile", editor._deck_card_ids == [TONY])
	editor.queue_free()
	await get_tree().process_frame

func _modal_input_guards(editor: DeckBuilderController, workflow: Node) -> void:
	var back_requests: Array[int] = []
	editor.back_requested.connect(func() -> void: back_requests.append(1))
	await get_tree().process_frame
	for mode: String in ["composition", "portrait", "saved deck"]:
		editor._chrome_focus = false
		editor._set_active_grid(true)
		var browser: CardBrowserController = editor._deck_grid_browser
		browser._select_visible_index(0)
		check("Modal input fixture has an active background card for " + mode, browser.get_selected_card_def() != null)
		var ids_before: Array[StringName] = editor._deck_card_ids.duplicate()
		var cursor_before: int = browser._selected_index
		match mode:
			"composition": workflow.header.count_button.pressed.emit()
			"portrait": workflow.header.portrait_button.pressed.emit()
			_: workflow.picker._open_picker()
		await get_tree().process_frame
		# Exclude the text-field focus guard: the modal itself must block the background grid.
		var focus: Control = get_viewport().gui_get_focus_owner()
		if focus != null: focus.release_focus()
		editor._input(_key(KEY_RIGHT))
		editor._input(_key(KEY_ENTER))
		check("Open %s modal blocks background arrows and Enter" % mode, workflow.is_modal_open() and editor._deck_card_ids == ids_before and browser._selected_index == cursor_before)
		Input.parse_input_event(_key(KEY_ESCAPE))
		await get_tree().process_frame
		var release := _key(KEY_ESCAPE)
		release.pressed = false
		Input.parse_input_event(release)
		check("Escape closes only the %s modal" % mode, not workflow.is_modal_open() and back_requests.is_empty() and editor._deck_card_ids == ids_before)

func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event

func _button(node: Node, text_value: String) -> Button:
	if node is Button and node.text == text_value: return node
	for child: Node in node.get_children():
		var found: Button = _button(child, text_value)
		if found != null: return found
	return null

func _pick(workflow: Node, name: String) -> void:
	for index: int in workflow.picker._entries.size():
		var deck: DeckDefinition = workflow.picker._entries[index].get("deck")
		if deck != null and deck.deck_name == name:
			workflow.picker.item_selected.emit(index)
			return
	check("Saved deck is present in the shared picker", false)

func _capture(name: String) -> void:
	var directory: String = OS.get_environment("TD_NAMED_DECK_CAPTURE_DIR")
	if directory.is_empty() or DisplayServer.get_name() == "headless": return
	DirAccess.make_dir_recursive_absolute(directory)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	check("Rendered capture writes " + name, get_viewport().get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK)

func _restart_write() -> void:
	ProfileMgr.create_profile("TD named restart A", STARTER)
	var owner: String = ProfileMgr.get_profile_id()
	check("Restart writer saves both named decks", IconsTDSaveManager.save_named_deck("First", [JASON], JASON) and IconsTDSaveManager.save_named_deck("Second", [APPA, CRISSI], APPA))
	check("Restart writer stores a portrait independently of cards", IconsTDSaveManager.select_named_deck(&"First") and IconsTDSaveManager.set_named_deck_portrait(&"First", CRISSI, [JASON, CRISSI]))
	ProfileMgr.create_profile("TD named restart B", STARTER)
	check("Restart writer saves an independent same-name deck", IconsTDSaveManager.save_named_deck("First", [TONY], TONY))
	ProfileMgr.switch_profile(owner)

func _restart_read() -> void:
	check("Fresh process restores the selected profile", ProfileMgr.get_username() == "TD named restart A")
	check("Fresh process restores named catalog, active choice and composition", IconsTDSaveManager.get_named_decks().size() == 2 and IconsTDSaveManager.get_active_named_deck().deck_name == "First" and IconsTDSaveManager.get_deck() == [JASON])
	var first: DeckDefinition = IconsTDSaveManager.get_active_named_deck()
	check("Fresh process retains an absent portrait preference with valid fallback", first.profile_card_id == CRISSI and first.get_profile_card_id(CardDatabase) == JASON)
	var owner: String = ProfileMgr.get_profile_id()
	for profile: Dictionary in ProfileMgr.list_profiles():
		if profile.username == "TD named restart B": ProfileMgr.switch_profile(profile.id)
	check("Second profile remains independent across process restart", ProfileMgr.get_username() == "TD named restart B" and IconsTDSaveManager.get_named_decks().size() == 1 and IconsTDSaveManager.get_deck() == [TONY] and IconsTDSaveManager.get_active_named_deck().profile_card_id == TONY)
	ProfileMgr.switch_profile(owner)
	check("Selecting another saved deck after restart updates the active roster", IconsTDSaveManager.select_named_deck(&"Second") and IconsTDSaveManager.get_deck() == [APPA, CRISSI])
