extends Node
var failures := 0
var captures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func frames(count := 10) -> void:
	for i: int in count: await get_tree().process_frame
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2); return
	_run.call_deferred()
func _run() -> void:
	ProfileMgr.create_profile("Arena layout", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	var icons: Array = CardDatabase.query([Constants.Season.S25], [], &"").filter(func(c: CardDefinition) -> bool: return c.card_class == Constants.CardClass.ICON and c.attack_ability != null)
	var roster: Array[StringName] = []
	for i: int in 8:
		CardCollectionMgr.add_card(icons[i].id, "verification")
		roster.append(icons[i].id)
	for dimensions: Vector2i in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,600), Vector2i(1024,768), Vector2i(2560,1080)]:
		get_window().size = dimensions
		for enlarged: bool in [false, true]:
			IconArenaSaveManager.set_deck([roster[0]])
			UITextStandard._min_physical_px_cache = 24.0 if enlarged else 12.0
			var menu: IAMainController = load("res://icon_arena/scenes/ia_main.tscn").instantiate()
			get_tree().root.add_child(menu)
			get_tree().current_scene = menu
			await frames()
			var suffix := "%dx%d_%s" % [dimensions.x, dimensions.y, "large" if enlarged else "normal"]
			print("CANVAS %s window=%s canvas=%s render=%s" % [suffix, get_window().size, get_viewport().get_visible_rect().size, get_viewport().get_texture().get_size()])
			check(menu._quickplay.get_global_rect().position.y >= ProfileBar.BAR_BOTTOM, "Main clears profile bar")
			await capture("main_" + suffix)
			menu._quickplay.pressed.emit()
			await frames()
			UIThemeMgr.theme_changed.emit(&"arena_menu")
			await frames()
			check(menu._start.has_focus(), "Ready match focuses green Start immediately")
			check(menu._start.get_theme_color("font_color").is_equal_approx(MenuStyle.DEV_TOOL_GREEN), "Start uses persistent green semantic style")
			check(not menu._roster_screen.visible and not menu._options_screen.visible, "Ready screen does not expose four selector grids")
			check(not has_dropdown(menu._setup), "Quick Play has no dropdown selectors")
			check_screen_fit(menu._setup, "Ready")
			check(menu._summary_title.text == "Deathmatch" and menu._summary_rules.text.contains("2 AI opponents"), "Ready summary describes actual default match")
			check(menu._setup.body.get_global_rect().encloses(menu._match_options.get_global_rect()), "Match options remains visible beside operative")
			await check_art(menu._operative_preview, "Ready operative")
			await capture("ready_sparse_" + suffix)
			IconArenaSaveManager.set_deck(roster)
			await click(menu._roster_action)
			await frames(20)
			var picker: ImagePickerGrid = menu._operative_picker
			check(picker.get_script().get_base_script().resource_path == "res://shared/ui/image_picker_grid.gd" and picker._grid is VirtualAssetGrid, "Operative chooser reuses actual shared picker and virtual grid")
			var choices: Array[AssetEntry] = picker.entries.duplicate()
			choices[0].name = "A deliberately long operative identification with a further localized title"
			picker.set_choices(choices)
			await frames(20)
			var grid: VirtualAssetGrid = picker._grid
			check(grid._items.size() == 8 and grid._columns == 4 and grid._bound.size() == 8, "Dense roster shows all eight choices in two rows")
			check_screen_fit(menu._roster_screen, "Choose Operative")
			var first: Button = grid._bound.get(0)
			check(first != null, "First operative is rendered")
			if first != null:
				var label: Label = first.get_node("ChoiceName")
				check(label.get_line_count() >= 2 and label.get_visible_line_count() == label.get_line_count(), "Long operative identity wraps without clipping")
				check(label.get_theme_font_size("font_size") == UITextStandard.size_for(UITextStandard.Role.BODY, label, 1.0, 28), "Cell label uses responsive text metrics")
				first.grab_focus()
				await pad(JOY_BUTTON_DPAD_RIGHT)
				check(grid._focus_path == String(roster[1]), "Real controller dpad moves shared picker focus")
			await check_art(picker, "Roster")
			await capture("operative_chooser_" + suffix)
			# Release outside the tile must cancel, as touch scrolling must not choose an operative.
			var second: Button = grid._bound.get(1)
			if second != null:
				await drag_cancel(second)
				check(menu._roster_screen.visible and menu._selected_operative() == roster[0], "Drag release outside does not select an operative")
				second.grab_focus()
				await pad(JOY_BUTTON_A)
			check(menu._setup.visible and menu._selected_operative() == roster[1], "Controller confirm chooses operative and returns to ready screen")
			check(menu._roster_action.has_focus(), "Returning restores focus to Change Operative")
			await frames()
			await capture("ready_changed_" + suffix)
			await click(menu._roster_action)
			await frames()
			await pad(JOY_BUTTON_B)
			check(menu._setup.visible and menu._roster_action.has_focus(), "Controller cancel closes chooser and restores focus")
			await click(menu._roster_action)
			await frames()
			var long_cell: Button = picker._grid._bound.get(0)
			if long_cell != null: await click(long_cell)
			await frames()
			check_screen_fit(menu._setup, "Ready with long name")
			await capture("ready_long_name_" + suffix)
			picker.set_selected_path(String(roster[1]))
			menu._refresh_admission()
			await click(menu._match_options)
			await frames()
			await click(menu._view_buttons[1])
			check(menu._view_mode == 1 and menu._view_buttons[1].button_pressed, "Camera choice uses clear selected state")
			check_screen_fit(menu._options_screen, "Standard options")
			await capture("match_options_" + suffix)
			var practice: Button
			for button: Button in menu._options_body.find_children("*", "Button", true, false):
				if button.text == "PRACTICE MODES": practice = button
			await click(practice)
			await frames()
			check_screen_fit(menu._options_screen, "Expanded practice options")
			await click(menu._mode_buttons[&"ctf"])
			check(menu._mode_id == &"ctf" and menu._summary_rules.text.contains("Practice only"), "Prototype modes explicitly disclose no progression")
			await capture("practice_options_" + suffix)
			# Keyboard Escape steps back only one level and retains settings.
			await key(KEY_ESCAPE)
			check(menu._setup.visible and menu._view_mode == 1 and menu._match_options.has_focus(), "Keyboard cancel returns from options with focus and choices intact")
			await click(menu._match_options)
			await system_back(2)
			check(menu._setup.visible and menu._view_mode == 1 and menu._mode_id == &"ctf" and menu._match_options.has_focus(), "Repeated Android Back returns one level with settings and focus intact")
			await click(menu._roster_action)
			await system_back()
			check(menu._setup.visible and menu._roster_action.has_focus(), "Android Back closes the operative chooser")
			if dimensions == Vector2i(1280,720) and not enlarged:
				var custom := IAMapLibrary.default_map().duplicate(true) as IAMapDef
				custom.id = &"arena_setup_fixture"
				custom.display_name = "Custom Arena"
				IAMapLibrary.register_mod_map(custom, "arena_setup_fixture")
				menu._show_options()
				await frames()
				check(menu._map_buttons.size() == 2, "Multiple arenas expose map actions only when needed")
				await click(menu._map_buttons[custom.id])
				check(menu._selected_map_id() == custom.id and menu._summary_map.text == custom.display_name, "Custom arena identity and summary stay in sync")
				menu.handle_back()
				IAMapLibrary.unregister_mod("arena_setup_fixture")
				menu._refresh_admission()
				check(menu._selected_map_id() == IAMapLibrary.PROVING_GROUND_ID, "Removed custom arena falls back before admission")
			menu._mode_id = &"deathmatch"
			menu._select_view(0)
			var back: Button = menu._setup.actions.get_child(0)
			await tap(back)
			check(menu._menu.visible and menu._quickplay.has_focus(), "Touch Back returns to the Arena title")
			await tap(menu._quickplay)
			check(menu._setup.visible, "Touch Quick Play opens the setup")
			await system_back()
			check(menu._menu.visible and menu._quickplay.has_focus(), "Android Back on Ready returns to the title")
			menu._quickplay.pressed.emit()
			await frames()
			check(menu._selected_operative() == roster[1], "Reopening Quick Play preserves operative")
			if enlarged:
				await tap(menu._start)
			else:
				await key(KEY_ENTER)
			await frames()
			var match_view: IAMatchController = menu._match_instance
			if match_view._pause_overlay != null: match_view._resume_from_pause()
			for frame: int in 12: await get_tree().physics_frame
			var rig := match_view._rig
			var backward := Vector3(sin(rig.get_yaw()),0,cos(rig.get_yaw()))
			check((rig.get_camera_position()-match_view._world.player_pawn.global_position).dot(backward)>2.0,"Third-person camera stays behind operative in its current heading")
			match_view._touch.visible = true
			match_view._layout_device_hud()
			await frames()
			for region: Dictionary in match_view._touch._regions:
				var bounds: Rect2 = region.rect
				var rect := Rect2(bounds.position * match_view.size, bounds.size * match_view.size)
				check(not rect.intersects(match_view._health_cluster.get_global_rect()) and not rect.intersects(match_view._ammo_label.get_global_rect()), "HUD clears all touch controls including zoom")
			await capture("touch_match_" + suffix)
			if dimensions == Vector2i(1920,1080) and not enlarged:
				match_view._world.set_physics_process(false)
				match_view._view_mode = IATPSCameraRig.ViewMode.FIRST_PERSON
				match_view._apply_view_mode()
				match_view._touch.visible = false
				for type: int in IAWeapon.ammo_types():
					var card := icons[0].duplicate(true) as CardDefinition
					card.attack_ability = card.attack_ability.duplicate(true)
					card.attack_ability.attack_type = type
					card.attack_ability.element = Constants.ElementType.FIRE
					var weapon := IAWeapon.from_card_ability(card, false)
					match_view._world.player_pawn.equip_attack_weapon(weapon)
					await frames()
					if type == Constants.AttackType.SPELL:
						var pawn := match_view._world.player_pawn
						var effects: Array = pawn._spell_energy if pawn.has_spell_hand_mounts() else match_view._view_spell_fallback.get_children()
						check(match_view._view_weapon == null and effects.size() == 2 and effects.all(func(energy: Node3D) -> bool: return energy.is_visible_in_tree()), "First-person spell shows both elemental effects")
					else:
						check(match_view._view_weapon != null and match_view._view_weapon.visible and match_view._view_weapon.weapon == weapon, "First-person visual matches active style")
					await capture("weapon_" + weapon.style_label().to_lower())
			await system_back(2)
			check(menu._match_instance == match_view and match_view._pause_overlay != null and match_view._world.process_mode == Node.PROCESS_MODE_DISABLED, "Android Back pauses the live skirmish once")
			await capture("pause_" + suffix)
			await system_back()
			check(menu._match_instance == match_view and match_view._pause_overlay == null and match_view._world.process_mode != Node.PROCESS_MODE_DISABLED, "Android Back resumes the same skirmish")
			get_tree().current_scene = self
			menu.queue_free()
			await frames()
	IconArenaSaveManager.set_deck([])
	var empty_menu: IAMainController = load("res://icon_arena/scenes/ia_main.tscn").instantiate()
	add_child(empty_menu)
	empty_menu._quickplay.pressed.emit()
	await frames(20)
	check(empty_menu._start.disabled and empty_menu._roster_action.has_focus(), "Empty roster gives focus to recovery action and disables Start")
	check_screen_fit(empty_menu._setup, "Ready with empty roster")
	await capture("empty_roster")
	empty_menu.queue_free()
	await frames()
	UITextStandard._min_physical_px_cache = -1.0
	for template: Node in UnitModelFactory._cache.values(): template.free()
	UnitModelFactory._cache.clear()
	check(captures == 94, "All 94 required contexts captured")
	print("ARENA RENDERED: PASS (%d captures; %d failures)" % [captures, failures] if failures == 0 else "ARENA RENDERED: FAIL (%d failures)" % failures)
	AudioMgr.request_quit(0 if failures == 0 else 1)
func has_dropdown(node: Node) -> bool:
	if node is OptionButton: return true
	for child: Node in node.get_children():
		if has_dropdown(child): return true
	return false

func check_screen_fit(screen: Control, label: String) -> void:
	var safe := get_viewport().get_visible_rect()
	safe.position.y += ProfileBar.BAR_BOTTOM
	safe.size.y -= ProfileBar.BAR_BOTTOM
	check(screen.scroll == null and safe.encloses(screen.body.get_global_rect()) and safe.encloses(screen.actions.get_global_rect()), label + " body and fixed actions fit below profile bar without scrolling")
	check(not screen.body.get_global_rect().intersects(screen.actions.get_global_rect()), label + " footer clears the body")
	for button: Button in screen.find_children("*", "Button", true, false):
		if button.is_visible_in_tree():
			check(safe.encloses(button.get_global_rect()) and button.size.y >= 72, label + " action is fully visible and touch sized: " + button.text)

func system_back(count: int = 1) -> void:
	for i: int in count:
		get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await frames()

func tap(button: Button) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = get_viewport().get_final_transform() * button.get_global_rect().get_center()
		event.pressed = pressed
		Input.parse_input_event(event)
		await frames(2)
func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	if folder != "":
		get_viewport().get_texture().get_image().save_png(folder.path_join("arena_" + label + ".png"))
		captures += 1

func click(button: Button) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.position = button.get_global_rect().get_center()
		event.pressed = pressed
		get_viewport().push_input(event, true)
		await frames(2)

func check_art(picker: ImagePickerGrid, context: String) -> void:
	await frames(20)
	for cell: Dictionary in picker._cells:
		var button: Button = cell.button
		var art: TextureRect = button.get_node("Artwork")
		check(art.texture != null, context + " loads real card artwork")
		check(art.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED and art.size.x >= button.size.x - 9 and art.size.y >= button.size.y - 9, context + " art fills tile without distortion or icon padding")
		check(button.icon == null, context + " does not use undersized Button icon")

func pad(code: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await frames(3)

func key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await frames(3)

func drag_cancel(button: Button) -> void:
	var origin := button.get_global_rect().get_center()
	var outside := Vector2(20, get_viewport().get_visible_rect().end.y - 20)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	down.position = origin
	down.pressed = true
	get_viewport().push_input(down, true)
	await frames(2)
	var motion := InputEventMouseMotion.new()
	motion.position = outside
	motion.relative = outside - origin
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(motion, true)
	await frames(2)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = outside
	get_viewport().push_input(up, true)
	await frames(2)
