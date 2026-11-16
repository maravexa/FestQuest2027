extends Node
var failures := 0
var output := "/tmp/ib-verification/rendered"
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
func settle() -> void:
	for i: int in 8: await get_tree().process_frame
func capture(label: String) -> void:
	await settle()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output.path_join(label + ".png"))
func _ready() -> void:
	if not OS.get_environment("XDG_DATA_HOME").begins_with("/tmp/"):
		push_error("Disposable profile required"); get_tree().quit(2); return
	DirAccess.make_dir_recursive_absolute(output)
	await get_tree().process_frame
	ProfileMgr.create_profile("Brawl rendered fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var cards: Array[CardDefinition] = []
	for c: CardDefinition in CardDatabase.get_all_cards():
		if c.card_class == Constants.CardClass.ICON and c.season == Constants.Season.S25:
			CardCollectionMgr.add_card(c.id, "verification")
			cards.append(c)
			if cards.size() == 8: break
	check(cards.size() == 8, "Eight fixture Icons available")
	IconBrawlSaveManager.set_deck(cards.map(func(c: CardDefinition) -> StringName: return c.id))
	var main: IBMainController = load("res://icon_brawl/scenes/ib_main.tscn").instantiate()
	add_child(main)
	main._show_setup()
	for extent: Vector2i in [Vector2i(960,540), Vector2i(1280,720), Vector2i(1024,768)]:
		get_window().size = extent
		await settle()
		check(main.size.y >= 1080, "Production viewport fills screen")
		check(main._fight_button.get_global_rect().end.y <= main.size.y, "Fight button contained " + str(extent))
		check(main._fighter_picker.get_global_rect().end.x <= main.size.x, "Fighter picker contained")
		var tiles: Array[Button] = main._fighter_picker.get_visible_entry_buttons()
		check(tiles.size() == cards.size(), "Card-art tiles visible")
		check(tiles[0].get_child(0).texture != null, "Shared picker loads card artwork")
		check(main._fighter_picker._surface.size.y <= main._fighter_picker._scroll.size.y, "Full roster visible without scrolling")
		for tile: Button in tiles:
			if str(tile.get_meta("entry").key) == str(main._fighter_id):
				check((tile.get_theme_stylebox("normal") as StyleBoxFlat).border_color == main.PLAYER_COLOR, "Player selection blue")
		var opponents: Array[Button] = main._opponent_picker.get_visible_entry_buttons()
		for tile: Button in opponents:
			if str(tile.get_meta("entry").key) == str(main._opponent_id):
				check((tile.get_theme_stylebox("normal") as StyleBoxFlat).border_color == main.OPPONENT_COLOR, "Opponent selection orange")
		await capture("setup-%dx%d" % [extent.x,extent.y])
	var player_tiles: Array[Button] = main._fighter_picker.get_visible_entry_buttons()
	for tile: Button in player_tiles:
		if str(tile.get_meta("entry").key) == str(main._opponent_id): tile.pressed.emit()
	check(main._fighter_id == cards[1].id and main._opponent_id == cards[1].id, "Independent seats permit mirror match")
	main._rules_opt.selected = 2
	main._on_fight_pressed()
	await settle()
	var match_view: IBMatchController = main._match_instance
	check(match_view.size.x > 900 and match_view._vp.size.x > 900, "Live viewport has production size")
	check(match_view._fighters.size() == 2, "Setup launches actual fighters")
	match_view._touch.visible = true
	await capture("training-touch")
	match_view._show_pause_menu()
	await capture("training-pause")
	match_view._reset_training()
	match_view._resume_from_pause()
	match_view._result_reason = "Verification"
	match_view._on_match_over(true)
	await capture("results")
	check(match_view._settlement.saved and not match_view._settlement.qualified, "Training saves practice result")
	var previous_run := str(match_view._run.run_id)
	main._rematch(match_view.config)
	await settle()
	check(main._match_instance != null and str(main._match_instance._run.run_id) != previous_run, "Rematch creates a fresh run")
	main._match_instance._on_pad_connection(0, false)
	check(main._match_instance._pause_overlay != null, "Controller disconnect pauses match")
	main.queue_free()
	await get_tree().create_timer(0.6).timeout
	for template: Node in UnitModelFactory._cache.values(): template.free()
	UnitModelFactory._cache.clear()
	print("BRAWL RENDERED: %d failures" % failures)
	AudioMgr.request_quit(1 if failures else 0)
