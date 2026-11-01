extends Node
var failures: int = 0
func check(label: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok: failures += 1
func _ready() -> void:
	await get_tree().process_frame
	var isolated_root: String = OS.get_environment("TCG_CONTRACT_USER_ROOT").trim_suffix("/")
	if isolated_root.is_empty() or not OS.get_user_data_dir().begins_with(isolated_root + "/"):
		push_error("Deck selection checks require the isolated contract runner")
		get_tree().quit(2)
		return
	ProfileMgr.create_profile("Deck Selection Probe",
		"res://shared/data/decks/s26_starter_decks/redfang_armada_starter.tres")
	DevTools.set_deck_editor_enabled(true)
	var builder: Control = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	add_child(builder)
	while not bool(builder.get_meta("menu_ready",true)):await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	builder._set_active_tab(builder.Tab.DECK_EDITOR)
	await get_tree().process_frame
	check("saved picker lives in deck header", builder._deck_section.is_ancestor_of(builder._saved_decks_dropdown))
	check("editor picker lives in deck header", builder._editor_section.is_ancestor_of(builder._deck_picker))
	check("inventory shows shared add/remove instruction", builder._inventory_hint_label.text == "(Double-click a card to Add/Remove)")
	var path := "res://shared/data/decks/s26/exotic/redfang_armada/blood_frenzy.tres"
	builder._set_active_tab(builder.Tab.DECK_EDITOR)
	for i: int in range(builder._editor_picker_entries.size()):
		if builder._editor_picker_entries[i].get("path", "") == path:
			builder._deck_picker.select(i)
			builder._on_editor_deck_chosen(i)
			break
	check("selecting shipped deck makes it active", DeckMgr.get_active_deck_name() == &"Blood Frenzy")
	check("active copy has the selected composition", DeckMgr.get_active_deck().card_ids == builder._editor_deck_card_ids)
	check("editor counts all four card classes", builder._editor_header.class_counts().Gear == 8 and builder._editor_header.class_counts().Specials == 7)
	await get_tree().process_frame
	await get_tree().process_frame
	if OS.get_cmdline_user_args().has("--capture"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/ra-deck-editor.png")
	var test_deck: DeckDefinition = load(path).duplicate()
	test_deck.deck_name = "Selection probe"
	DeckMgr.save_deck(test_deck)
	builder._set_active_tab(builder.Tab.DECK_BUILDER)
	builder._refresh_saved_decks_dropdown()
	for i: int in range(builder._saved_deck_names.size()):
		if builder._saved_deck_names[i] == &"Selection probe":
			builder._saved_decks_dropdown.select(i + 1)
			builder._on_saved_deck_chosen(i + 1)
			break
	check("selecting saved deck immediately makes it active", DeckMgr.get_active_deck_name() == &"Selection probe")
	check("selected saved deck and working cards match", builder._deck_card_ids == test_deck.card_ids)
	check("deck count is a compact button", builder._deck_header.count_button.text == "40/40")
	await get_tree().process_frame
	await get_tree().process_frame
	check("unified pinned bar remains usable", builder._deck_bar.size.x >= 100 and builder._deck_bar.size.y >= 104)
	check("header fits deck panel", builder._deck_bar.size.x <= builder._deck_section.size.x + 1)
	if OS.get_cmdline_user_args().has("--capture"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/ra-deck-menu.png")
	builder._set_active_tab(builder.Tab.DECK_EDITOR)
	check("returning to editor restores its selected active deck", DeckMgr.get_active_deck_name() == &"Blood Frenzy")
	builder._set_active_tab(builder.Tab.DECK_BUILDER)
	check("returning to Deck restores its selected active deck", DeckMgr.get_active_deck_name() == &"Selection probe")
	var xl: DeckDefinition = test_deck.duplicate(true)
	xl.card_ids.append_array(test_deck.card_ids)
	DeckMgr.save_xl_deck(xl)
	builder._set_xl_mode(true)
	builder._apply_loaded_deck(xl)
	check("XL selection activates the XL store", DeckMgr.get_active_xl_deck_name() == &"Selection probe" and DeckMgr.get_active_xl_deck().card_ids.size() == 80)
	check("XL selection preserves the separate Standard active", DeckMgr.get_active_deck().card_ids.size() == 40)
	DeckMgr.delete_xl_deck(&"Selection probe")
	DeckMgr.delete_deck(&"Selection probe")
	builder.queue_free()
	await get_tree().process_frame
	print("RESULT: %s" % ["PASS" if failures == 0 else "FAIL"])
	get_tree().quit(0 if failures == 0 else 1)
