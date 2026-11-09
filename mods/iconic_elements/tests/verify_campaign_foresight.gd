extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Store = preload("res://shared/util/profile_json.gd")
var failures := 0
var checks := 0
var captures := ""
func check(value: bool, description: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(description)
func frames(count := 3) -> void:
	for i in count: await get_tree().process_frame
func ready_menu(menu: Control) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while is_instance_valid(menu) and not menu.get_meta("menu_ready", false) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(is_instance_valid(menu) and menu.get_meta("menu_ready", false), "menu reaches readiness")
func _ready() -> void:
	if not Guard.require_isolated("Campaign foresight"):
		AudioMgr.request_quit(2); return
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="): captures = argument.trim_prefix("--capture-dir=")
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Foresight", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	var collection := Collection.new(); collection.configure(catalog)
	check(collection.choose_starter(6) == OK, "starter")
	var oracle := Oracle.new(); oracle.configure(catalog)
	check(oracle.vision_remaining() == 0, "legacy and new profiles have no retroactive vision")
	var today := Oracle.utc_day()
	check(oracle.claim(today, 27).get("fresh", false), "eligible spin succeeds")
	check(oracle.vision_remaining() == 7, "fresh spin grants seven")
	check(oracle.active_pet().battles == 3, "three-battle pet remains independent")
	check(oracle.consume_vision_match("match-a") == OK and oracle.vision_remaining() == 6, "first admission consumes once")
	var reloaded := Oracle.new(); reloaded.configure(catalog)
	check(reloaded.consume_vision_match("match-a") == OK and reloaded.vision_remaining() == 6, "receipt survives service reload")
	check(not reloaded.claim(today, 80).fresh and reloaded.vision_remaining() == 6, "replayed spin cannot refresh")
	for index in 6: check(reloaded.consume_vision_match("match-%d" % index) == OK, "remaining match admission")
	check(reloaded.vision_remaining() == 0, "seven matches exhaust vision")
	check(reloaded.consume_vision_match("unassisted") == OK and reloaded.vision_remaining() == 0, "empty balance cannot underflow")
	check(reloaded.claim(today + 1, 28).fresh and reloaded.vision_remaining() == 7, "next eligible spin refreshes to seven")
	check(reloaded.consume_vision_match("unassisted") == OK and reloaded.vision_remaining() == 7, "later spin cannot charge a resumed old match")
	var blocker := ProfileMgr.get_profile_path(Oracle.FILE_NAME) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject receipt write failure")
	check(reloaded.consume_vision_match("retry") != OK and reloaded.vision_remaining() == 7, "failed receipt leaves count unchanged")
	check(DirAccess.remove_absolute(blocker) == OK, "remove receipt blocker")
	check(reloaded.consume_vision_match("retry") == OK and reloaded.vision_remaining() == 6, "same identity retries once")
	check(reloaded.claim(today + 2, 30).fresh and reloaded.vision_remaining() == 7, "fresh spin refreshes a nonempty counter instead of stacking")
	var legacy: Dictionary = reloaded.current_fortune()
	legacy.erase("vision_matches"); legacy.erase("vision_receipts")
	check(Store.write(ProfileMgr.get_profile_path(Oracle.FILE_NAME), legacy) == OK, "write legacy Oracle record")
	check(reloaded.vision_remaining() == 0 and reloaded.active_pet().battles == 3, "legacy record preserves pet without inventing vision")
	var owner := Control.new(); add_child(owner)
	var gate: Control = preload("res://shared/ui/menu_readiness.gd").begin(owner)
	check(gate.mouse_filter == Control.MOUSE_FILTER_STOP and gate.get_child_count() == 1 and gate.get_child(0) is Button, "transparent readiness retains only cancel control and input barrier")
	gate._cancel(); await frames()
	check(not is_instance_valid(owner), "cancel still retires incomplete owner")
	var menu: Control = load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate()
	add_child(menu)
	var build_deadline := Time.get_ticks_msec() + 15000
	while menu._menu == null and Time.get_ticks_msec() < build_deadline: await get_tree().process_frame
	check(menu.level_buttons.size() == 6 and menu.menu_content_ready(), "initial construction mounts all six static buttons together")
	await ready_menu(menu)
	for button: Button in menu.level_buttons:
		var portrait := button.find_child("BountyPortrait", true, false)
		var art := button.find_child("CardArt", true, false)
		check(str(portrait.get_meta("card_id")).is_empty() and art.reference.is_empty() and art._token == 0, "unassisted poster does no hidden-art lookup/subscription")
		check(not art.visible and button.find_child("RedactedCaption", true, false).text == "?", "gray question placeholder remains")
		check((portrait.get_child(portrait.get_child_count()-1) as Label).text == "???", "unassisted deck name stays unknown")
	for size: Vector2i in [Vector2i(1920,1080), Vector2i(915,412), Vector2i(800,360)]:
		get_window().size = size
		await frames(10)
		for button: Button in menu.level_buttons:
			for label_name: String in ["LevelTitle", "RarityLabel"]:
				var label := button.find_child(label_name, true, false) as Label
				check(label.is_visible_in_tree() and label.size.y >= 28 and button.get_global_rect().grow(1).encloses(label.get_global_rect()), "static title/rarity has visible contained geometry at %s" % size)
		check(menu._oracle_button.get_theme_font_size("font_size") >= 24 and menu._score_button.get_theme_font_size("font_size") >= 24, "campaign action and score text use larger responsive size")
		if not captures.is_empty() and DisplayServer.get_name() != "headless":
			DirAccess.make_dir_recursive_absolute(captures)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(captures.path_join("campaign-hidden-%d.png" % size.x))
	get_window().size = Vector2i(1920,1080)
	for shop: bool in [false, true]:
		if shop: menu._profile_bar.activate_shop_button()
		else: menu._profile_bar.activate_deck_button()
		var deadline := Time.get_ticks_msec() + 20000
		while (menu._profile_bar._editor_overlay == null or not menu._profile_bar._editor_overlay.get_meta("menu_ready", false)) and Time.get_ticks_msec() < deadline: await get_tree().process_frame
		check(menu._profile_bar._editor_overlay != null and menu._profile_bar._editor_overlay.get_meta("menu_ready", false), "actual profile-bar editor reaches ready")
		menu._profile_bar._close_editor()
		await frames()
		check(menu.level_buttons.size() == 6 and menu.menu_content_ready(), "return from Deck/Shop restores all static posters together")
	check(reloaded.claim(today + 3, 29).fresh, "prepare revealed campaign")
	menu._refresh_menu()
	check(menu.level_buttons.size() == 6, "revealed campaign is synchronous too")
	var reveal_deadline := Time.get_ticks_msec() + 15000
	var first_art := menu.level_buttons[0].find_child("CardArt", true, false) as TextureRect
	while first_art.texture == null and Time.get_ticks_msec() < reveal_deadline: await get_tree().process_frame
	var first_portrait: Node = menu.level_buttons[0].find_child("BountyPortrait", true, false)
	check(first_art.texture != null and not menu.level_buttons[0].find_child("RedactedArt", true, false).visible, "vision reveals opponent artwork")
	check((first_portrait.get_child(first_portrait.get_child_count()-1) as Label).text != "???", "vision reveals deck identity after artwork resolves")
	check(menu._oracle_button.find_child("OracleEye",true,false).texture != null and menu._oracle_button.find_child("OracleVisions",true,false).text == "7", "eye and counter precede Oracle")
	for button: Button in menu.level_buttons:
		var revealed_art: TextureRect = button.find_child("CardArt", true, false)
		if revealed_art.reference.is_empty(): continue
		var deadline := Time.get_ticks_msec() + 15000
		while revealed_art.texture == null and Time.get_ticks_msec() < deadline: await get_tree().process_frame
		check(revealed_art.texture != null and not button.find_child("RedactedArt", true, false).visible, "every eligible poster eventually reveals")
	if not captures.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(captures.path_join("campaign-revealed.png"))
	menu._start_level(6)
	check(reloaded.vision_remaining() == 7 and menu._overlay == null, "locked setup consumes nothing")
	# Isolate the vision admission seam: pet admission now precedes mounting the board.
	var pet_id := str(reloaded.active_pet().get("id", ""))
	for _battle in 3:
		check(reloaded.consume_pet_battle(pet_id), "prepare vision-only failure without an active pet")
	check(reloaded.active_pet().is_empty() and reloaded.vision_remaining() == 7, "pet exhaustion does not spend foresight")
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "block gameplay admission receipt")
	menu._start_level(0)
	check(menu._overlay != null and reloaded.vision_remaining() == 7, "failed admission preserves charge")
	if menu._overlay == null:
		AudioMgr.request_quit(1)
		return
	var before_revision: int = menu.match_state.revision
	menu._on_action({"type": "end_turn"})
	check(menu.match_state.revision == before_revision, "failed receipt blocks player and AI gameplay")
	check(DirAccess.remove_absolute(blocker) == OK, "release gameplay receipt blocker")
	var retry: Button = menu._overlay.get_node_or_null("RetryForesightSave")
	check(retry != null, "failed admission provides explicit retry even on AI first turn")
	retry.pressed.emit()
	check(reloaded.vision_remaining() == 6 and menu._overlay.get_node_or_null("RetryForesightSave") == null, "explicit retry admits gameplay once and retires retry control")
	var identity: String = menu.match_state.match_id
	check(menu._admit_vision_match() and reloaded.consume_vision_match(identity) == OK and reloaded.vision_remaining() == 6, "repeated admission and reload cannot consume twice")
	menu.queue_free(); await frames(10)
	ProfileMgr.create_profile("Other Foresight", "res://icons_tcg/data/test/test_player_deck.tres")
	check(reloaded.consume_vision_match("stale") != OK, "stale Oracle cannot mutate another profile")
	print("CAMPAIGN FORESIGHT: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
