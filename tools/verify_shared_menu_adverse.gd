extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func frames() -> void:
	for _i in 12: await get_tree().process_frame
func _ready() -> void:
	if not Guard.require_isolated("Adverse menus"): AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("An exceptionally long profile name for checking shared minigame menus", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	get_window().size = Vector2i(1920,1080)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1024,600)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	for index in 24:
		check(not ModLoader.create_modpack("An unusually long Arena content pack title %02d" % index, &"icon_arena").is_empty(), "create disposable contextual pack")
	var foreign := ModLoader.create_modpack("Other game pack", &"icon_brawl")
	var style := UITextStyle.new()
	style.font_size = 40
	UIThemeMgr.get_theme(&"tcg_menu").text_styles[&"text_body"] = style
	UIThemeMgr.get_theme(&"arena_menu").text_styles[&"text_body"] = style
	var menu: Control = load("res://icon_arena/scenes/ia_main.tscn").instantiate()
	viewport.add_child(menu)
	await frames()
	# Native GUI accept driven by a synthetic controller event, with the actual binding installed.
	menu._main_buttons[0].grab_focus()
	var accept := InputEventJoypadButton.new()
	accept.button_index = JOY_BUTTON_A
	accept.pressed = true
	viewport.push_input(accept, true)
	accept = accept.duplicate()
	accept.pressed = false
	viewport.push_input(accept, true)
	await frames()
	var owned = viewport.get_meta(&"owned_ui_overlay_host")
	var modal = owned.top_modal()
	check(modal != null and modal.mode == "CAMPAIGN", "simulated controller Accept opens Campaign placeholder")
	if modal != null:
		var cancel := InputEventAction.new()
		cancel.action = &"ui_cancel"
		cancel.pressed = true
		viewport.push_input(cancel, true)
		await frames()
	check(owned.top_modal() == null and viewport.gui_get_focus_owner() == menu._main_buttons[0], "Back closes deepest screen and restores originating focus")
	menu._main_buttons.back().pressed.emit()
	await frames()
	var mods: UnifiedMods = menu._mods_instance
	DevTools.set_dev_tools_enabled(true)
	await frames()
	check(mods._mod_indicators.size() >= 24 and not mods._mod_indicators.any(func(pair: Array) -> bool: return pair[0] == foreign), "dense Mods list retains contextual filtering")
	var utility: Control = mods._editors_button.get_parent()
	check(Rect2(Vector2.ZERO,Vector2(viewport.size)).encloses(utility.get_global_rect()) and mods._editors_button.size.y >= 48, "enlarged Editors utility stays visible and touch sized")
	var dev := mods._dev_tools_indicator.get_parent() as Button
	var glyph := dev.get_theme_font("font").get_string_size(dev.text, HORIZONTAL_ALIGNMENT_LEFT, -1, dev.get_theme_font_size("font_size"))
	check(glyph.x + dev.get_theme_stylebox("normal").get_minimum_size().x <= dev.size.x, "Dev Tools label remains readable beside its ON/OFF indicator")
	var position := utility.global_position
	(mods._mod_list.get_parent() as ScrollContainer).scroll_vertical = 100000
	await frames()
	check(utility.global_position == position, "dense mod scrolling cannot move Editors/Dev Tools")
	var folder := OS.get_environment("SHARED_MENUS_CAPTURE_DIR")
	if not folder.is_empty():
		await RenderingServer.frame_post_draw
		check(viewport.get_texture().get_image().save_png(folder.path_join("mods-dense-enlarged.png")) == OK, "capture dense enlarged Mods screen")
	mods._editors_button.grab_focus()
	DevTools.set_dev_tools_enabled(false)
	await frames()
	check(not mods._editors_button.visible and viewport.gui_get_focus_owner() != mods._editors_button, "disabling Dev Tools moves focus out of hidden Editors")
	menu.queue_free()
	await frames()
	viewport.queue_free()
	await frames()
	print("SHARED MENU ADVERSE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL",failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
