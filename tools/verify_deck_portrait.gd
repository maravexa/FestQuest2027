## Run with isolated persistence: XDG_DATA_HOME=/tmp/fq-portrait-tests FQ_TEST_DATA=1
## godot --headless tools/verify_deck_portrait.tscn -- --no-mods
extends Node
var failures: int = 0

func check(ok: bool, message: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", message])
	if not ok:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if OS.get_environment("FQ_TEST_DATA") != "1" or not OS.get_environment("XDG_DATA_HOME").begins_with("/tmp/"):
		push_error("Use an isolated /tmp XDG_DATA_HOME and FQ_TEST_DATA=1 for this persistence probe.")
		get_tree().quit(1)
		return
	ProfileMgr.create_profile("Portrait Probe", "res://shared/data/decks/s26_starter_decks/redfang_armada_starter.tres")
	var deck: DeckDefinition = load("res://shared/data/decks/s26/exotic/redfang_armada/blood_frenzy.tres").duplicate(true)
	deck.deck_name = "Portrait Test"
	DeckMgr.save_deck(deck)
	DeckMgr.set_active_deck(&"Portrait Test")
	var header := DeckHeader.new()
	add_child(header)
	header.refresh(deck.card_ids, 40, deck)
	var choices: Array[StringName] = header.icon_choices()
	check(choices.size() == 5, "portrait grid contains unique Icons from selected deck")
	check(header.count_button.text == "40/40", "standard header displays X/40")
	check(header.portrait_button.custom_minimum_size == Vector2.ONE * ProfileBar.PORTRAIT_SIZE, "deck portrait matches player-bar portrait size")
	var counts: Dictionary = header.class_counts()
	check(counts.Icons == 5 and counts.Minions == 20 and counts.Gear == 8 and counts.Specials == 7, "count tray reports all four classes")
	var chosen: StringName = choices.back()
	check(DeckMgr.set_deck_profile_card(&"Portrait Test", chosen) == OK, "portrait auto-saves successfully")
	check(deck.get_profile_card_id(CardDatabase) == chosen, "deck profile resolver honors chosen Icon")
	var disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ProfileMgr.get_profile_path(DeckMgr.DECKS_FILE)))
	var found: bool = false
	for record: Dictionary in disk.player_decks:
		if record.deck_name == "Portrait Test":
			found = record.profile_card_id == str(chosen)
	check(found, "portrait is on disk immediately without pressing Save")
	check(DeckMgr.set_deck_profile_card(&"Portrait Test", &"s26_ra_veinseeker") == ERR_INVALID_PARAMETER, "non-Icon portrait is rejected")
	check(DeckMgr.set_deck_profile_card(&"Portrait Test", &"mg_luna_starpaw") == ERR_INVALID_PARAMETER, "Icon outside deck is rejected")
	var xl: DeckDefinition = deck.duplicate(true)
	xl.card_ids.append_array(deck.card_ids)
	DeckMgr.save_xl_deck(xl)
	DeckMgr._has_saved_xl_deck = false
	check(DeckMgr.set_deck_profile_card(&"Portrait Test", choices[0], true) == OK, "XL portrait can be saved independently")
	check(not DeckMgr.has_saved_xl_deck(), "cosmetic XL change does not award deck-save progression")
	DeckMgr.reload_for_profile()
	check(DeckMgr.get_deck(&"Portrait Test").profile_card_id == chosen and DeckMgr.get_xl_deck(&"Portrait Test").profile_card_id == choices[0], "Standard and XL portraits survive disk reload independently")
	var copy: DeckDefinition = DeckMgr.get_deck(&"Portrait Test").duplicate(true)
	copy.card_ids.erase(chosen)
	check(copy.get_profile_card_id(CardDatabase) != chosen, "removing chosen Icon falls back to an available portrait")
	header.refresh(xl.card_ids, 80, xl)
	check(header.count_button.text == "80/80" and header.icon_choices().size() == 5, "XL header and duplicate-Icon picker are correct")
	header.queue_free()
	DevTools.set_deck_editor_enabled(true)
	var builder = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	add_child(builder)
	builder._set_active_tab(builder.Tab.DECK_BUILDER)
	builder._apply_loaded_deck(DeckMgr.get_deck(&"Portrait Test"))
	builder._refresh_deck_grid()
	for i: int in range(8):
		await get_tree().process_frame
	builder._deck_header.portrait_button.pressed.emit()
	await get_tree().process_frame
	check(builder._deck_header.is_tray_open(), "portrait button opens picker tray")
	builder._deck_header._grid.get_child(1).pressed.emit()
	await get_tree().process_frame
	check(DeckMgr.get_deck(&"Portrait Test").profile_card_id == choices[1], "clicking an art tile saves its Icon")
	check(not builder._deck_header.is_tray_open(), "selection closes picker")
	check(builder._deck_card_ids == deck.card_ids, "portrait update preserves working card composition")
	builder._set_active_tab(builder.Tab.DECK_EDITOR)
	builder._load_editor_deck_from_path("res://shared/data/decks/s26/exotic/redfang_armada/blood_frenzy.tres")
	builder._on_deck_portrait_selected(chosen, true)
	builder._load_editor_deck_from_path("res://shared/data/decks/s26/exotic/redfang_armada/blood_frenzy.tres")
	check(builder._portrait_source(true).profile_card_id == chosen, "editor portrait survives reactivating shipped resource")
	for i: int in range(8):
		await get_tree().process_frame
	check(builder._deck_picker.size.x >= 100, "dropdown remains usable beside full-sized portrait")
	var count_height: float = builder._editor_header.count_button.size.y
	check(is_equal_approx(count_height, ProfileBar.PORTRAIT_SIZE)
		and builder._editor_header.count_button.get_theme_font_size("font_size") >= 60,
		"count text uses the full portrait-height header")
	var selector = load("res://icons_tcg/scenes/guild_select.tscn").instantiate()
	add_child(selector)
	selector.hide()
	var shipped: DeckDefinition = load("res://shared/data/decks/s26/exotic/redfang_armada/blood_frenzy.tres")
	check(selector._deck_face_card_id(shipped, Constants.GuildFaction.REDFANG_ARMADA) == chosen,
		"Quickplay applies saved portrait to the shipped deck")
	builder._on_deck_portrait_selected(choices[1], true)
	var matching_tiles: int = 0
	for entry: Dictionary in selector._deck_portraits:
		if entry.deck.deck_name == shipped.deck_name:
			matching_tiles += 1
			check(entry.picture.texture == CardDatabase.get_card_texture(choices[1]),
				"open Quickplay tile refreshes when portrait changes")
	check(matching_tiles == 2, "both Quickplay seats refresh")
	selector.queue_free()
	var incoming: StringName = &"s26_ra_blacksmith_rio"
	builder._editor_deck_card_ids.erase(choices[0])
	builder._editor_deck_card_ids.append(incoming)
	builder._refresh_editor_deck_grid()
	check(incoming in builder._editor_header.icon_choices() and choices[0] not in builder._editor_header.icon_choices(),
		"portrait choices track live Icon replacements without switching decks")
	builder._on_deck_portrait_selected(incoming, true)
	check(builder._editor_header._deck.get_profile_card_id(CardDatabase) == incoming,
		"a newly added working Icon can be selected immediately")
	check(incoming not in builder._portrait_source(true).card_ids,
		"saving a working portrait does not commit unrelated composition edits")
	builder._load_editor_deck_from_path("res://shared/data/decks/s26/exotic/redfang_armada/blood_frenzy.tres")
	for i: int in range(8):
		await get_tree().process_frame
	var card_size: Vector2 = builder._editor_grid_browser._card_size
	var inventory_rect: Rect2 = builder._left_col.get_global_rect()
	var docked_width: float = builder._right_wrap.size.x
	builder._right_wrap.set_expanded(true)
	for i: int in range(8):
		await get_tree().process_frame
	check(is_equal_approx(builder._right_col.size.x, docked_width * 2), "expanded deck panel doubles its width")
	check(builder._editor_grid_browser._columns == 8, "expanded deck grid has eight columns")
	check(builder._editor_grid_browser._card_size.is_equal_approx(card_size), "expansion preserves card size")
	check(builder._left_col.get_global_rect() == inventory_rect, "expanded panel overlays inventory without resizing it")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/fq-expanded-deck.png")
	builder._right_wrap.set_expanded(false)
	for i: int in range(8):
		await get_tree().process_frame
	check(builder._editor_grid_browser._columns == 4 and builder._editor_grid_browser._card_size.is_equal_approx(card_size),
		"restoring the panel returns the four-column grid unchanged")
	builder._editor_header.count_button.pressed.emit()
	await get_tree().process_frame
	check(builder._editor_header._content.get_child(1).text == "Icons: 5", "count button opens readable detailed tray")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/fq-deck-count-tray.png")
	builder._editor_header.close_tray()
	builder._editor_header.portrait_button.pressed.emit()
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/fq-deck-portrait-picker.png")
	var cancel := InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	get_viewport().push_input(cancel)
	await get_tree().process_frame
	check(not builder._editor_header.is_tray_open(), "Escape closes the portrait tray")
	builder.queue_free()
	check(ConceptArtLibrary.title_for("res://assets/concept_art/s26/retired_cards/ra_silver_breaker.png") == "Redfang Armada — Silver Breaker", "Redfang art caption uses full guild name")
	check(not FileAccess.file_exists("res://assets/concept_art/s26/retired_cards/ra_deck_burner.png"), "Deck Burner art is no longer retired")
	var veinseeker: Texture2D = CardDatabase.get_card_texture(&"s26_ra_veinseeker")
	check(veinseeker != null and veinseeker.get_size() == Vector2(768, 512), "Veinseeker resolves restored original art")
	var silver: Texture2D = load("res://assets/concept_art/s26/retired_cards/ra_silver_breaker.png")
	check(silver.get_size() == Vector2(768, 512), "retired Silver Breaker is art-only")
	await get_tree().process_frame
	print("Deck portrait verification: %d failures" % failures)
	AudioMgr.request_quit(1 if failures else 0)
