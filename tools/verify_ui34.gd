extends "res://tools/verify_ui33.gd"
func run() -> void:
	ProfileMgr.create_profile("UI34 disposable", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new(); catalog.rebuild(CardDatabase.get_all_cards())
	var service := Service.new(); service.configure(catalog); service.choose_starter(6)
	var original_id := str(service.active_deck().id)
	var second := service.active_deck().duplicate(true); second.id = "ui34_second"; second.name = "Second Test Deck"
	check(service.save_deck(second) == OK, "second isolated saved deck")
	service.set_active_deck(original_id)
	var view := View.new(); view.configure(catalog, false); add_child(view); await frames(30)
	for extent in [Vector2i(360,800), Vector2i(600,900), Vector2i(1024,600), Vector2i(1440,900)]:
		get_window().size = extent; get_window().content_scale_size = extent; await frames(15)
		view._open_deck_config(); await frames(15)
		var popup = view._config_popup
		check(absf(popup.panel.size.x - extent.x + 24) < 2, "full width safe margins")
		check(popup.columns.vertical == (extent.x - 24 < 900), "responsive columns")
		check(Rect2(Vector2.ZERO, Vector2(extent)).encloses(popup.panel.get_global_rect()), "panel contained")
		check(popup.controls.get_global_rect().end.x <= popup.panel.get_global_rect().end.x, "controls contained")
		for button in buttons(view._controls): check(button.size.y >= 48, "control touch height")
		await shot("ui34-config-%dx%d" % [extent.x,extent.y])
		view._open_saved_config(); await frames(15)
		check(popup.picker != null and popup.picker.get_script() == preload("res://icons_tcg/ui/deck_picker_grid.gd"), "same shared picker component")
		check(not view._deck_picker.is_picker_open(), "no external picker layer")
		var grid = popup.picker
		check(grid.get_visible_entry_buttons().size() == 2, "both saved deck art tiles present")
		grid._search.text = "NO SUCH DECK 993"; grid._search.text_changed.emit(grid._search.text); await frames()
		check(grid.get_visible_entry_buttons().is_empty(), "nested search filters")
		grid._search.text = ""; grid._search.text_changed.emit(""); await frames()
		check(not grid.get_visible_entry_buttons().is_empty(), "search restores entries")
		await shot("ui34-picker-%dx%d" % [extent.x,extent.y])
		popup.set_process(false); popup._height = extent.y * 0.4; popup._layout(); await frames()
		check(popup.panel.get_global_rect().end.y <= extent.y * 0.6, "keyboard reserved below panel")
		check(grid._search.get_global_rect().end.y < extent.y * 0.6, "search above keyboard")
		popup.back(); await frames(); check(popup.picker == null and popup.scroll.visible, "nested back returns config")
		popup._height = 0; popup._layout(); popup.set_process(true)
		view._close_deck_config(); await frames()
	for cycle in 5:
		view._open_saved_config(); await frames()
		view._config_popup.back(); view._close_deck_config(); await frames()
		check(not is_instance_valid(view._config_popup), "repeated close releases nested picker")
	view._dirty = true; var original := view.working_deck.duplicate(true)
	view._open_saved_config(); await frames()
	view._config_popup.picker.entry_picked.emit(view._deck_picker._catalog_entries()[0]); await frames()
	var prompt: StyledConfirmDialog
	for child in view.get_children():
		if child is StyledConfirmDialog: prompt = child
	check(prompt != null, "dirty selection asks before discard")
	if prompt != null: prompt.canceled.emit(); await frames()
	check(view._dirty and view.working_deck == original, "keep editing preserves draft")
	view._dirty = false; view._open_saved_config(); await frames()
	var chosen: Dictionary = view._deck_picker._catalog_entries()[1]
	view._config_popup.picker.entry_picked.emit(chosen); await frames()
	check(not is_instance_valid(view._config_popup) and not view._dirty, "selection returns to deck without orphan popup")
	check(str(view.working_deck.id) == "ui34_second", "selection switches actual active deck")
	view.queue_free(); await frames()
	print("UI34: %d checks; %d failures" % [checks,failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
