extends Control
## Mounted coverage for shared filter chrome and responsive TCG/TD catalogue consumers.

var failures := 0
var capture_dir := ""


func check(value: bool, message: String) -> void:
	print(("  ok   " if value else "  FAIL ") + message)
	if not value:
		failures += 1


func frames(count: int = 8) -> void:
	for _index: int in count:
		await get_tree().process_frame


func capture(label: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))


func _ready() -> void:
	var isolated_root := OS.get_environment("TCG_CONTRACT_USER_ROOT").trim_suffix("/")
	if isolated_root.is_empty() or not OS.get_user_data_dir().begins_with(isolated_root + "/"):
		push_error("UI consistency checks require the isolated contract runner")
		get_tree().quit(2)
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			capture_dir = arg.trim_prefix("--capture=")
	if not capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(capture_dir)
	ProfileMgr.create_profile("UI Consistency", "res://icons_tcg/data/test/test_player_deck.tres")
	await _check_filters()
	await _check_builder(false, Vector2i(1024, 600), "core-floor")
	await _check_builder(false, Vector2i(600, 900), "core-narrow")
	await _check_builder(true, Vector2i(1024, 600), "td-floor")
	await _check_builder(true, Vector2i(600, 900), "td-narrow")
	print("UI CONSISTENCY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _check_filters() -> void:
	var panel := ProfileAchievementsPanel.new()
	add_child(panel)
	await frames()
	check(panel._tab_buttons.has(ProfileAchievementsPanel.FILTER_ALL),
		"achievement filter keeps its stable All identity")
	if panel._tab_buttons.size() > 1:
		var game_id: StringName = panel._tab_buttons.keys()[1]
		var button: Button = panel._tab_buttons[game_id]
		button.pressed.emit()
		await frames(2)
		check(panel._filter == game_id and (button.get_theme_stylebox("normal") as StyleBoxFlat).border_width_left == 2,
			"achievement chip selection retains consumer-owned ID and shared active chrome")
	panel.queue_free()
	await frames(2)

	var log := CombatLogController.new()
	log.game_context = DevCheats.Game.ICONS_TD
	log.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	log.size = Vector2(600, CombatLogController.bar_height())
	add_child(log)
	await frames()
	log.attach_overlay(self, CombatLogController.bar_height())
	await frames(2)
	check(log._filter_btn.theme_context == &"td_play",
		"combat-log selector uses the TD host theme context")
	log.toggle_expanded()
	await frames(2)
	log._filter_btn._show_custom_popup()
	await frames(2)
	check(log._filter_btn._custom_popup_open and log._filter_btn._custom_layer != null,
		"combat-log selector opens its themed popup")
	var popup_ref: WeakRef = weakref(log._filter_btn._custom_layer)
	log.free()
	await frames(2)
	check(popup_ref.get_ref() == null, "combat-log popup retires with its owner")


func _check_builder(td_mode: bool, logical_size: Vector2i, capture_name: String) -> void:
	get_window().size = logical_size
	get_window().content_scale_size = logical_size
	var builder: DeckBuilderController = preload("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	if td_mode:
		builder.roster_mode = true
		builder.roster_get = func() -> Array[StringName]: return [] as Array[StringName]
		builder.roster_set = func(_ids: Array[StringName]) -> void: pass
		builder.roster_title = "TOWER ROSTER"
		builder.roster_limit = 4
		builder.roster_class_limits = {Constants.CardClass.ICON: 4}
		builder.roster_eligibility = func(card: CardDefinition) -> bool:
			return card.card_class == Constants.CardClass.ICON
		builder.game_context = DevCheats.Game.ICONS_TD
	builder.start_tab = DeckBuilderController.Tab.SHOP
	add_child(builder)
	await frames(14)
	var viewport := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	check(viewport.size == Vector2(logical_size), "%s logical viewport applied" % capture_name)
	check(builder._shell._responsive_catalogue_enabled,
		"%s opts the actual deck/shop consumer into responsive catalogue allocation" % capture_name)
	check(builder._inventory_browser._columns >= 1 and builder._inventory_browser._columns <= 4,
		"%s inventory resolves a bounded responsive column count" % capture_name)
	check(is_equal_approx(builder._inventory_browser._card_size.y / builder._inventory_browser._card_size.x, 340.0 / 240.0),
		"%s inventory cards preserve authored aspect" % capture_name)
	check(viewport.encloses(builder._shop_section.get_global_rect())
		and viewport.encloses(builder._buy_button.get_global_rect())
		and viewport.encloses(builder._sell_button.get_global_rect()),
		"%s shop details and actions stay reachable" % capture_name)
	await capture(capture_name)
	builder._set_active_tab(DeckBuilderController.Tab.DECK_BUILDER)
	await frames(4)
	check(builder._deck_grid_browser._columns == 4,
		"%s deck pane retains exact four-column mode" % capture_name)
	if builder._shell._narrow_catalogue_layout:
		builder._shell._compact_page = 2
		builder._shell._show_compact_page()
		await frames(4)
	builder._shell.detail_wrap.set_expanded(true)
	await frames(4)
	check(builder._deck_grid_browser._columns == 8,
		"%s expanded deck pane retains exact eight-column mode (%d resolved)" % [capture_name, builder._deck_grid_browser._columns])
	builder.queue_free()
	await frames(4)
