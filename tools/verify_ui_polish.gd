## Isolated integration checks for shared deck picking and profile polish.
## Run via tools/run_ui_contract_checks.py --checks ui_polish for disposable profiles.
extends Node
var failures: int = 0

func check(condition: bool, message: String) -> void:
	print(("PASS " if condition else "FAIL ") + message)
	if not condition:
		failures += 1

func frames(count: int = 3) -> void:
	for i: int in count:
		await get_tree().process_frame

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI polish"):
		AudioMgr.request_quit(2)
		return
	ProfileMgr.create_profile("UI polish probe", "res://shared/data/decks/s26_starter_decks/redfang_armada_starter.tres")
	DevTools.set_button_visible(true)
	DevTools.set_deck_editor_enabled(true)
	DevTools.set_card_editor_enabled(true)
	var added: Array[DeckDefinition] = DeckMgr._append_missing_resource_decks("res://shared/data/decks/", DeckMgr._decks, true)
	check(added.size() > 30, "DEV catalogue includes all core rarity tiers, not just Exotic decks")
	check(added.all(func(deck: DeckDefinition) -> bool: return deck.has_meta("dev_source") and deck.card_ids.size() <= 40), "DEV provenance and Standard/XL separation")
	check(DeckMgr._append_missing_resource_decks("res://shared/data/decks/", DeckMgr._decks, true).is_empty(), "DEV seeding is idempotent")
	DeckMgr._save_to_disk()
	DeckMgr.reload_for_profile()
	check(DeckMgr.get_deck(StringName(added[0].deck_name)).has_meta("dev_source"), "DEV provenance survives reload")
	var picker := SavedDeckPickerPopup.new()
	add_child(picker)
	await frames(8)
	check(picker._grid._entries.size() == DeckMgr.get_all_decks().size(), "DEV picker reveals core decks without unlock command")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_user_data_dir().path_join("fq-polish-picker.png"))
	var gallery := ConceptArtGallery.new()
	gallery._entries = [{"path": "res://locked-probe.png"}]
	check(gallery._is_unlocked(0), "DEV can view locked concept art")
	DevTools.set_button_visible(false)
	await frames(6)
	check(picker._grid._entries.all(func(entry: Dictionary) -> bool: return not entry["deck"].has_meta("dev_source")), "disabling DEV hides DEV decks in an already-open picker")
	check(not gallery._is_unlocked(0), "disabling DEV restores concept-art locks without unlocking rewards")
	gallery.free()
	picker.queue_free()
	await frames()
	var builder: DeckBuilderController = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	builder.start_tab = DeckBuilderController.Tab.SHOP
	builder.start_card_editor = true
	add_child(builder)
	await frames(60)
	check(builder._shop_editor_mode and builder._shop_editor.panel_only, "Card Editor shortcut uses the Shop embedded layout")
	check(builder._saved_decks_dropdown is DeckPickerButton and builder._deck_picker is DeckPickerButton, "Deck menu and Deck Editor use shared picker buttons")
	builder._saved_decks_dropdown.pressed.emit()
	await frames()
	check(builder._saved_decks_dropdown._layer.get_child(0) is SavedDeckPickerPopup, "deck selector opens the shared grid")
	await frames(60)
	builder.queue_free()
	await frames()
	var bar := ProfileBar.new()
	check(bar._editor_scene_path(EditorNavBar.View.CARD_EDITOR) == bar._editor_scene_path(EditorNavBar.View.SHOP), "external Card Editor and Shop use the same host scene")
	bar.free()
	var achievements := ProfileAchievementsPanel.new()
	achievements.size = Vector2(1600, 800)
	add_child(achievements)
	var mgr: Node = get_node("/root/AchievementMgr")
	var roster: Array = mgr.get_roster()
	mgr._unlocked.clear()
	mgr._unlocked[roster.back()["id"]] = true
	achievements._rebuild_list()
	await frames()
	var first: Button = achievements._list_column.get_child(0)
	check(first.get_theme_stylebox("normal").border_color.is_equal_approx(AchievementButton.HIGHLIGHT_GOLD), "last-authored unlocked achievement sorts before locked rows")
	achievements.queue_free()
	await frames()
	var history: Node = get_node("/root/MatchHistoryMgr")
	history._entries.clear()
	var deck: DeckDefinition = added[0]
	var portrait: StringName = &""
	for candidate: DeckDefinition in added:
		var resolved := DeckMgr.resolve_profile_card_id(candidate, false)
		if resolved != &"" and CardDatabase.get_card_texture(resolved) != null:
			deck = candidate
			portrait = resolved
			break
	check(portrait != &"", "history fixture has an available authored portrait")
	for i: int in 8:
		history._entries.append({"id": str(i), "player_name": "Player", "opponent_name": "Opponent",
			"player_deck": deck.deck_name, "opponent_deck": deck.deck_name,
			"player_deck_pic": str(portrait),
			"opponent_deck_pic": str(portrait),
			"result": "victory" if i % 2 == 0 else "defeat", "mode": "campaign",
			"campaign_tier": Constants.Rarity.EXOTIC})
	var panel := MatchHistoryPanel.new()
	panel.position = Vector2(40, 40)
	panel.size = Vector2(1600, 900)
	add_child(panel)
	await frames()
	check(panel._list.get_child_count() == 5 and history._entries.size() == 8, "history shows only latest five without deleting older matches")
	for i: int in 5:
		var row: PanelContainer = panel._list.get_child(i).get_child(0)
		var lines := row.find_children("*", "BoxContainer", false, false)
		check(lines.size() == 1, "history has one adaptive identity row")
		if lines.is_empty(): continue
		var line: BoxContainer = lines[0]
		var expected := Color("#4CAF50") if i % 2 == 0 else Color("#E24B4B")
		check(row.get_theme_stylebox("panel").border_color == expected, "match %d border follows win/loss" % i)
		check(line.get_child(1).get_child(0).text == "vs" and line.get_child(1).get_child(0).get_theme_color("font_color") == Color.WHITE, "white vs sits between player and opponent")
		check(line.get_child(1).get_child(2).get_theme_color("font_color") == Constants.RARITY_COLORS[Constants.Rarity.EXOTIC], "history rarity uses rarity color")
		check(line.get_child(0).get_child(0).get_child(0).texture != null, "history renders player deck portrait")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_user_data_dir().path_join("fq-polish-history.png"))
	panel._toggle_expanded("0")
	check(panel._list.get_child(0).get_child_count() == 2, "match details remain expandable")
	panel.queue_free()
	await frames()
	print("UI polish verification: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
