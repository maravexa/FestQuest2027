extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Modes = preload("res://shared/ui/mini_game_mode_placeholder.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func frames(count: int = 12) -> void:
	for _i in count: await get_tree().process_frame
func _ready() -> void:
	if not Guard.require_isolated("Shared menus"): AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Shared menus", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	get_window().size = Vector2i(1920, 1080)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	for path: String in ["res://icons_tcg/scenes/tcg_main.tscn", "res://icons_td/scenes/td_main.tscn", "res://empire_icon/scenes/ei_main.tscn", "res://icon_arena/scenes/ia_main.tscn", "res://icon_brawl/scenes/ib_main.tscn"]:
		var menu: Control = load(path).instantiate()
		viewport.add_child(menu)
		await frames()
		var actions: Array[Button] = []
		if menu is TCGMainController or menu is TDMainController:
			for child: Node in menu._campaign_btn.get_parent().get_children():
				if child is Button: actions.append(child)
		else: actions.assign(menu._main_buttons)
		var labels := actions.map(func(button: Button) -> String: return button.text)
		var expected := ["CAMPAIGN", "QUICKPLAY", "MODS"] if menu is TDMainController else ["CAMPAIGN", "QUICKPLAY", "MULTIPLAYER", "MODS"]
		check(labels == expected, path + " exact ordered primary actions")
		for dimensions: Vector2i in [Vector2i(1024,600), Vector2i(1024,768), Vector2i(1280,720), Vector2i(1920,1080)]:
			viewport.size = dimensions
			await frames()
			for button: Button in actions:
				var rect := button.get_global_rect()
				check(rect.position.y >= ProfileBar.BAR_BOTTOM and Rect2(Vector2.ZERO, Vector2(dimensions)).encloses(rect) and rect.size.y >= 48, path + " " + button.text + " touch geometry " + str(dimensions) + " " + str(rect))
			for button: Button in actions:
				var ancestor := button.get_parent()
				while ancestor != menu and ancestor != null:
					if ancestor is ScrollContainer:
						check(ancestor.get_global_rect().encloses(button.get_global_rect()), "primary action stays within scroll viewport")
					ancestor = ancestor.get_parent()
			await capture(viewport, path.get_file().get_basename() + "-" + str(dimensions.x) + "x" + str(dimensions.y))
		if not menu is TCGMainController and not menu is TDMainController:
			for index: int in ([] if menu is IBMainController else [0, 2]):
				actions[index].grab_focus()
				actions[index].pressed.emit()
				await frames()
				var host = viewport.get_meta(&"owned_ui_overlay_host")
				var placeholder = host.top_modal()
				check(placeholder != null and placeholder.get_script() == Modes and placeholder.mode == actions[index].text, "mode opens its shared truthful placeholder")
				check(viewport.multiplayer.multiplayer_peer == null or viewport.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "placeholder starts no network peer")
				placeholder.queue_free()
				await frames()
				check(viewport.gui_get_focus_owner() == actions[index], "placeholder restores originating action focus")
		if menu is IBMainController:
			actions[0].pressed.emit()
			await frames()
			check(menu._campaign != null and menu._campaign._board.items.get_child_count() == 4, "Brawl Campaign opens the shared four-rarity board")
			check(menu.handle_back(), "Campaign handles Back")
			await frames()
			check(menu._campaign == null and viewport.gui_get_focus_owner() == actions[0], "Campaign Back restores originating action focus")
			actions[2].pressed.emit()
			await frames()
			check(menu._lan_lobby != null and menu._lan._transport == null, "Brawl Multiplayer opens the shared LAN browser")
			check(menu.handle_back(), "LAN lobby handles Back")
			await frames()
			check(menu._lan_lobby == null and viewport.gui_get_focus_owner() == actions[2], "LAN Back restores originating action focus")
		# Real contextual Mods route, Dev Tools toggle and catalogue round trip.
		var mods_action: Button = actions.back()
		mods_action.pressed.emit()
		await frames()
		var mods: UnifiedMods = menu._mods_instance
		check(mods != null and mods._profile_bar.game_context == mods.game_context, "Mods preserves profile-bar context")
		DevTools.set_dev_tools_enabled(false)
		await frames()
		check(not mods._editors_button.visible, "Editors hidden with Dev Tools off")
		mods._open_editors()
		check(mods._profile_bar._dev_console_overlay == null, "hidden Editors refuses invocation")
		DevTools.set_dev_tools_enabled(true)
		await frames()
		check(mods._editors_button.visible and mods._editors_button.get_theme_color("font_color").is_equal_approx(MenuStyle.DEV_TOOL_GREEN), "Editors visible and green")
		mods._editors_button.grab_focus()
		mods._editors_button.pressed.emit()
		await get_tree().create_timer(0.35).timeout
		var console: DevConsoleController = mods._profile_bar._dev_console_overlay
		check(console != null and console._active_page == console.PAGE_EDITORS, "Editors opens its catalogue directly")
		console.back_requested.emit()
		await frames()
		check(viewport.gui_get_focus_owner() == mods._editors_button, "catalogue returns focus to Editors")
		mods.back_requested.emit()
		await frames()
		check(menu._mods_instance == null and viewport.gui_get_focus_owner() == mods_action, "Mods returns focus to its originating action")
		menu.queue_free()
		await frames()
	var brawl: Array[Dictionary] = DevEditorRegistry.entries(DevCheats.Game.ICON_BRAWL)
	var fighter: Dictionary = brawl.filter(func(entry: Dictionary) -> bool: return entry.id == "ib_fighter_editor")[0]
	var owner := Control.new()
	viewport.add_child(owner)
	check(DevEditorRegistry.open(fighter, owner, null, DevCheats.Game.ICON_BRAWL), "Brawl Fighter Editor remains reachable through catalogue")
	await frames()
	var editor = viewport.get_meta(&"owned_ui_overlay_host").top_modal()
	check(editor != null and editor.has_method("request_close"), "Fighter Editor preserves guarded close")
	if editor != null: editor.request_close()
	await frames()
	owner.queue_free()
	viewport.queue_free()
	await frames()
	print("SHARED MENU ROUTES: PASS (0 failures)" if failures == 0 else "SHARED MENU ROUTES: FAIL (%d failures)" % failures)
	AudioMgr.request_quit(0 if failures == 0 else 1)
func capture(viewport: SubViewport, label: String) -> void:
	var folder := OS.get_environment("SHARED_MENUS_CAPTURE_DIR")
	if folder.is_empty(): return
	await RenderingServer.frame_post_draw
	check(viewport.get_texture().get_image().save_png(folder.path_join(label + ".png")) == OK, "capture " + label)
