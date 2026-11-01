extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const View = preload("res://mods/iconic_elements/scripts/collection_view.gd")
const JSONStore = preload("res://shared/util/profile_json.gd")
const Tracker = preload("res://mods/iconic_elements/scripts/score_tracker.gd")
var checks := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1; push_error(label)
func frames(n := 5) -> void:
	for i in n: await get_tree().process_frame
func settle(browser: CardBrowserController) -> void:
	var start := Time.get_ticks_msec()
	while browser._window_dirty and Time.get_ticks_msec() - start < 5000: await get_tree().process_frame
	await frames(3)
	print("BROWSER settled milliseconds: ", Time.get_ticks_msec() - start, "; pending: ", browser._window_dirty)
func shot(label: String) -> void:
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir() + "/" + label + ".png")
func _ready() -> void:
	if not Guard.require_isolated("Elements UI32"): AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("UI32 disposable", "res://icons_tcg/data/test/test_player_deck.tres")
	var profile := str(ProfileMgr.get_profile_id())
	var catalog := Catalog.new(); catalog.rebuild(CardDatabase.get_all_cards())
	var service := Collection.new(); service.configure(catalog)
	check(service.choose_starter(6) == OK, "starter")
	const ID := Collection.CURRENCY_ID
	check(CurrencyMgr.apply_currency_transaction(ID, "fixture", 5000, {}, profile) == OK, "legacy fixture funds")
	var legacy: Dictionary = CurrencyMgr.serialize()
	legacy.custom_currencies[ID].erase("history")
	check(JSONStore.commit(ProfileMgr.get_profile_dir(), {CurrencyMgr.CURRENCY_FILE: legacy}) == OK, "legacy ledger-free fixture")
	CurrencyMgr.reload_from_disk()
	check(CurrencyMgr.ensure_currency_history(ID) == OK, "opening migration")
	var rows: Array = CurrencyMgr.get_currency_history(ID)
	check(rows.size() == 1 and rows[0].opening and rows[0].score_after == 5000 and rows[0].settled_at > 0, "opening observes current balance with no fabricated past")
	check(CurrencyMgr.ensure_currency_history(ID) == OK and CurrencyMgr.get_currency_history(ID).size() == 1, "opening migration idempotent")
	check(service.purchase("etg_v_1603") == OK, "real purchase")
	rows = CurrencyMgr.get_currency_history(ID)
	check(rows.size() == 2 and rows.back().score_delta < 0 and rows.back().reason.begins_with("Purchase:"), "purchase ledger reason and debit")
	var count := rows.size()
	check(service.purchase("etg_v_1603", 9999) != OK and service.upgrade_card("etg_v_1600") != OK, "invalid purchase and locked upgrade fail")
	check(CurrencyMgr.get_currency_history(ID).size() == count, "failed operations create no entries")
	check(service.sell("etg_v_1603") == OK, "actual sale")
	check(CurrencyMgr.get_currency_history(ID).back().reason.begins_with("Sale:"), "sale credited")
	check(CurrencyMgr.apply_currency_transaction(ID, "iconic_elements:reward:test", 10, {}, profile) == OK, "reward")
	count = CurrencyMgr.get_currency_history(ID).size()
	check(CurrencyMgr.apply_currency_transaction(ID, "iconic_elements:reward:test", 10, {}, profile) == OK and CurrencyMgr.get_currency_history(ID).size() == count, "replayed reward has one ledger entry")
	check(CurrencyMgr.apply_currency_transaction(ID, "loss:zero", 0, {}, profile) == OK and CurrencyMgr.get_currency_history(ID).size() == count, "zero-change defeat creates no fake debit")
	var saved: Array = CurrencyMgr.get_currency_history(ID)
	CurrencyMgr.reload_from_disk()
	check(CurrencyMgr.get_currency_history(ID) == saved, "history persists roundtrip")
	var malformed: Dictionary = CurrencyMgr.serialize()
	malformed.custom_currencies[ID].history.back().score_after += 1
	check(not CurrencyMgr._valid_currency(malformed), "malformed ledger is rejected without overwriting data")
	CurrencyMgr.register_currency("other:coins", {"name": "Other coins"})
	check(CurrencyMgr.apply_currency_transaction("other:coins", "iconic_elements:reward:test", 7, {}, profile) == OK and CurrencyMgr.get_currency_history(ID) == saved, "same identity in another currency cannot contaminate Electrum")
	var blocker := ProfileMgr.get_profile_path("ui32-participant.json") + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject interrupted participant")
	var balance := CurrencyMgr.get_currency(ID)
	check(CurrencyMgr.apply_currency_transaction(ID, "ui32:interrupted", 3, {"ui32-participant.json": {"done": true}}, profile, false, "Recovered test reward") != OK, "interrupted commit reports failure")
	check(DirAccess.remove_absolute(blocker) == OK, "release interrupted participant")
	CurrencyMgr.reload_from_disk()
	check(CurrencyMgr.get_currency(ID) == balance + 3 and CurrencyMgr.get_currency_history(ID).size() == saved.size() + 1, "journal recovery publishes balance and ledger together")
	check(CurrencyMgr.apply_currency_transaction(ID, "ui32:interrupted", 3, {}, profile) == OK and CurrencyMgr.get_currency_history(ID).size() == saved.size() + 1, "recovered identity does not duplicate")
	var view := View.new(); view.configure(catalog, true); add_child(view); await frames(15)
	check(view._buy.get_parent() == view._upgrade.get_parent() and view._upgrade.get_meta("base_color") == Color("d87a21"), "Buy and orange Upgrade share matched action row")
	view._ownership_buttons.owned.pressed.emit(); await frames()
	check(not view.card_ids.is_empty() and view.card_ids.all(func(id: String) -> bool: return service.owned_count(id) > 0), "Owned filters shop")
	view._ownership_buttons.not_owned.pressed.emit(); await frames()
	check(not view.card_ids.is_empty() and view.card_ids.all(func(id: String) -> bool: return service.owned_count(id) == 0), "Not Owned filters shop")
	view._ownership_buttons.all.pressed.emit(); await frames()
	var slots := view._inventory_browser._slots.size()
	view._stacked_button.pressed.emit(); await settle(view._inventory_browser)
	check(view._inventory_browser._slots.size() == slots and view._inventory_browser._row_stride < view._inventory_browser._card_size.y, "stacked changes layout not counts")
	var keys: Array = view._inventory_browser._bound.keys(); keys.sort()
	var previous := -1
	for key: int in keys:
		var tile: Control = view._inventory_browser._bound[key]
		check(tile.get_index() > previous, "overlap tree/input order follows visual order")
		check(not tile._stack_title.text.is_empty() and tile._title_panel.size.y <= view._inventory_browser._row_stride, "stacked full name fits exposed strip")
		previous = tile.get_index()
	for slot in [0, view._inventory_browser._columns]:
		var tile: Control = view._inventory_browser._bound[slot]
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT; click.pressed = true
		click.position = tile.get_global_rect().position + Vector2(15, 15)
		click.global_position = click.position
		var motion := InputEventMouseMotion.new(); motion.position = click.position; motion.global_position = click.position
		get_viewport().push_input(motion, true)
		get_viewport().push_input(click, true)
		click.pressed = false; get_viewport().push_input(click, true)
		await frames()
		print("STACK HIT expected=", view._inventory_browser._slots[slot].id, " selected=", view.selected_id, " hovered=", get_viewport().gui_get_hovered_control())
		check(view.selected_id == str(view._inventory_browser._slots[slot].id), "stacked exposed row hit selects correct card")
	await shot("ui32-shop-stacked")
	var window_size := get_window().size
	var content_size := get_window().content_scale_size
	for extent in [Vector2i(960, 540), Vector2i(600, 900)]:
		get_window().size = extent; get_window().content_scale_size = extent
		await frames(20)
		check(Rect2(Vector2.ZERO, Vector2(extent)).encloses(view._upgrade.get_global_rect()), "Upgrade reachable at %s" % extent)
		await shot("ui32-shop-%dx%d" % [extent.x, extent.y])
	get_window().size = window_size; get_window().content_scale_size = content_size
	await frames(10)
	view._switch_mode(false); await frames(15)
	view._ownership_buttons.not_owned.pressed.emit(); await frames()
	check(not view.card_ids.is_empty() and view.card_ids.all(func(id: String) -> bool: return service.owned_count(id) == 0), "Not Owned applies to deck browser")
	var before: Array = view.working_deck.cards.duplicate()
	view._add_selected()
	check(view.working_deck.cards == before, "unowned browse cannot add a physical copy")
	view._ownership_buttons.owned.pressed.emit(); await frames()
	check(view._deck_browser._scroll_header.get_parent() == view._deck_browser._card_grid, "deck metadata is inside scroll surface")
	check(is_equal_approx(view._deck_browser._header_height, view._inventory_browser._card_size.y), "metadata height matches picker card")
	check(not view._identity.is_visible_in_tree() and view._header_picture.get_index() < view._header_name.get_index(), "picture left; mark removed from header")
	for amount in [29, 30, 60, 61]:
		view.working_deck.cards = []; view.working_deck.cards.resize(amount); view.working_deck.cards.fill("etg_v_1600")
		view._refresh_deck(); await frames()
		check(view._count.get_theme_color("font_color") == (Color("67d47a") if amount >= 30 and amount <= 60 else Color("e5484d")), "count boundary %d" % amount)
	await settle(view._deck_browser)
	await shot("ui32-deck")
	view._deck_browser._card_grid_scroll.scroll_vertical = int(view._deck_browser._header_height + 40)
	await frames(10)
	check(view._deck_browser._scroll_header.get_global_rect().end.y < view._deck_browser._card_grid_scroll.get_global_rect().position.y + 1, "metadata scrolls completely away")
	await shot("ui32-deck-scrolled")
	view.queue_free(); await frames()
	var tracker := Tracker.new(); tracker.configure([], 0, catalog); add_child(tracker); await frames()
	tracker._select_history(true); await frames()
	check(tracker.series.current_value == CurrencyMgr.get_currency(ID) and tracker._chart.axis_label == "TRANSACTION", "currency tab reuses chart with live balance")
	tracker._chart.select_point(0)
	check(tracker._result_heading.text == "OPENING BALANCE", "opening detail explicit")
	await shot("ui32-currency")
	tracker._select_history(false)
	check(tracker.series.samples.is_empty() and tracker._chart.axis_label == "MATCH", "score tab unchanged")
	tracker.queue_free(); await frames()
	var prompt := StyledPromptDialog.new(); prompt.setup("NEW DECK", "Name", "SAVE", "Deck name", "Test"); add_child(prompt); prompt.popup(); await frames()
	prompt._layout_keyboard(get_viewport().get_visible_rect().size.y * 0.5)
	await frames(1)
	check(prompt._line_edit.get_global_rect().end.y <= get_viewport().get_visible_rect().size.y * 0.5, "text entry above keyboard")
	await shot("ui32-name-prompt")
	prompt.queue_free(); await frames()
	var picker := SavedDeckPickerPopup.new(); add_child(picker); await frames()
	check(picker._grid.footer.get_index() < picker._grid._scroll.get_index(), "choose-deck search and Close above grid")
	await shot("ui32-deck-picker")
	picker.queue_free(); await frames()
	for extent in [Vector2i(960, 540), Vector2i(600, 900)]:
		get_window().size = extent; get_window().content_scale_size = extent
		await frames()
		for cycle in 2:
			var starter := ProfileCreatorOverlay.new(); add_child(starter); await frames(15)
			check(starter._name_edit.get_global_rect().end.y <= extent.y * 0.5, "starter entry in top half")
			check(starter._preview_panel.scale.x > 0 and starter._preview_panel.scale.x <= 1, "starter preview bounded")
			check(starter._picker_column.size.x >= 80, "starter choices not crushed by portrait columns")
			starter.queue_free(); await frames()
	get_window().size = window_size; get_window().content_scale_size = content_size
	await frames()
	ProfileMgr.create_profile("UI32 second", "res://icons_tcg/data/test/test_player_deck.tres")
	check(CurrencyMgr.get_currency_history(ID).is_empty(), "history isolated by profile")
	check(CurrencyMgr.apply_currency_transaction(ID, "stale", 10, {}, profile) == ERR_UNAUTHORIZED, "stale profile cannot mutate ledger")
	print("ELEMENTS UI32: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
