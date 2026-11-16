extends Node
var failures := 0
var checks := 0
func check(label: String, value: bool) -> void:
	checks += 1
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func frames(count := 8) -> void:
	for index in count: await get_tree().process_frame
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Disposable profile required")
		get_tree().quit(2)
		return
	run.call_deferred()
func run() -> void:
	var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	battle.opening_presentation_overrides = {"spin_duration": 0.0, "result_duration": 0.0}
	add_child(battle)
	var ram: DeckDefinition = load("res://shared/data/decks/exotic/named_ram.tres")
	var rio: DeckDefinition = load("res://shared/data/decks/exotic/named_rio.tres")
	battle.setup_match(ram, rio, AIPersonality.new(), [], Constants.GuildFaction.MAGES_GUILD, Constants.GuildFaction.IMPERIAL_LEGION, "cyber", &"il_blademaster_rio", true, 77, false)
	await frames(16)
	battle._close_pause_overlay()
	battle._refresh_hand()
	await frames(4)
	check("production hand contains the seven dealt cards", battle.match_manager.board_state.get_hand(true).size() == 7 and battle._hand_area._hand_cards.size() == 7)
	var board: TCGBoardState = battle.match_manager.board_state
	for side: bool in [true, false]:
		var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"mg_ice_mage_ram" if side else &"il_royal_guard"), side)
		board.place_creature(card, Constants.BoardRow.BACK if side else Constants.BoardRow.FRONT, 2, side)
	SpecialResolver.resolve_special(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"mg_special_firestorm"), true), null, board, true)
	SpecialResolver.resolve_special(TCGCardInstance.create_from_definition(CardDatabase.get_card(&"mg_special_arcane_barrier"), true), null, board, true)
	battle._refresh_all()
	var game_board: GameBoardController = battle._game_board
	var overlay: Node = game_board._environment_overlay
	var arc_source: TCGCardInstance = board.get_front_row(false)[2]
	var arc_target := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_royal_guard"), false)
	board.place_creature(arc_target, Constants.BoardRow.FRONT, 3, false)
	game_board.refresh_full_board()
	arc_source.apply_element_stack(Constants.ElementType.STORM, 1)
	battle.match_manager._resolve_storm_arc(arc_source)
	await frames(2)
	check("Storm arc presentation reaches a real adjacent cell", game_board.get_card_global_center(arc_source) != Vector2.ZERO and game_board.get_card_global_center(arc_target) != Vector2.ZERO)
	var gameplay_rng: int = board.match_rng.state
	check("non-Control environment overlay cannot consume GUI input or container space", overlay is Node2D and not overlay is Control)
	check("environment helper includes all thirteen creature cells plus player", game_board.environment_cells(true).size() == 14 and game_board.environment_cells(false).size() == 14)
	for extent: Vector2i in [Vector2i(1440,900), Vector2i(1024,600), Vector2i(600,900)]:
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		get_window().content_scale_size = Vector2i(roundi(float(extent.x) / extent.y * 1080),1080)
		get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
		get_window().size = extent
		await frames(12)
		battle._close_pause_overlay()
		await frames(2)
		game_board.refresh_full_board()
		check("all Barrier border rectangles exist at %s" % extent, (overlay.call("cell_rectangles", true) as Array).size() == 14)
		check("weather rectangles include empty cells at %s" % extent, (overlay.call("cell_rectangles", false) as Array).size() == 14)
		check("overlay preserves whole board dimensions at %s" % extent, game_board.size.x > 0.0 and game_board.size.y > 0.0 and game_board.get_global_rect().end.x <= battle.get_global_rect().end.x + 2.0)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR").path_join("environments-%dx%d.png" % [extent.x,extent.y]))
	MiniGameSettings.set_video(&"tcg", &"particle_quality", 0)
	await frames()
	check("Effects Off stops particle animation while static protection remains", not overlay.is_processing() and (overlay.call("cell_rectangles", true) as Array).size() == 14)
	MiniGameSettings.set_video(&"tcg", &"particle_quality", 3)
	await frames()
	check("Effects High resumes bounded environment particles", overlay.is_processing())
	check("particle animation and layout never advance gameplay RNG", board.match_rng.state == gameplay_rng)
	var late := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"mg_novice_frost_mage"), true)
	board.place_creature(late, Constants.BoardRow.FRONT, 4, true)
	game_board.refresh_full_board()
	await frames()
	check("rendered late spawn stays protected", late.environment_protected and not late.can_attack())
	battle.queue_free()
	await frames()
	print("TCG ENVIRONMENTS RENDERED: %d checks; %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
