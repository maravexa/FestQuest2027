extends Node
## Drives real menu scenes with raw events. Use a fresh XDG tree for every invocation.

const TITLE := "res://ff27/scenes/main_menu.tscn"
var _failures := 0
var _evidence: String


func _ready() -> void:
	_evidence = OS.get_environment("FQ_CREATOR_TEST_ROOT")
	if _evidence.is_empty() or not OS.get_user_data_dir().begins_with(_evidence + "/"):
		push_error("FQ_CREATOR_TEST_ROOT must contain this run's disposable Godot user data.")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var tree := get_tree()
	if "--virtual-display" in OS.get_cmdline_user_args():
		VideoSettings.set_value(&"fullscreen", true)
		await _frames(12)
	if "--larger-ui" in OS.get_cmdline_user_args():
		VideoSettings.set_value(&"ui_scale", 3)
	tree.current_scene = null
	tree.change_scene_to_file(TITLE)
	await tree.scene_changed
	await _frames()
	_check(_focused_text() == "Enter the Overworld", "fresh title focus")
	await _pad(JOY_BUTTON_DPAD_UP)
	_check(_focused_text() == "New Game", "raw D-pad reaches New Game")
	await _pad(JOY_BUTTON_A)
	var creator := tree.current_scene as CharacterCreator
	if not _check(creator != null, "raw pad opens New Game creator"):
		tree.quit(1)
		return
	_check(_focused_text() == "Appearance", "initial creator focus")
	_check(_find_button(creator, "Start Game") != null, "new-game primary action")
	await _key(KEY_TAB)
	_check(_focused_text() == "Clothing", "keyboard Tab across tabs")
	await _key(KEY_TAB, true)
	_check(_focused_text() == "Appearance", "reverse Tab across tabs")
	_check_layout(creator)
	await _capture("appearance")
	var zoom := creator._zoom_target
	if creator._preview_panel.visible:
		await _wheel(creator._preview_frame)
		_check(creator._zoom_target > zoom, "pointer wheel zooms preview")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(get_viewport().gui_get_focus_owner() != null, "pad resumes after wheel")
	if "--extras" in OS.get_cmdline_user_args() and creator._preview_panel.visible:
		await _exercise_preview(creator)
	if creator._compact:
		await _focus_by_tab(creator._preview_toggle)
		await _pad(JOY_BUTTON_A)
		_check(creator._preview_panel.visible and not creator._inspector.visible, "compact preview takes the available body")
		var bounds := get_viewport().get_visible_rect()
		_check(bounds.encloses(creator._anim_dropdown.get_global_rect()) and bounds.encloses(_find_button(creator, "Start Game").get_global_rect()),
			"compact preview keeps the animation and exit controls inside the canvas")
		await _capture("compact-preview")
		await _pad(JOY_BUTTON_B)
		_check(creator._inspector.visible and not creator._preview_panel.visible, "compact preview Back restores editing")
	await _focus_by_tab(creator._tab_appearance_btn)
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	_check(not creator._appearance_active and _focused_text() == "Clothing", "raw bumper switches tab")
	await _key(KEY_TAB)
	var slot := get_viewport().gui_get_focus_owner()
	if "--extras" in OS.get_cmdline_user_args() and slot is TextureButton:
		await _exercise_stick(slot)
	if _check(slot is TextureButton, "first wardrobe slot reachable"):
		await _pad(JOY_BUTTON_A)
		var picker := creator._active_clothing_picker
		if _check(picker != null, "raw pad opens wardrobe grid"):
			_check(picker.is_ancestor_of(get_viewport().gui_get_focus_owner()), "grid owns focus")
			if "--capture" in OS.get_cmdline_user_args():
				await get_tree().create_timer(1.1).timeout
			await _capture("wardrobe-picker")
			await _pad(JOY_BUTTON_B)
			_check(creator._active_clothing_picker == null and get_viewport().gui_get_focus_owner() == slot, "grid Cancel restores slot")
	if "--extras" in OS.get_cmdline_user_args():
		await _exercise_dye(creator)
	await _pad(JOY_BUTTON_LEFT_SHOULDER)
	var swatch := creator._color_refs["hair_color"].picker as ColorPickerButton
	var original_hex := str(creator._working.get("hair_color_hex", ""))
	if await _focus_by_tab(swatch):
		await _pad(JOY_BUTTON_A)
		_check(swatch.get_popup().visible, "pad opens custom color swatch")
		await _pad(JOY_BUTTON_B)
		_check(not swatch.get_popup().visible and swatch.has_focus(), "color Cancel restores swatch")
		_check(str(creator._working.get("hair_color_hex", "")) == original_hex, "dismissing the custom picker preserves exact preset identity")
	await _exercise_palette(creator)
	await _exercise_expanded_colors(creator)
	await _open_identity(creator)
	if await _focus_by_tab(creator._actions_open):
		await _pad(JOY_BUTTON_A)
		_check(creator._actions_panel.visible, "raw pad opens character actions")
		await _pad(JOY_BUTTON_B)
		_check(not creator._actions_panel.visible and creator._actions_open.has_focus(), "actions Cancel restores opener")
	await _key(KEY_ESCAPE)
	_check(tree.current_scene is MainMenu and _focused_text() == "New Game", "Back restores original title action")
	_check(not FileAccess.file_exists(PlayerCharacter.SETTINGS_FILE), "draft Back does not write selected settings")
	var editor := _find_button(tree.current_scene, "Character Creator")
	if await _focus_by_tab(editor):
		await _key(KEY_ENTER)
	creator = tree.current_scene as CharacterCreator
	if not _check(creator != null, "keyboard reaches Editors → Character Creator"):
		tree.quit(1)
		return
	_check(_find_button(creator, "Select") != null, "editor primary action")
	_check(not OverworldBootParams.creator_starts_overworld, "launch flag reset")
	await _exercise_authoring(creator)
	await _exercise_pack(creator)
	if "--extras" in OS.get_cmdline_user_args():
		await _exercise_save_picker(creator)
	var select := _find_button(creator, "Select")
	if await _focus_by_tab(select):
		await _key(KEY_ENTER)
	_check(tree.current_scene is MainMenu and _focused_text() == "Character Creator", "Select commits and restores editor entry")
	_check(FileAccess.file_exists(PlayerCharacter.SETTINGS_FILE), "Select writes disposable settings")

	if "--existing" in OS.get_cmdline_user_args():
		await _focus_by_tab(_find_button(tree.current_scene, "Enter the Overworld"))
		await _pad(JOY_BUTTON_A)
		_check(not tree.current_scene is CharacterCreator, "existing Enter the Overworld bypasses creator")
		await _wait_for_rochester()
		tree.quit(0 if _failures == 0 else 1)
		return

	# Reset only the isolated fixture and drive the other production entry.
	DirAccess.remove_absolute(PlayerCharacter.SETTINGS_FILE)
	var enter := _find_button(tree.current_scene, "Enter the Overworld")
	if await _focus_by_tab(enter):
		await _pad(JOY_BUTTON_A)
	creator = tree.current_scene as CharacterCreator
	if _check(creator != null and OverworldBootParams.creator_starts_overworld, "fresh Enter the Overworld opens creator"):
		if "--boot" in OS.get_cmdline_user_args():
			await _focus_by_tab(_find_button(creator, "Start Game"))
			await _pad(JOY_BUTTON_A)
			await _wait_for_rochester()
		else:
			await _pad(JOY_BUTTON_B)
			_check(tree.current_scene is MainMenu and _focused_text() == "Enter the Overworld", "pad Back restores Overworld entry")
		print("FQ_CREATOR size ", DisplayServer.window_get_size(), " canvas ", get_viewport().get_visible_rect().size)
	tree.quit(0 if _failures == 0 else 1)


func _exercise_preview(creator: CharacterCreator) -> void:
	if not await _focus_by_tab(creator._preview_interact):
		return
	var yaw := creator._preview_model.rotation.y
	var zoom := creator._zoom_target
	await _axis(JOY_AXIS_RIGHT_X, 1.0)
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_check(not is_equal_approx(creator._preview_model.rotation.y, yaw), "raw right stick rotates the focused preview")
	_check(creator._zoom_target > zoom, "raw trigger zooms the focused preview")
	await _pad(JOY_BUTTON_A)
	if _check(creator._preview_editing, "raw pad enters gaze preview"):
		var target := creator._reticle_uv
		await _axis(JOY_AXIS_LEFT_X, 1.0)
		_check(creator._reticle_uv.x > target.x, "raw stick moves gaze target")
		await _pad(JOY_BUTTON_B)
		_check(not creator._preview_editing and creator._preview_interact.has_focus(), "gaze Cancel restores preview focus")
	if await _focus_by_tab(creator._anim_dropdown):
		var previous := creator._anim_dropdown.selected
		await _pad(JOY_BUTTON_A)
		await _pad(JOY_BUTTON_DPAD_DOWN)
		await _pad(JOY_BUTTON_A)
		_check(creator._anim_dropdown.selected != previous, "raw pad selects a different preview animation")


func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	await _frames(4)
	event = event.duplicate()
	event.axis_value = 0.0
	Input.parse_input_event(event)
	await _frames()


func _exercise_stick(opener: Control) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.axis = JOY_AXIS_LEFT_Y
	motion.axis_value = 1.0
	Input.parse_input_event(motion)
	await _frames()
	var first := get_viewport().gui_get_focus_owner()
	_check(first != null and first != opener, "raw left-stick axis moves focus")
	await get_tree().create_timer(0.48).timeout
	var held := get_viewport().gui_get_focus_owner()
	_check(held != null and held != first, "held left stick repeats focus movement")
	motion = motion.duplicate()
	motion.axis_value = 0.0
	Input.parse_input_event(motion)
	await _frames()
	await _focus_by_tab(opener)


func _exercise_save_picker(creator: CharacterCreator) -> void:
	ProfileMgr.create_profile("Creator Contract", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	creator._refresh_action_states()
	if not await _focus_by_tab(creator._actions_open):
		return
	await _pad(JOY_BUTTON_A)
	if not await _focus_by_tab(creator._save_mod_btn):
		return
	await _pad(JOY_BUTTON_A)
	var picker: ModpackPicker
	for candidate: Node in creator.find_children("*", "Control", true, false):
		if candidate is ModpackPicker and candidate.visible:
			picker = candidate
			break
	if _check(picker != null, "pad opens Save to Modpack from character actions"):
		_check(picker.is_ancestor_of(get_viewport().gui_get_focus_owner()), "modpack picker owns focus")
		await _pad(JOY_BUTTON_B)
		_check(not is_instance_valid(picker) and creator._actions_open.has_focus(), "modpack Cancel restores actions")
	_check(not FileAccess.file_exists(ProfileMgr.get_custom_cards_dir().path_join("characters.json")),
		"cancelled modpack save leaves the profile pack untouched")


func _exercise_dye(creator: CharacterCreator) -> void:
	var slot := EquipmentData.Slot.ARMOR
	# Seed one dyeable garment in this private draft, then exercise the actual controls.
	creator._on_clothing_item_picked("archmagetunic", slot)
	var opener := creator._clothing_rows[slot].opener as Button
	if not await _focus_by_tab(opener):
		return
	await _key(KEY_ENTER)
	var palette := creator._palette
	if not _check(palette.visible and palette._tiles[0].has_focus(), "garment opens its own named colorways"):
		return
	await _key(KEY_RIGHT)
	await _key(KEY_ENTER)
	var id := str(creator._palette_options()[1])
	_check(not palette.visible and opener.has_focus() and creator._working_loadout_palettes.get(slot) == id,
		"keyboard garment preset applies actual registry ID and restores opener")


func _exercise_palette(creator: CharacterCreator) -> void:
	var refs := creator._color_refs["hair_color"] as Dictionary
	var opener := refs.opener as Button
	if not await _focus_by_tab(opener):
		return
	var start := int(creator._working.hair_color)
	var original_hex := str(creator._working.get("hair_color_hex", ""))
	await _key(KEY_ENTER)
	var palette := creator._palette
	var initial_focus := start if original_hex.is_empty() else 0
	if not _check(palette.visible and palette._tiles[initial_focus].has_focus(), "palette opens on equipped preset or first choice for a custom color"):
		return
	var tile_position := palette._tiles[initial_focus].get_index()
	var key := KEY_LEFT if tile_position % palette._grid.columns > 0 or tile_position == palette._grid.get_child_count() - 1 else KEY_RIGHT
	await _key(key)
	var target := palette._tiles.find(get_viewport().gui_get_focus_owner())
	_check(target >= 0 and target != initial_focus, "keyboard moves focus within the palette")
	await _key(KEY_ESCAPE)
	_check(not palette.visible and opener.has_focus() and int(creator._working.hair_color) == start
		and str(creator._working.get("hair_color_hex", "")) == original_hex, "palette Escape preserves exact color and restores opener")
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_DPAD_LEFT if key == KEY_LEFT else JOY_BUTTON_DPAD_RIGHT)
	await _pad(JOY_BUTTON_A)
	_check(not palette.visible and opener.has_focus() and int(creator._working.hair_color) == target,
		"D-pad confirms a named preset, applies it and restores its opener")
	_check(refs.value.text == CosmeticsCatalog.HAIR_COLORS[target].name and str(creator._working.get("hair_color_hex", "")).is_empty(),
		"chosen name and preset override agree")
	await _pad(JOY_BUTTON_A)
	_check(palette._tiles[target].has_focus() and palette._tiles[target].button_pressed, "reopened palette focuses equipped preset")
	await _pad(JOY_BUTTON_DPAD_RIGHT if key == KEY_LEFT else JOY_BUTTON_DPAD_LEFT)
	_check(palette._tiles[target].button_pressed and not palette._tiles[target].has_focus(), "equipped check stays visible as focus moves")
	await _capture("hair-palette")
	await _pad(JOY_BUTTON_B)
	_check(not palette.visible and opener.has_focus() and int(creator._working.hair_color) == target,
		"pad Cancel preserves chosen preset and restores opener")
	await _capture("appearance-edit")
	await _click(opener)
	if _check(palette.visible, "mouse opens the preset grid after controller use"):
		await _click(palette._tiles[initial_focus])
		_check(not palette.visible and opener.has_focus() and int(creator._working.hair_color) == initial_focus,
			"mouse selects a preset and restores the opener")


func _exercise_expanded_colors(creator: CharacterCreator) -> void:
	var hair := creator._color_refs["hair_color"].opener as Button
	var palette := creator._palette
	var start := int(creator._working.hair_color)
	_check(not CosmeticsCatalog.HAIR_COLORS[start].get("dyed", false), "fresh avatars default to natural hair, not rainbow dyes")
	_check(CosmeticsCatalog.normalize({"hair_color": 6, "skin": 5}).hair_color == 6
		and CosmeticsCatalog.HAIR_COLORS[6].name == "Teal"
		and CosmeticsCatalog.SKIN_TONES[5].color == Color(0.28, 0.21, 0.17), "legacy save indices and tints are stable")
	if await _focus_by_tab(hair):
		await _pad(JOY_BUTTON_A)
		_check(palette._grid.get_child_count() == 18 and palette._dye_grid.get_child_count() == 14, "palette separates 18 natural and 14 dyed swatches")
		var last_natural := palette._grid.get_child(palette._grid.get_child_count() - 1) as Button
		last_natural.grab_focus()
		await _pad(JOY_BUTTON_DPAD_DOWN)
		var focused := get_viewport().gui_get_focus_owner() as Button
		if _check(focused != null and focused.get_parent() == palette._dye_grid, "D-pad moves from natural hair into Rainbow Dyes"):
			var target := palette._tiles.find(focused)
			await _pad(JOY_BUTTON_A)
			_check(int(creator._working.hair_color) == target and hair.has_focus(), "rainbow dye records original catalog index and restores focus")
			_check(CosmeticsCatalog.effective_hair_color(creator._working) == CosmeticsCatalog.HAIR_COLORS[target].color, "rainbow dye resolves to the player avatar tint")
			await _pad(JOY_BUTTON_A)
			_check(palette._tiles[target].has_focus() and palette._tiles[target].button_pressed,
				"reopening scrolls back to the selected rainbow dye")
			await _capture("rainbow-hair")
		if palette.visible:
			await _pad(JOY_BUTTON_B)
	var skin := creator._color_refs["skin"].opener as Button
	if await _focus_by_tab(skin):
		await _key(KEY_ENTER)
		_check(palette._grid.get_child_count() == 24 and not palette._dye_grid.visible, "skin picker shows 24 skin tones, no hair grouping")
		var target := 23
		palette._tiles[target].grab_focus()
		await _frames(4)
		await _capture("skin-tones")
		await _key(KEY_ENTER)
		_check(int(creator._working.skin) == target and skin.has_focus()
			and CosmeticsCatalog.effective_skin_color(creator._working) == CosmeticsCatalog.SKIN_TONES[target].color,
			"keyboard selects a deep skin tint and preserves the canonical index")


func _open_identity(creator: CharacterCreator) -> void:
	if creator._rail.is_visible_in_tree():
		var category := creator._category_buttons[1]
		if not await _focus_by_tab(category):
			return
		await _pad(JOY_BUTTON_DPAD_UP)
		await _pad(JOY_BUTTON_A)
		_check(creator._category_buttons[0].button_pressed and not category.button_pressed, "category rail retains exactly one selection")
	elif await _focus_by_tab(creator._section_picker):
		await _pad(JOY_BUTTON_A)
		_check(creator._section_picker._custom_popup_open, "raw pad opens searchable category")
		await _pad(JOY_BUTTON_DPAD_UP)
		await _pad(JOY_BUTTON_A)
	_check(creator._active_section == 0, "raw D-pad and confirm select Identity")


func _exercise_authoring(creator: CharacterCreator) -> void:
	await _open_identity(creator)
	if not _check(creator._active_section == 0, "identity reachable by pad"):
		return
	if not await _focus_by_tab(creator._name_input):
		return
	var previous := creator._name_input.text
	await _type_character(KEY_X, "x")
	_check(creator._name_input.text != previous, "keyboard edits optional Name field")
	await _pad(JOY_BUTTON_B)
	_check(creator._name_input.text == previous and creator._name_input.has_focus() and not creator._name_input.is_editing(),
		"pad Cancel reverts text draft and retains field focus")
	await _pad(JOY_BUTTON_A)
	await _type_character(KEY_Y, "y")
	await _pad(JOY_BUTTON_A)
	_check(creator._name_input.text != previous and creator._name_input.has_focus() and not creator._name_input.is_editing(),
		"pad Confirm commits text edit and retains field focus")
	await _key(KEY_TAB)
	await _pad(JOY_BUTTON_B)
	_check(get_tree().current_scene == creator, "text edit Back stays inside creator")


func _type_character(code: Key, value: String) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.unicode = value.unicode_at(0)
	await _dispatch(event)


func _click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = control.get_global_rect().get_center()
	event.global_position = event.position
	for down in [true, false]:
		event.pressed = down
		get_viewport().push_input(event, true)
		await _frames()


func _wheel(hover: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_WHEEL_UP
	event.position = hover.get_global_rect().get_center()
	event.global_position = event.position
	event.pressed = true
	get_viewport().push_input(event, true)
	await _frames()


func _check_layout(creator: CharacterCreator) -> void:
	var bounds := get_viewport().get_visible_rect()
	var primary := _find_button(creator, "Start Game")
	_check(primary != null and bounds.encloses(primary.get_global_rect().grow(-0.1)), "primary action inside canvas")
	_check(bounds.encloses(creator._inspector.get_global_rect().grow(-0.1)), "inspector inside canvas")
	_check(creator._compact or bounds.encloses(creator._preview_frame.get_global_rect().grow(-0.1)), "preview inside canvas")
	var refs := creator._color_refs["hair_color"] as Dictionary
	var grid_button := refs.opener as Button
	var strip := grid_button.get_parent() as HBoxContainer
	var before := strip.get_child(0) as Button
	var after := strip.get_child(2) as Button
	_check(before.get_global_rect().end.x <= grid_button.global_position.x
		and grid_button.get_global_rect().end.x <= after.global_position.x
		and absf(before.get_global_rect().end.x - grid_button.global_position.x) <= 2,
		"preset opener sits in a connected strip between the steppers")
	_check((refs.value as Label).get_global_rect().end.y <= strip.global_position.y
		and (refs.picker as ColorPickerButton).get_global_rect().end.y <= strip.global_position.y,
		"current value and custom swatch sit above their step controls")
	print("FQ_CREATOR layout ", DisplayServer.window_get_size(), " canvas ", bounds.size, " creator ", creator.size,
		" inspector ", creator._inspector.size, " preview ", creator._preview_frame.size, " compact ", creator._compact)


func _exercise_pack(creator: CharacterCreator) -> void:
	# Direct domain checks complement the raw-input title and editing routes.
	var a := "user://mods/creator_contract_a/"
	var b := "user://mods/creator_contract_b/"
	creator._working_name = "Creator Contract"
	creator._select_preset(31, "hair_color")
	creator._select_preset(23, "skin")
	creator._tattoo_design = TattooDesign.new()
	creator._tattoo_design.add_stroke(&"pen", PackedVector2Array([Vector2(0.3, 0.4)]), 0.02, Color.FIREBRICK)
	creator._save_mod_character_to("creator_contract_a", a)
	var saved: Variant = creator._read_character_list(a.path_join("characters.json"))
	if _check(saved is Array and saved.size() == 1, "named pack contains one character"):
		var saved_colors := CosmeticsCatalog.normalize(saved[0].cosmetics)
		_check(saved_colors.hair_color == 31 and saved_colors.skin == 23, "expanded palettes survive character pack save and reload")
		var tattoo := TattooDesign.from_json(saved[0].cosmetics.get("tattoo"))
		_check(tattoo != null and tattoo.strokes.size() == 1, "tattoo survives serialized preset")
		_check(creator._working_def != null and creator._working_def.mod_id == "creator_contract_a", "save reselects owning pack")
	creator._save_mod_character_to("creator_contract_b", b)
	_check(creator._working_def != null and creator._working_def.mod_id == "creator_contract_b", "same name in second pack selects distinct identity")
	creator._delete_from_pack("creator_contract_b", b, "creator_contract")
	var surviving: Variant = creator._read_character_list(a.path_join("characters.json"))
	var removed: Variant = creator._read_character_list(b.path_join("characters.json"))
	_check(surviving is Array and surviving.size() == 1 and removed is Array and removed.is_empty(), "deleting from second pack preserves first pack")
	var damaged_path := b.path_join("characters.json")
	var damaged := FileAccess.open(damaged_path, FileAccess.WRITE)
	damaged.store_string("{damaged")
	damaged.close()
	creator._save_mod_character_to("creator_contract_b", b)
	_check(FileAccess.get_file_as_string(damaged_path) == "{damaged", "save refuses to overwrite unreadable character list")


func _wait_for_rochester() -> void:
	var deadline := Time.get_ticks_msec() + 75000
	while Time.get_ticks_msec() < deadline:
		var scene := get_tree().current_scene
		if scene != null:
			var router := scene.get_node_or_null("MapRouter") as MapRouter
			if router != null and router.current_map_id == FestQuestMapLayer.START_MAP and not router._transitioning:
				_check(not OverworldBootParams.creator_starts_overworld, "Start Game boots Rochester and clears flag")
				return
		await get_tree().process_frame
	_check(false, "Start Game opens Rochester before deadline")


func _focus_by_tab(target: Control) -> bool:
	if target == null:
		return _check(false, "target exists in production UI")
	for i in range(110):
		if target.has_focus():
			return true
		await _key(KEY_TAB)
	return _check(false, "Tab can reach " + str(target))


func _find_button(root: Node, label: String) -> Button:
	for child: Button in root.find_children("*", "Button", true, false):
		if child.text == label and child.is_visible_in_tree() and not child.disabled:
			return child
	return null


func _focused_text() -> String:
	var control := get_viewport().gui_get_focus_owner()
	return control.text if control is Button else ""


func _key(code: Key, shift: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.shift_pressed = shift
	await _dispatch(event)


func _pad(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	await _dispatch(event)


func _dispatch(event: InputEvent) -> void:
	event.pressed = true
	Input.parse_input_event(event)
	await get_tree().process_frame
	var released := event.duplicate() as InputEvent
	released.pressed = false
	Input.parse_input_event(released)
	await _frames()


func _frames(count: int = 2) -> void:
	for i in range(count):
		await get_tree().process_frame


func _capture(name: String) -> void:
	if "--capture" not in OS.get_cmdline_user_args():
		return
	await _frames(4)
	await RenderingServer.frame_post_draw
	var path := _evidence.path_join(name + ".png")
	if "--window-capture" in OS.get_cmdline_user_args():
		# Xwayland omits screen_get_image. Capture only the game's native X11 window,
		# including the letterbox that is outside Godot's rendered viewport texture.
		var xid := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
		if not _check(DisplayServer.get_name() == "X11" and xid > 0, "native X11 game window available"):
			return
		var result := OS.execute("import", ["-silent", "-window", "0x%x" % xid, path])
		if _check(result == 0, "captured " + path):
			var capture := Image.load_from_file(path)
			_check(capture != null and capture.get_size() == DisplayServer.window_get_size(), "capture covers the native window")
	else:
		_check(get_viewport().get_texture().get_image().save_png(path) == OK, "captured " + path)


func _check(result: bool, label: String) -> bool:
	print("FQ_CREATOR ", "PASS " if result else "FAIL ", label)
	if not result:
		_failures += 1
	return result
