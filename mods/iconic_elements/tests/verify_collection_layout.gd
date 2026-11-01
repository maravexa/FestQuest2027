extends Node
## Focused mounted geometry contract for the responsive Elements catalogue.

const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const CollectionView = preload("res://mods/iconic_elements/scripts/collection_view.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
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
	await frames()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))


func _ready() -> void:
	if not ProfileGuard.require_isolated("Elements collection layout"):
		get_tree().quit(2)
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	if not capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(capture_dir)
	ProfileMgr.create_profile("Elements layout", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	var service := Collection.new()
	service.configure(catalog)
	if service.needs_starter():
		service.choose_starter(6)
	var view := CollectionView.new()
	view.configure(catalog, true)
	add_child(view)
	while not bool(view.get_meta("menu_ready",true)):await get_tree().process_frame
	await frames()

	var old_size := get_window().size
	var old_scale := get_window().content_scale_size
	await verify_size(view, Vector2i(1024, 600), false, "landscape-floor")
	await verify_size(view, Vector2i(600, 900), true, "narrow")
	var exact_browser: CardBrowserController = preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
	exact_browser.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	exact_browser.set_card_source([])
	exact_browser.set_target_columns(8, 2.0)
	exact_browser.custom_minimum_size = Vector2(800, 300)
	exact_browser.size = Vector2(800, 300)
	add_child(exact_browser)
	await frames()
	check(exact_browser._columns == 8,
		"exact target-column mode preserves the expanded deck pane's eight-column contract")
	exact_browser.queue_free()
	await get_tree().process_frame
	var equal_size_browser: CardBrowserController = preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
	equal_size_browser.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	equal_size_browser.set_card_source([])
	equal_size_browser.set_filter_bar_visible(false)
	equal_size_browser.set_count_label_visible(false)
	equal_size_browser.set_responsive_target_columns(4, 168.0)
	equal_size_browser.size = Vector2(184, 300)
	add_child(equal_size_browser)
	await frames()
	var one_column_width := equal_size_browser._card_size.x
	check(equal_size_browser._columns == 1 and one_column_width == 168.0,
		"responsive fixture reaches the one-column equal-width edge (%d cols, %.0f card, %.0f scroll)" % [equal_size_browser._columns, one_column_width, equal_size_browser._card_grid_scroll.size.x])
	equal_size_browser.size = Vector2(360, 300)
	await frames()
	check(equal_size_browser._columns == 2 and equal_size_browser._card_size.x == one_column_width,
		"equal card width still relayouts slots when responsive columns change (%d cols, %.0f card, %.0f scroll)" % [equal_size_browser._columns, equal_size_browser._card_size.x, equal_size_browser._card_grid_scroll.size.x])
	equal_size_browser.queue_free()
	await get_tree().process_frame
	get_window().size = old_size
	get_window().content_scale_size = old_scale
	await frames()
	print("ELEMENTS COLLECTION LAYOUT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func verify_size(view: Control, logical_size: Vector2i, narrow: bool, capture_name: String) -> void:
	get_window().size = logical_size
	get_window().content_scale_size = logical_size
	await frames(12)
	var viewport_rect := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	check(viewport_rect.size == Vector2(logical_size), "%s logical viewport applied" % capture_name)
	var browser: CardBrowserController = view._inventory_browser
	check(browser._card_size.x >= 168.0 and is_equal_approx(
		browser._card_size.y / browser._card_size.x, 340.0 / 240.0),
		"%s cards preserve readable width and 240:340 aspect" % capture_name)
	check(browser._columns <= 4 and browser._columns >= 1,
		"%s catalogue resolves a bounded responsive column count" % capture_name)
	var filter_rect: Rect2 = view._shell.filter_wrap.get_global_rect()
	var inventory_rect: Rect2 = view._shell.inventory_column.get_global_rect()
	var detail_rect: Rect2 = view._shell.detail_wrap.get_global_rect()
	if narrow:
		check(view._shell._narrow_catalogue_layout and view._shell._compact_nav.visible
			and view._shell.inventory_column.visible and not view._shell.detail_wrap.visible,
			"narrow catalogue opens readable Cards pane with navigation")
		view._shell._compact_nav.get_child(2).pressed.emit()
		await frames()
		detail_rect = view._shell.detail_wrap.get_global_rect()
		check(view._shell.detail_wrap.visible and not view._shell.inventory_column.visible,
			"Details navigation exposes shop without overlapping card pane")
	else:
		check(not view._shell._narrow_catalogue_layout and filter_rect.end.x <= inventory_rect.position.x
			and inventory_rect.end.x <= detail_rect.position.x,
			"landscape regions remain separate horizontal siblings")
	check(viewport_rect.encloses(view._buy_tab.get_global_rect())
		and viewport_rect.encloses(view._sell_tab.get_global_rect())
		and viewport_rect.encloses(view._buy.get_global_rect())
		and viewport_rect.encloses(view._upgrade.get_global_rect()),
		"%s keeps Buy/Sell tabs and the active Buy/Upgrade actions reachable" % capture_name)
	var tab_strip: Rect2 = view._buy_tab.get_parent().get_global_rect()
	check(is_equal_approx(view._buy_tab.get_global_rect().position.x, tab_strip.position.x)
		and is_equal_approx(view._sell_tab.get_global_rect().end.x, tab_strip.end.x)
		and is_equal_approx(view._buy_tab.size.x, view._sell_tab.size.x),
		"%s Buy and Sell tabs divide the full shop-panel width" % capture_name)
	check(view._detail._atk_ability_text.scroll_active
		and detail_rect.encloses(view._detail._atk_ability_text.get_global_rect()),
		"%s keeps complete rules in the detail scroller" % capture_name)
	if narrow:
		view._shell._compact_nav.get_child(0).pressed.emit()
		await frames()
		check(view._shell.filter_wrap.visible and view._shell.filter_scroll.is_visible_in_tree(),
			"Filters navigation exposes scroll-owned controls")
		view._shell._compact_nav.get_child(1).pressed.emit()
		await frames()
		check(view._shell.inventory_column.visible and not view._shell.filter_wrap.visible,
			"Cards navigation restores catalogue without rebuilding selection")
	await capture(capture_name)
