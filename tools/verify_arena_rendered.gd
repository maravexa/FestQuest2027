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
	var icons: Array = CardDatabase.query([Constants.Season.S25], [], &"").filter(func(c: CardDefinition) -> bool: return c.card_class == Constants.CardClass.ICON)
	CardCollectionMgr.add_card(icons[0].id, "verification")
	IconArenaSaveManager.set_deck([icons[0].id])
	for dimensions: Vector2i in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,600), Vector2i(1024,768)]:
		get_window().size = dimensions
		for enlarged: bool in [false, true]:
			UITextStandard._min_physical_px_cache = 24.0 if enlarged else 12.0
			var menu: IAMainController = load("res://icon_arena/scenes/ia_main.tscn").instantiate()
			add_child(menu)
			await frames()
			var suffix := "%dx%d_%s" % [dimensions.x, dimensions.y, "large" if enlarged else "normal"]
			print("CANVAS %s window=%s canvas=%s" % [suffix, get_window().size, get_viewport().get_visible_rect().size])
			check(menu._quickplay.get_theme_color("font_color").is_equal_approx(MenuStyle.QUICK_PLAY_SILVER), "Quick Play retains semantic silver")
			check(menu._menu.position.y >= 0 and menu._quickplay.get_global_rect().position.y >= ProfileBar.BAR_BOTTOM, "Main controls clear profile bar")
			await capture("main_" + suffix)
			menu._quickplay.pressed.emit()
			menu._operative_opt.set_item_text(0, "A deliberately long operative identification for layout verification with a further localized character title")
			menu._refresh_admission()
			menu._admission.text += " At timeout only a sole nonzero leader wins; tied and scoreless rounds are defeats."
			await frames()
			check(menu._operative_name.visible and menu._operative_name.get_line_count() >= 2, "Full long operative identity reflows below selector")
			var start := menu._start.get_global_rect()
			check(get_viewport().get_visible_rect().encloses(start), "Start remains within actual canvas")
			check(not start.intersects(menu._operative_opt.get_global_rect()), "Setup content and footer do not overlap")
			check(menu._operative_opt.size.x <= 680, "Selector retains bounded preferred width")
			check(menu._admission.get_line_count() >= 2, "Rules reflow beside setup controls")
			print("TEXT floor=%s body=%s standard=%s aspect=%s" % [UITextStandard.min_physical_px(), menu._admission.get_theme_font_size("font_size"), UITextStandard.size_for(UITextStandard.Role.BODY, menu._admission, 1.0, 22), get_window().content_scale_aspect])
			await capture("setup_" + suffix)
			menu._start.pressed.emit()
			await frames()
			var match_view: IAMatchController = menu._match_instance
			if match_view._pause_overlay != null: match_view._resume_from_pause()
			for frame: int in 12: await get_tree().physics_frame
			var camera_delta := match_view._rig.get_camera_position() - match_view._world.player_pawn.global_position
			print("CAMERA player=%s camera=%s" % [match_view._world.player_pawn.global_position, match_view._rig.get_camera_position()])
			check(camera_delta.z > 2.0, "Third-person camera stays behind the operative at spawn")
			match_view._touch.visible = true # Synthetic touch presentation, not a hardware claim.
			match_view._layout_device_hud()
			await frames()
			for region: Dictionary in match_view._touch._regions:
				var bounds: Rect2 = region.rect
				var touch_rect := Rect2(bounds.position * match_view.size, bounds.size * match_view.size)
				check(not touch_rect.intersects(match_view._health_cluster.get_global_rect()), "Health clears touch regions")
				check(not touch_rect.intersects(match_view._ammo_label.get_global_rect()), "Weapon readout clears touch regions")
			await capture("touch_match_" + suffix)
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
func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	if folder != "":
		get_viewport().get_texture().get_image().save_png(folder.path_join("arena_" + label + ".png"))
		captures += 1
