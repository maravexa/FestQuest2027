extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Menu = preload("res://mods/iconic_elements/scripts/menu.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Bridge = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const CollectionView = preload("res://mods/iconic_elements/scripts/collection_view.gd")
var failures := 0
var checks := 0
var capture_dir := ""

func _ready() -> void:
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Elements editing: " + message)

func repeated(id: String) -> Array:
	var result: Array = []
	result.resize(30)
	result.fill(id)
	return result

func frames() -> void:
	for index in 4:
		await get_tree().process_frame

func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await frames()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(name + ".png"))

func no_native_windows(node: Node) -> bool:
	for child: Node in node.get_children():
		if child is Window and child.visible:
			return false
		if not no_native_windows(child):
			return false
	return true

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	ProfileMgr.create_profile("Mod Card Editor", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	check(catalog.load_customizations(), "new profile starts without customizations")
	catalog.rebuild(CardDatabase.get_all_cards())
	var original: Dictionary = catalog.original_definitions().etg_v_1603.duplicate(true)
	var changes := {"attack": 9, "hp": 14, "cost": 0, "cast_cost": 0, "art_source_id": "mg_fire_mage_mik"}
	check(catalog.save_card("etg_v_1603", changes) == OK, "save mod stats and chosen artwork")
	check(catalog.cards.etg_v_1603.attack == 9 and catalog.cards.etg_v_1603.hp == 14 and catalog.cards.etg_v_1603.art_source_id == "mg_fire_mage_mik", "library sees edited values")
	check(catalog.original_definitions().etg_v_1603 == original, "import is immutable")
	var restored := Catalog.new()
	check(restored.load_customizations(), "reload saved profile edits")
	restored.rebuild(CardDatabase.get_all_cards())
	check(restored.cards.etg_v_1603 == catalog.cards.etg_v_1603, "reload preserves values, art and native text")
	var collection := Collection.new()
	collection.configure(restored)
	check(collection.choose_starter(6) == OK, "editing fixture confirms one Original starter")
	await verify_readable_previews(restored)
	var engine := Match.new()
	check(engine.start(restored.cards, [repeated("etg_v_1603"), repeated("etg_v_1700")], [6, 7], 9, 0), "edited deck starts in native engine")
	check(engine.hand_card(0, 0).attack == 9 and engine.hand_card(0, 0).hp == 14 and engine.hand_card(0, 0).can_play, "native opening uses saved stats and zero cost")
	check(engine.play(0, 0), "edited creature plays")
	check(engine.players[0].creatures[0].attack == 9 and engine.players[0].creatures[0].hp == 14, "field uses actual edited gameplay values")
	engine.end_turn(0)
	engine.end_turn(1, 0)
	var battle := Battle.new()
	battle.configure(restored, engine, 0)
	add_child(battle)
	await frames()
	var uid: int = engine.players[0].creatures[0].uid
	check(battle._unit_controls[uid].ability_ready and battle._unit_controls[uid].get_theme_stylebox("normal").border_color == Adapter.PLAYABLE_GOLD, "unused available creature activation has gold border")
	check(engine.activate(0, uid), "native activation consumes available ability")
	battle.refresh()
	check(not battle._unit_controls[uid].ability_ready and battle._unit_controls[uid].get_theme_stylebox("normal").border_color != Adapter.PLAYABLE_GOLD, "used activation loses gold border")
	battle.queue_free()
	await frames()
	var bridge := Bridge.new()
	bridge._build_allowed_ids()
	check(bridge.valid_definitions(restored.cards), "LAN accepts explicit validated host overrides")
	var forged: Dictionary = restored.cards.duplicate(true)
	forged.etg_v_1603.attack = 98
	check(not bridge.valid_definitions(forged), "undeclared altered stat is rejected")
	forged = restored.cards.duplicate(true)
	forged.etg_v_1603.mod_override.hp = 500
	check(not bridge.valid_definitions(forged), "out-of-range host stat is rejected")
	forged = restored.cards.duplicate(true)
	forged.etg_v_1603.skills = []
	check(not bridge.valid_definitions(forged), "fixed native skills cannot be altered")
	bridge.free()
	var before := FileAccess.get_file_as_string(catalog.customization_path())
	check(catalog.save_card("etg_v_1603", {"cost": 0.5}) != OK and catalog.save_card("etg_v_1603", {"art_source_id": "missing"}) != OK, "invalid edits rejected")
	check(FileAccess.get_file_as_string(catalog.customization_path()) == before, "invalid edits preserve saved file")
	var menu := Menu.new()
	add_child(menu)
	await frames()
	await capture("menu")
	menu._choose_deck()
	await frames()
	var picker: SavedDeckPickerPopup
	for child: Node in menu.get_children():
		if child is SavedDeckPickerPopup:
			picker = child
	check(picker != null and picker._grid._entries.size() == 1, "unified deck picker lists only the profile's earned Elements deck")
	await capture("deck-picker")
	check(no_native_windows(menu), "deck grid uses no native window")
	picker.entry_picked.emit(picker._grid._entries[0])
	await frames()
	check(menu.selected_deck_id == "ie_player_starter_6", "shared grid keeps the chosen profile loadout")
	menu._show_help()
	await frames()
	await capture("help")
	check(no_native_windows(menu), "help uses unified in-game popup")
	for child: Node in menu.get_children():
		if child is StyledConfirmDialog:
			child._on_confirm()
	await frames()
	menu._open_editor()
	var library: Control = menu._overlay
	library._select_card("etg_v_1603")
	await capture("library")
	library._edit_button.pressed.emit()
	await frames()
	var editor: Control = library._mod_editor
	check(editor is EditorShell and editor._fields.has("attack"), "library gear opens shared editor shell for selected mod card")
	editor._fields.attack.value = 11
	await capture("card-editor")
	editor._choose_art()
	var first_art_grid: AssetPickerGrid = editor._art_picker._content_host.get_child(0)
	check(first_art_grid._loader.pending() > 0, "art thumbnails use the shared bounded scheduler")
	var stale_thumbnail_apply: Callable = first_art_grid._loader._queue[0].apply
	var first_grid_ref: WeakRef = weakref(first_art_grid)
	await frames()
	check(no_native_windows(menu), "art picker uses in-game popup")
	var art_grid: AssetPickerGrid = editor._art_picker._content_host.get_child(0)
	check(art_grid._grid_scroll != null and art_grid._grid.get_parent() == art_grid._grid_scroll, "card-art filters stay fixed while the thumbnail grid scrolls")
	var upload_button := art_grid.get("_upload_button") as Button
	check(not art_grid._show_upload and upload_button != null and upload_button.get_index() == upload_button.get_parent().get_child_count() - 1, "art filter row ends with the mod-scoped Upload action")
	art_grid._on_upload_pressed()
	check(art_grid._file_dialog != null and not art_grid._file_dialog.use_native_dialog, "Upload uses the engine-themed filesystem browser instead of native OS presentation")
	art_grid._file_dialog.hide()
	check(art_grid._row_entries().filter(func(entry: AssetEntry) -> bool: return entry.asset_type == AssetCatalog.AssetType.CARD).all(func(entry: AssetEntry) -> bool: return CardDatabase.get_card(entry.card_id).season in [Constants.Season.S25, Constants.Season.S26]), "shared donor grid excludes S27")
	var upload_source := ProfileMgr.get_profile_path("upload-source.png")
	var upload_image := Image.create(640, 360, false, Image.FORMAT_RGBA8)
	upload_image.fill(Color("315a91"))
	check(upload_image.save_png(upload_source) == OK, "upload fixture writes a local source image")
	var imported: String = art_grid._import_image(upload_source, "etg_v_1603")
	var imported_image := Image.new()
	check(imported.begins_with(ProfileMgr.get_profile_path("mods/iconic_elements/art/")) and imported_image.load(imported) == OK and imported_image.get_size() == Vector2i(640, 360), "upload preserves full art ratio inside the profile's Iconic Elements mod folder")
	check(art_grid._row_entries().any(func(entry: AssetEntry) -> bool: return entry.path == imported and entry.source == AssetCatalog.Source.MOD), "uploaded art appears in the same picker without entering the core catalogue")
	art_grid._on_upload_chosen(upload_source)
	await frames()
	check(editor.draft.art_file == imported.get_file() and not is_instance_valid(editor._art_picker), "Upload applies the imported image and returns to the card editor")
	check(first_grid_ref.get_ref() == null, "closing art picker frees thumbnail owner")
	stale_thumbnail_apply.call(&"mg_fire_mage_mik")
	editor._choose_art()
	await frames()
	art_grid = editor._art_picker._content_host.get_child(0)
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and not art_grid._cells.slice(0, 24).all(func(cell: Dictionary) -> bool: return cell.button.icon != null):
		await get_tree().process_frame
	check(art_grid._cells.slice(0, 24).all(func(cell: Dictionary) -> bool: return cell.button.icon != null), "uncached eligible art thumbnails finish loading")
	if not capture_dir.is_empty():
		await get_tree().create_timer(2.0).timeout
	await capture("art-picker")
	var entry: AssetEntry = art_grid._row_entries().filter(func(item: AssetEntry) -> bool: return item.card_id == &"mg_special_firestorm")[0]
	# Selection comes from a loaded thumbnail in the real grid. Await the same
	# async path before programmatic selection rather than racing its loader.
	var art_ready := {"loaded": false}
	CardDatabase.get_active_card_texture_async(entry.card_id, func(texture: Texture2D) -> void: art_ready.loaded = texture != null)
	deadline = Time.get_ticks_msec() + 8000
	while not art_ready.loaded and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(art_ready.loaded, "selected art is loaded before applying the picker choice")
	art_grid.entry_selected.emit(entry)
	editor._save()
	check(menu.catalog.cards.etg_v_1603.attack == 11 and menu.catalog.cards.etg_v_1603.art_source_id == "mg_special_firestorm", "editor saves stats and selected art together")
	editor.draft.art_file = imported.get_file()
	editor.draft.art_path = imported
	editor._save()
	check(menu.catalog.customizations.etg_v_1603.art_file == imported.get_file() and Adapter.detail_art(menu.catalog.cards.etg_v_1603).get_size() == Vector2(640, 360), "editor persists and renders profile-local uploaded art")
	editor._reset()
	check(menu.catalog.cards.etg_v_1603.attack == original.attack and not menu.catalog.customizations.has("etg_v_1603"), "reset restores source stats and automatic art")
	editor.closed.emit()
	menu.queue_free()
	await frames()
	var path := catalog.customization_path()
	ProfileMgr.create_profile("Other Elementalist", "res://icons_tcg/data/test/test_player_deck.tres")
	check(catalog.save_card("etg_v_1603", changes) == ERR_UNAUTHORIZED, "stale editor cannot write across profile switches")
	var other := Catalog.new()
	check(other.load_customizations() and other.customizations.is_empty() and other.customization_path() != path, "profiles keep separate mod edits")
	var concurrent := Catalog.new()
	check(concurrent.load_customizations(), "second editor opens same profile before any save")
	check(other.save_card("etg_v_1603", {"attack": 8}) == OK, "first editor saves its card")
	check(concurrent.save_card("etg_v_1115", {"attack": 3}) == OK, "stale second editor saves a different card")
	var merged := Catalog.new()
	check(merged.load_customizations() and merged.customizations.etg_v_1603.attack == 8 and merged.customizations.etg_v_1115.attack == 3, "independent card edits survive interleaved editor saves")
	check(other.save_card("etg_v_1603", {}) == OK and other.customizations.has("etg_v_1115"), "reset one card preserves a newer edit to another card")
	var malformed := FileAccess.open(other.customization_path(), FileAccess.WRITE)
	malformed.store_string("malformed fixture")
	malformed.close()
	check(concurrent.save_card("etg_v_1115", {"attack": 4}) == ERR_FILE_CORRUPT, "editor rejects a file corrupted after it opened")
	check(FileAccess.get_file_as_string(other.customization_path()) == "malformed fixture", "late malformed file is preserved byte for byte")
	print("ICONIC ELEMENTS EDITING: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func verify_readable_previews(catalog) -> void:
	var shop := CollectionView.new()
	shop.configure(catalog, true)
	add_child(shop)
	shop._select_card("etg_v_1603")
	await frames()
	var panel = shop._detail
	var card: Dictionary = catalog.cards.etg_v_1603
	var donor := CardDatabase.get_active_card_texture(&"mg_fire_mage_mik")
	check(Adapter.card_art(card) is AtlasTexture, "board retains donor focal crop")
	check(Adapter.detail_art(card) == donor and panel._art_rect.texture == donor, "Shop detail shows whole source illustration")
	check(panel._art_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "detail preserves full illustration aspect without covering crop")
	panel.scale_to_height(420)
	check(panel._atk_ability_text.get_theme_font_size("normal_font_size") == 28 and panel._card_name_label.get_theme_font_size("font_size") == 32, "rules sit one step below the card-name baseline")
	check(panel._atk_ability_text.scroll_active and panel._atk_ability_text.mouse_filter == Control.MOUSE_FILTER_STOP, "rules accept in-panel scrolling")
	panel.scale_to_height(panel.size.y)
	await frames()
	check(absf(panel._shd_stat.get_global_rect().get_center().x - panel._shd_sub.get_global_rect().get_center().x) < 1 and absf(panel._spd_stat.get_global_rect().get_center().x - panel._spd_sub.get_global_rect().get_center().x) < 1, "four-stat card captions align under their numeric cells")
	check(panel._spd_sub.text == "ACT" and panel._spd_sub.get_theme_font("font").get_string_size(panel._spd_sub.text, HORIZONTAL_ALIGNMENT_LEFT, -1, panel._spd_sub.get_theme_font_size("font_size")).x <= panel._spd_sub.size.x, "activation caption fits narrow preview cell without shrinking")
	var value: RichTextLabel = panel._shd_stat.get_node("QuantaValue")
	check(value.get_theme_font_size("normal_font_size") == panel._shd_stat.get_theme_font_size("font_size"), "cost text follows responsive stat scale")
	await capture("shop-detail")
	# Exercise genuine overflow and a native quanta token without changing saved rules.
	var long_card := card.duplicate(true)
	long_card.description = "Pay 2:6 to use this ability.\n".repeat(30)
	panel.update_card(Adapter.make_instance(long_card))
	await frames()
	var font_before: int = panel._atk_ability_text.get_theme_font_size("normal_font_size")
	check(panel._atk_ability_text.get_content_height() > panel._atk_ability_text.size.y and font_before >= 24, "long rules overflow at readable size instead of shrinking")
	panel.scroll_rules(1)
	check(panel._atk_ability_text.get_v_scroll_bar().value > 0, "scroll exposes overflowing rules")
	check("[img=%dx%d]" % [font_before - 2, font_before - 2] in panel._atk_ability_text.text, "rules pips scale with doubled text")
	shop._preview.show_card_floating(Adapter.make_instance(long_card), Vector2(200, 200))
	await frames()
	var floating = shop._preview._creature_panel
	check(floating._art_rect.texture == donor and floating._atk_ability_text.get_theme_font_size("normal_font_size") >= 24, "floating preview uses full art and readable rules")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = shop._preview.get_preview_rect().get_center()
	shop._preview._input(wheel)
	check(floating._atk_ability_text.get_v_scroll_bar().value > 0, "click-open preview wheel scrolls its rules")
	var scrolled: float = floating._atk_ability_text.get_v_scroll_bar().value
	wheel.position = Vector2(-10, -10)
	shop._preview._input(wheel)
	check(floating._atk_ability_text.get_v_scroll_bar().value == scrolled, "click-open preview leaves browser scrolling outside its bounds")
	shop._preview.queue_preview(Adapter.make_instance(long_card), Vector2(200, 200), true, null, true, true)
	await frames()
	check(floating._atk_ability_text.mouse_filter == Control.MOUSE_FILTER_IGNORE, "automatic preview preserves source hover even when clamped under cursor")
	shop._preview._input(wheel)
	check(floating._atk_ability_text.get_v_scroll_bar().value > 0, "hover preview can scroll while the pointer stays over its source card")
	shop._preview.show_card_floating(Adapter.make_instance(card), Vector2(200, 200))
	await frames()
	check(floating._atk_ability_text.get_v_scroll_bar().value == 0, "changing card resets scroll for its new rules")
	panel.update_card(Adapter.make_instance(card))
	await capture("shop-floating-preview")
	var tooltip := Adapter.card_tooltip(card)
	var tooltip_label := tooltip.get_child(0) as RichTextLabel
	check(tooltip_label.get_theme_font_size("normal_font_size") == 32 and "28x28" in tooltip_label.text, "field tooltips double text and cost pip sizes together")
	tooltip.free()
	shop.queue_free()
	await frames()
