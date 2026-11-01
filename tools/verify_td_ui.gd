## Exercises production TD widgets and the editor's actual save/dirty boundaries.
extends Control

const MapValidation = preload("res://icons_td/scripts/util/td_map_validation.gd")
const Editor = preload("res://icons_td/scripts/ui/td_map_editor.gd")
const Field = preload("res://icons_td/scripts/render/td_field.gd")
const Palette = preload("res://icons_td/scripts/ui/td_tower_palette.gd")
const Campaign = preload("res://icons_td/scripts/ui/td_campaign_controller.gd")

var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(isolated):
		push_error("TD UI check requires an isolated profile root")
		get_tree().quit(2)
		return
	await get_tree().process_frame
	get_node("/root/ProfileMgr").create_profile("TD UI fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	await _editor_contract()
	await _selection_contract()
	await _campaign_contract()
	await _profile_header_contract()
	print("TD UI: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _map() -> TDMapDef:
	var map := TDMapDef.new()
	map.id = &"td_ui_fixture"
	map.display_name = "TD UI fixture"
	map.cols = 6
	map.rows = 6
	map.start_essence = 10000
	map.path.assign([Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3)])
	map.waves.assign([{"hp_mult": 1.0, "interval": 1.0, "reward": 1,
		"groups": [{"count": 2, "rarity": 0, "boss": false}]}])
	return map

func _editor_contract() -> void:
	var editor := Editor.new()
	editor.embedded = true
	add_child(editor)
	await get_tree().process_frame
	check("loaded map starts clean", not editor.is_dirty())
	for property: String in ["display_name", "cols", "rows", "base_hp", "start_essence", "tier", "endless", "creep_faction", "path_color", "tower_color", "cell_colors", "cell_textures", "waves"]:
		var original: Variant = editor._def.get(property)
		var edited: Variant = original
		if original is bool:
			edited = not original
		elif original is int:
			edited = int(original) + 1
		elif original is String:
			edited = String(original) + " edited"
		elif original is Color:
			edited = Color.PURPLE if original != Color.PURPLE else Color.GREEN
		elif original is Dictionary:
			edited = original.duplicate(true)
			edited["0,0"] = Color.PURPLE if property == "cell_colors" else "res://edited.png"
		elif original is Array:
			edited = original.duplicate(true)
			edited[0]["reward"] = 999
		editor._def.set(property, edited)
		check(property + " participates in dirty protection", editor.is_dirty())
		editor._def.set(property, original)
		check(property + " restored value becomes clean", not editor.is_dirty())
	editor._tools._name_edit.text_changed.emit("Edited name")
	check("name edit is dirty", editor.is_dirty())
	var original_id: StringName = editor._def.id
	var next_index: int = 1 if editor._map_opt.selected == 0 else 0
	editor._on_map_selected(next_index)
	check("switch retains dirty document until confirmation", editor._def.id == original_id and is_instance_valid(editor._discard_dialog))
	editor._discard_dialog.canceled.emit()
	check("cancel keeps name edit", editor._def.display_name == "Edited name")
	editor._load_map(&"missing_td_ui_map")
	check("failed map load retains edited document", editor._def.id == original_id and editor._def.display_name == "Edited name" and editor.is_dirty())
	editor._load_map(original_id)
	editor._wave_editor._def.waves[0]["reward"] = 123
	check("wave edit is dirty", editor.is_dirty())
	editor._load_map(original_id)
	editor._tools._path_def_pick.color_changed.emit(Color.PURPLE)
	check("default color is both dirty and persisted on document", editor.is_dirty() and editor._def.path_color == Color.PURPLE)
	var path := "user://td_ui_map.tres"
	var result: Dictionary = editor.save_to_path(path)
	check("valid editor resource saves and becomes clean", result.ok and not editor.is_dirty())
	var saved: TDMapDef = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	check("default color survives resource reload", saved != null and saved.path_color == Color.PURPLE)
	var original_lane: Array[Vector2i] = editor._orig_path.duplicate()
	editor._on_cell_painted(original_lane[0], MOUSE_BUTTON_RIGHT)
	editor._on_cell_painted(original_lane[0], MOUSE_BUTTON_LEFT)
	check("repainting original lane restores clean state and direction", not editor.is_dirty() and editor._order_path() == original_lane)
	var original_bytes := FileAccess.get_file_as_bytes(path)
	editor._def.waves[0]["interval"] = -1.0
	result = editor.save_to_path(path)
	check("invalid wave preserves destination and dirty document", not result.ok and editor.is_dirty() and FileAccess.get_file_as_bytes(path) == original_bytes)
	editor._def.waves[0]["interval"] = 1.0
	editor._def.display_name = "Cannot save here"
	var blocking := FileAccess.open("user://td_ui_blocking_file", FileAccess.WRITE)
	blocking.store_string("preserve me")
	blocking.close()
	result = editor.save_to_path("user://td_ui_blocking_file/child.tres")
	check("failed write retains edited document", not result.ok and editor.is_dirty() and editor._def.display_name == "Cannot save here")
	var map := _map()
	check("complete valid map accepted", MapValidation.errors(map).is_empty())
	map.path.append(Vector2i(5, 5))
	check("disconnected lane rejected", not MapValidation.errors(map).is_empty())
	map = _map()
	map.waves[0]["groups"] = [{"count": 0, "rarity": 0}]
	check("empty spawn wave rejected", not MapValidation.errors(map).is_empty())
	map = _map()
	map.cell_textures["0,0"] = "res://missing_td_texture.png"
	check("missing cell texture rejected", not MapValidation.errors(map).is_empty())
	editor.queue_free()
	await get_tree().process_frame

func _selection_contract() -> void:
	var icon: CardDefinition = CardDatabase.get_card(&"il_empress_rachel")
	if icon == null:
		for candidate: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
			if candidate.card_class == Constants.CardClass.ICON:
				icon = candidate
				break
	var recall: CardDefinition = CardDatabase.get_card(&"mg_special_recall")
	check("fixture cards exist", icon != null and recall != null)
	if icon == null or recall == null:
		return
	var engine := TDEngine.new()
	engine.setup(_map(), [icon, recall])
	var field := Field.new()
	add_child(field)
	field.set_anchors_preset(Control.PRESET_TOP_LEFT)
	field.size = Vector2(600, 600)
	field.attach(engine)
	field.set_process(false)
	var palette := Palette.new()
	add_child(palette)
	palette.setup([icon, recall])
	palette.icon_armed.connect(field.set_selected_card)
	field.selection_changed.connect(palette.set_selected_card)
	palette._buttons[0].pressed.emit()
	check("palette arms field and highlights same card", field.selected_card == icon and palette._selected_index == 0)
	field._handle_right_click(Vector2i.ZERO, false)
	check("cancel synchronizes palette", field.selected_card == null and palette._selected_index == -1)
	palette._buttons[0].pressed.emit()
	check("same Icon rearms on first click after cancel", field.selected_card == icon)
	var cell := Vector2i(1, 1)
	field._handle_left_click(cell, engine.cell_to_world(cell))
	check("placement clears armed selection", engine.towers.size() == 1 and field.selected_card == null and palette._selected_index == -1)
	field._handle_left_click(cell, engine.cell_to_world(cell))
	var tower: TDTower = field.get_selected_tower()
	var stance: int = tower.stance
	check("visible stance action works without right-click", field.toggle_selected_tower_stance() and tower.stance != stance)
	engine.try_unlock_special(recall)
	engine.start_next_wave()
	field.set_selected_card(recall)
	var before: int = engine.essence
	field._handle_left_click(cell, engine.cell_to_world(cell))
	check("Recall first click selects source without spending", field._recall_source.has("source_cell") and engine.essence == before)
	var destination := Vector2i(4, 4)
	field._handle_left_click(destination, engine.cell_to_world(destination))
	check("Recall destination commits relocation and clears selection", engine.get_tower_at(destination) == tower and field.selected_card == null and engine.essence == before and engine.get_special_info(recall).cooldown_remaining > 0.0)
	palette.update_state(engine.essence, engine.placed_card_ids(), engine.next_tower_cost(), engine)
	check("recharging Special displays seconds and cooldown ring", palette._cost_labels[1].text.ends_with("s") and palette._cooldown_rings[1].visible)
	field._handle_left_click(destination, engine.cell_to_world(destination))
	check("visible sell action works without modifier keys", field.sell_selected_tower() and engine.towers.is_empty() and field.get_selected_tower() == null)
	var popup_host := Control.new()
	popup_host.size = Vector2(240, 210)
	add_child(popup_host)
	var preview := TDPreviewController.new()
	preview.attach(popup_host)
	preview.show_special(popup_host, recall, engine.get_special_info(recall), {"valid": false, "reason": "Choose a destination."}, Vector2(235, 205))
	for frame: int in range(3):
		await get_tree().process_frame
	var footprint: Rect2 = Rect2(preview._popup.position, preview._popup.size * preview._popup.scale)
	check("preview stays inside narrow play area", Rect2(Vector2.ZERO, popup_host.size).encloses(footprint))
	check("Special preview omits creature living type", not preview._popup._subtitle.text.contains("Living"))
	tower.is_support = true
	tower.remaining_lifetime = 12.0
	preview._popup.display_tower(tower)
	check("raised support preview uses effective Undead identity", preview._popup._subtitle.text.contains("Undead") and preview._popup._subtitle.text.contains("Support"))
	var original_stats: Array = preview._popup._shown_tower_stats.duplicate()
	tower.add_timed_buff({"attack": 3}, 5.0)
	preview._popup.update_tower_dynamic(tower)
	check("tower preview refreshes effective buff stats", preview._popup._shown_tower_stats != original_stats)
	tower.tick_effects(5.0)
	preview._popup.update_tower_dynamic(tower)
	check("tower preview refreshes expiry and support lifetime", preview._popup._shown_tower_stats == original_stats and preview._popup._lifetime_value.text == "7.0 s")
	popup_host.queue_free()
	palette.queue_free()
	field.queue_free()
	await get_tree().process_frame

func _campaign_contract() -> void:
	var prior_quick := TDLevelSelectController.new()
	add_child(prior_quick)
	var prior_ids: Array[String] = []
	for entry in prior_quick._list.get_children(): prior_ids.append(str(entry.name))
	prior_quick.queue_free()
	var custom_map := _map()
	custom_map.id = &"mod_td_ui_custom"
	TDLevelLibrary.register_mod_level(custom_map, "td_ui_fixture")
	var campaign := Campaign.new()
	add_child(campaign)
	var chosen: Array[StringName] = []
	campaign.level_selected.connect(func(id: StringName) -> void: chosen.append(id))
	await get_tree().process_frame
	check("Campaign includes only qualified built-in maps", campaign._poster_row.get_child_count() == IconsTDSaveManager.BUILT_IN_IDS.size() and campaign._poster_row.get_node_or_null("Level_mod_td_ui_custom") == null)
	var quick := TDLevelSelectController.new()
	add_child(quick)
	check("Quick Play retains custom maps", quick._list.get_child_count() == prior_ids.size() + 1 and quick._list.get_node_or_null("Level_mod_td_ui_custom") != null and quick._list.get_node_or_null("Level_" + str(TDCampaignCatalog.S26_IDS[0])) == null)
	for id in prior_ids: check("Quick Play preserves existing map " + id, quick._list.get_node_or_null(id) != null)
	quick.queue_free()
	TDLevelLibrary.unregister_mod("td_ui_fixture")
	var button := campaign._poster_row.get_child(0) as Button
	check("campaign level is a focusable button", button != null and button.focus_mode == Control.FOCUS_ALL)
	button.grab_focus()
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().process_frame
	key = InputEventKey.new()
	key.keycode = KEY_ENTER
	Input.parse_input_event(key)
	await get_tree().process_frame
	check("keyboard activates campaign level", chosen.size() == 1)
	campaign.queue_free()
	await get_tree().process_frame


func _profile_header_contract() -> void:
	var host := Control.new()
	host.size = Vector2(960, 540)
	add_child(host)
	DevTools.set_dev_tools_enabled(true)
	var activations: Array[String] = []
	var bar := ProfileBar.new()
	bar.exit_action = func() -> void: activations.append("exit")
	bar.deck_button_action = func() -> void: activations.append("deck")
	bar.shop_button_action = func() -> void: activations.append("shop")
	host.add_child(bar)
	for width: float in [480.0, 960.0, 1920.0, 960.0]:
		host.size.x = width
		for frame: int in range(4):
			await get_tree().process_frame
		check("banner fills the top-left corner at %d" % int(width), bar._banner_panel.position.is_zero_approx() and is_equal_approx(bar._banner_panel.size.y, 56.0 if width < 1400 else ProfileBar.BAR_BOTTOM))
		for chip: Control in [bar._dev_console_button, bar._sound_button]:
			check("standard action equals Exit square at %d" % int(width), chip.size.is_equal_approx(bar._exit_button.size) and is_equal_approx(chip.size.x, chip.size.y))
		for chip: Control in [bar._deck_button, bar._shop_button]:
			check("branded action is 1.6 wide at %d" % int(width), is_equal_approx(chip.size.y, bar._exit_button.size.y) and is_equal_approx(chip.size.x, roundf(chip.size.y * 1.6)))
		check("currency and action heights match at %d" % int(width), is_equal_approx(bar._counter_panel.size.y, bar._exit_button.size.y))
		var bounds := Rect2(Vector2.ZERO, Vector2(width, ProfileBar.BAR_BOTTOM))
		var rects: Array[Rect2] = []
		for control: Control in [bar._banner_click, bar._counter_panel, bar._dev_console_button, bar._sound_button, bar._deck_button, bar._shop_button, bar._exit_button]:
			var rect := Rect2(control.global_position - bar.global_position, control.size)
			check("header control remains visible and bounded at %d" % int(width), control.is_visible_in_tree() and bounds.encloses(rect))
			for other: Rect2 in rects:
				check("header controls do not overlap at %d" % int(width), not rect.intersects(other))
			rects.append(rect)
	for control: Control in [bar._deck_button, bar._shop_button, bar._exit_button]:
		control.grab_focus()
		var event := InputEventAction.new()
		event.action = &"ui_accept"
		event.pressed = true
		Input.parse_input_event(event)
		await get_tree().process_frame
		event = InputEventAction.new()
		event.action = &"ui_accept"
		Input.parse_input_event(event)
		await get_tree().process_frame
	check("compact header preserves keyboard Deck Shop Exit actions", activations == ["deck", "shop", "exit"])
	host.queue_free()
	await get_tree().process_frame
