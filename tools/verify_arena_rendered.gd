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
	for dimensions: Vector2i in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,600), Vector2i(1024,768)]:
		get_window().size = dimensions
		for enlarged: bool in [false, true]:
			IconArenaSaveManager.set_deck([roster[0]])
			UITextStandard._min_physical_px_cache = 24.0 if enlarged else 12.0
			var menu: IAMainController = load("res://icon_arena/scenes/ia_main.tscn").instantiate()
			add_child(menu)
			await frames()
			var suffix := "%dx%d_%s" % [dimensions.x, dimensions.y, "large" if enlarged else "normal"]
			print("CANVAS %s window=%s canvas=%s" % [suffix, get_window().size, get_viewport().get_visible_rect().size])
			check(menu._quickplay.get_global_rect().position.y >= ProfileBar.BAR_BOTTOM, "Main clears profile bar")
			await capture("main_" + suffix)
			menu._quickplay.pressed.emit()
			await frames()
			for picker: ImagePickerGrid in [menu._operative_picker, menu._mode_picker, menu._map_picker, menu._view_picker]:
				check(picker.get_script().get_base_script().resource_path == "res://shared/ui/image_picker_grid.gd", "Actual existing ImagePickerGrid base is reused")
				check(picker._grid is VirtualAssetGrid, "Actual shared virtual grid owns cells and navigation")
			check(not has_dropdown(menu._setup), "Quick Play contains no dropdown selectors")
			await capture("setup_sparse_" + suffix)
			IconArenaSaveManager.set_deck(roster)
			var choices: Array[AssetEntry] = menu._operative_picker.entries.duplicate()
			choices[0].name = "A deliberately long operative identification for layout verification with a further localized character title"
			menu._operative_picker.set_choices(choices)
			await frames(20)
			var start := menu._start.get_global_rect()
			check(get_viewport().get_visible_rect().encloses(start), "Start remains reachable with full roster")
			check(not start.intersects(menu._setup.scroll.get_global_rect()), "Scrolling picker body clears persistent footer")
			var grid: VirtualAssetGrid = menu._operative_picker._grid
			check(grid._items.size() == 8 and grid._columns >= 2, "Dense roster uses multiple columns")
			var first: Button = grid._bound.get(0)
			check(first != null, "First operative is rendered")
			if first != null:
				var label: Label = first.get_node("ChoiceName")
				check(label.get_line_count() >= 2 and label.size.y >= label.get_line_count() * label.get_theme_font("font").get_height(label.get_theme_font_size("font_size")), "Long identity wraps inside its cell without clipping")
				first.grab_focus()
				var right := InputEventAction.new()
				right.action = &"ui_right"; right.pressed = true
				Input.parse_input_event(right)
				await frames(3)
				right = InputEventAction.new(); right.action = &"ui_right"; right.pressed = false
				Input.parse_input_event(right)
				check(grid._focus_path == String(roster[1]), "Controller direction moves logical picker focus")
				var second: Button = grid._bound.get(1)
				if second != null: await click(second)
				check(menu._selected_operative() == roster[1], "Picker selection feeds match operative identity")
			await capture("setup_dense_" + suffix)
			var columns := grid._columns
			menu._setup.preferred_width = 400
			menu._setup._fit()
			await frames(20)
			check(grid._columns < columns and menu._selected_operative() == roster[1], "Narrow host reflows shared grid without losing selection")
			menu._setup.preferred_width = 800
			menu._setup._fit()
			await frames(20)
			menu._setup.scroll.scroll_vertical = 100000
			await frames()
			check(menu._view_picker._grid._bound.size() == 2, "Bottom view choices remain accessible through scrolling")
			await capture("setup_options_" + suffix)
			menu.handle_back()
			menu._quickplay.pressed.emit()
			await frames()
			check(menu._selected_operative() == roster[1], "Reopening Quick Play preserves selected operative")
			menu._start.pressed.emit()
			await frames()
			var match_view: IAMatchController = menu._match_instance
			if match_view._pause_overlay != null: match_view._resume_from_pause()
			for frame: int in 12: await get_tree().physics_frame
			check(match_view._rig.get_camera_position().z - match_view._world.player_pawn.global_position.z > 2.0, "Third-person camera stays behind operative")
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
					check(match_view._view_weapon.visible and match_view._view_weapon.weapon == weapon, "First-person visual matches active style")
					await capture("weapon_" + weapon.style_label().to_lower())
			match_view._show_pause_menu()
			await frames()
			await capture("pause_" + suffix)
			menu.queue_free()
			await frames()
	UITextStandard._min_physical_px_cache = -1.0
	for template: Node in UnitModelFactory._cache.values(): template.free()
	UnitModelFactory._cache.clear()
	print("ARENA RENDERED: PASS (%d captures; %d failures)" % [captures, failures] if failures == 0 else "ARENA RENDERED: FAIL (%d failures)" % failures)
	AudioMgr.request_quit(0 if failures == 0 else 1)
func has_dropdown(node: Node) -> bool:
	if node is OptionButton: return true
	for child: Node in node.get_children():
		if has_dropdown(child): return true
	return false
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
