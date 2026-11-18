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
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Disposable profile required"); get_tree().quit(2); return
	var requested_output := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	if not requested_output.is_empty(): output = requested_output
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
	# Production editor path, using the same library and launch configuration as players.
	main._on_match_finished(&"ib_skybridge",false)
	main._open_fighter_editor()
	await settle()
	var editor: Control=main._editor_instance
	var catalog=load("res://icon_brawl/data/ib_fighter_catalog.gd")
	var library=load("res://icon_brawl/data/ib_fighter_library.gd")
	editor.draft=catalog.create(str(cards[0].id),"zoner")
	editor.draft.id="rendered_custom";editor.draft.name="Rendered Zoner"
	editor.draft.moves["1:2:0"].hit_particle="common_dust_impact"
	editor.draft.moves["1:2:0"].hit_sound="attack_fire"
	editor.dirty=true
	for extent: Vector2i in [Vector2i(960,540),Vector2i(1280,720),Vector2i(1024,768)]:
		get_window().size=extent
		for page: int in 4:
			editor._page=page;editor._render()
			await capture("fighter-editor-%d-%dx%d" % [page,extent.x,extent.y])
			check(editor._body.get_global_rect().end.y<editor.size.y,"Editor body fits production viewport")
	editor._commit_save()
	check(not library.get_definition("rendered_custom").is_empty(),"Editor saves custom fighter")
	editor._test();await settle()
	check(editor._match._fighters[0].fighter_definition.id=="rendered_custom","Editor tests exact custom definition")
	await capture("fighter-editor-training")
	editor._match._present_particle(Vector3(0,1,0),5,"common_dust_impact")
	await capture("fighter-editor-authored-particle")
	editor._end_test();editor.dirty=false
	editor.request_close();await settle()
	main._show_setup();await settle()
	for tile: Button in main._fighter_picker.get_visible_entry_buttons():
		if str(tile.get_meta("entry").key)==str(cards[0].id):tile.pressed.emit()
	await settle()
	check(main._player_build.item_count==2,"Saved fighter selectable beside source Icon")
	main._player_build.selected=1;main._on_fight_pressed();await settle()
	check(main._match_instance._fighters[0].fighter_definition.id=="rendered_custom" and main._match_instance._run.practice,"Saved custom selection starts practice gameplay")
	main._on_match_finished(&"ib_skybridge",false)
	for i: int in 7:
		var extra: Dictionary=library.get_definition("rendered_custom");extra.id="rendered_extra_"+str(i);extra.name="Extra "+str(i)
		check(library.save(extra),"Save paged variant")
	main._show_setup();await settle()
	check(main._player_build.item_count<=9,"Variant selector page bounded")
	main._player_build.selected=main._player_build.item_count-1
	main._player_build.item_selected.emit(main._player_build.selected)
	check(main._build_pages[0]==1 and main._player_build.item_count<=9,"More variants reachable without scroll")
	await verify_recovery_stages(main)
	await verify_lan_lobby(main, cards.size())
	await verify_campaign(main)
	await verify_four_seat_hud(main, cards)
	await verify_combat_motion(main)
	await verify_named_casts(main)
	main.queue_free()
	await get_tree().create_timer(0.6).timeout
	for template: Node in UnitModelFactory._cache.values(): template.free()
	UnitModelFactory._cache.clear()
	print("BRAWL RENDERED: %d failures" % failures)
	AudioMgr.request_quit(1 if failures else 0)

## Whole production match contexts for the new geometry, normal/enlarged text, and touch HUD.
func verify_recovery_stages(main: IBMainController) -> void:
	for stage_id: StringName in [&"ib_flatform", &"ib_crucible", &"ib_skybridge"]:
		main._show_setup()
		for i: int in main._stage_opt.item_count:
			if main._stage_opt.get_item_metadata(i) == stage_id: main._stage_opt.select(i)
		main._rules_opt.select(2)
		main._player_build.select(0)
		main._foe_build.select(0)
		main._on_fight_pressed()
		await settle()
		var match_view: IBMatchController = main._match_instance
		check(match_view.stage_def.id == stage_id, "Production selector launches " + str(stage_id))
		check(match_view._run.practice, "New maps retain practice settlement")
		match_view._fighters[0].global_position = Vector3(-8, 1, 0)
		match_view._fighters[1].global_position = Vector3(8, 1, 0)
		for i: int in 40: await get_tree().physics_frame
		match_view._touch.visible = true
		for extent: Vector2i in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,600), Vector2i(1024,768)]:
			get_window().size = extent
			await settle()
			check(not match_view._status_label.get_global_rect().intersects(match_view._clock_label.get_global_rect()), "Recovery hint and clock do not overlap")
			for region: Dictionary in match_view._touch._regions:
				var pixels: Vector2 = region.rect.size * Vector2(extent)
				check(pixels.x >= 48 and pixels.y >= 48, "Touch target physical dimensions " + str(extent))
			await capture("movement-%s-%dx%d" % [stage_id,extent.x,extent.y])
			print("BRAWL MOVEMENT RENDER: %s window=%s canvas=%s viewport=%s" % [stage_id,get_window().size,match_view.size,match_view._vp.size])
			if stage_id == &"ib_crucible":
				match_view._show_pause_menu()
				var previous_floor := UITextStandard._min_physical_px_cache
				UITextStandard._min_physical_px_cache = 20.0 # Simulated enlarged/handheld text, not device acceptance.
				match_view._pause_overlay._on_help()
				var help: Control = match_view._pause_overlay._help_menu
				await settle()
				check(preload("res://shared/ui/overlay_host.gd").is_active(help) and not preload("res://shared/ui/overlay_host.gd").is_active(match_view._pause_overlay), "Help owns the top modal above Pause")
				var bodies := help.find_children("*", "RichTextLabel", true, false)
				var buttons := help.find_children("*", "Button", true, false)
				check(bodies.size() == 1 and buttons.size() == 1, "Recovery Help contains body and Back")
				if not bodies.is_empty() and not buttons.is_empty():
					var body := bodies[0] as RichTextLabel
					var back := buttons[0] as Button
					check(body.size.x > 400 and body.size.y > 200 and body.get_global_rect().end.y < back.get_global_rect().position.y, "Help body fits above Back")
					body.grab_focus()
					check(body.has_focus(), "Help prose receives controller/keyboard scroll focus")
					await capture("movement-help-enlarged-%dx%d" % [extent.x,extent.y])
					help._unhandled_input(InputEventAction.new()) # Unrelated input must leave Help open.
					var cancel := InputEventAction.new()
					cancel.action = &"ui_cancel"; cancel.pressed = true
					help._unhandled_input(cancel)
					check(help.is_queued_for_deletion(), "Help cancel remains available")
				else: help.queue_free()
				UITextStandard._min_physical_px_cache = previous_floor
				match_view._resume_from_pause()
				match_view._touch.visible = true
		main._on_match_finished(stage_id,false)
		await settle()


func verify_lan_lobby(main: IBMainController, roster_count: int) -> void:
	main._main_buttons[2].grab_focus()
	main._main_buttons[2].pressed.emit()
	var lobby := main._lan_lobby
	for extent: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1024, 600), Vector2i(1024, 768)]:
		get_window().size = extent
		var previous_floor := UITextStandard._min_physical_px_cache
		if extent.x == 1024: UITextStandard._min_physical_px_cache = 20.0
		await settle()
		check(lobby is MultiplayerBrowserController and lobby._discovery.discovery_port == 27138, "Brawl mounts the shared LAN browser and scanner")
		for control: Control in [lobby._host_btn, lobby._join_btn, lobby._local, lobby._address, lobby._fighter]:
			check(lobby.get_global_rect().encloses(control.get_global_rect()), "Browser control stays contained " + str(extent))
		check(not lobby._actions.get_global_rect().intersects(lobby._server_list.get_global_rect()), "Shared rail and server list stay separate")
		await capture("lan-lobby-%dx%d" % [extent.x, extent.y])
		UITextStandard._min_physical_px_cache = previous_floor
	lobby._fighter.pressed.emit()
	await settle()
	check(is_instance_valid(lobby._deck_popup) and lobby._deck_popup._grid.filtered_entries().size() == roster_count, "Shared loadout picker receives the full roster")
	await capture("lan-fighter-picker")
	check(main.handle_back(), "Back closes the shared fighter picker first")
	await settle()
	check(main._lan_lobby == lobby and lobby._fighter.has_focus(), "Picker Back keeps the browser open and restores Fighter focus. Owner: " + str(get_viewport().gui_get_focus_owner()))
	lobby._address.text = "invalid"
	lobby._address.text_changed.emit(lobby._address.text)
	lobby._join_btn.pressed.emit()
	check("IP address" in lobby._status.text and main._lan._transport == null, "Manual address rejects invalid input before opening a socket")
	check(main.handle_back(), "LAN screen handles Back")
	await settle()
	check(main._lan_lobby == null and main._main_buttons[2].has_focus(), "LAN Back restores Multiplayer focus. Owner: " + str(get_viewport().gui_get_focus_owner()))
	main._main_buttons[2].pressed.emit()
	main._lan_lobby._local.pressed.emit()
	await settle()
	check(main._setup.visible and main._local_versus and main._rules_opt.is_item_disabled(2), "Local Versus reuses the actual two-seat picker and disables Training")
	check(main._fight_button.disabled == Input.get_connected_joypads().is_empty(), "Local Versus launch reflects controller assignment")
	await capture("local-versus-setup")
	main.handle_back()
	main._main_buttons[1].pressed.emit()
	await settle()
	check(not main._local_versus and not main._rules_opt.is_item_disabled(2), "Quickplay restores the ordinary solo rules")
	check(main.handle_back(), "Quickplay returns to the main menu before entering Campaign")
	await settle()


func verify_campaign(main: IBMainController) -> void:
	main._main_buttons[0].pressed.emit()
	await settle()
	var campaign := main._campaign
	check(not main._menu.visible and not main._setup.visible, "Campaign is the only active main-menu screen")
	check(campaign != null and campaign._board.items.get_child_count() == 4, "Campaign opens the real shared rarity board")
	var id := &"il_royal_general_daniel"
	campaign._pool.assign([CardDatabase.get_card(id)])
	campaign._fill()
	for i: int in 4:
		var poster := campaign._board.items.get_child(i) as Button
		check(poster.get_meta("opponent") == id and poster.get_meta("difficulty") == i + 1, "The same fighter can occupy every rarity without changing the AI mapping")
	for extent: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1024, 600), Vector2i(1024, 768)]:
		get_window().size = extent
		await settle()
		for child: Control in campaign._board.items.get_children():
			check(campaign._board.get_global_rect().encloses(child.get_global_rect()), "Poster stays inside its board")
		await capture("campaign-%dx%d" % [extent.x, extent.y])
	campaign._board.items.get_child(3).pressed.emit()
	await settle()
	var fight: IBMatchController = main._match_instance
	check(fight != null and fight._fighters[1].definition.id == id and fight._fighters[1].input.difficulty == 4, "Exotic poster launches its shown fighter at Expert")
	main._on_match_finished(&"ib_skybridge", false)
	await settle()
	check(main._campaign.visible, "Campaign board returns after the match")
	main.handle_back()
	await settle()


func verify_four_seat_hud(main: IBMainController, cards: Array[CardDefinition]) -> void:
	var ids: Array[String] = []
	for i: int in 4:
		ids.append(String(cards[i].id))
	main._start_match({"lan_session": main._lan, "lan_seat": 2, "lan_cards": ids, "stage_id": &"ib_flatform"})
	var fight: IBMatchController = main._match_instance
	fight.lan_begin()
	fight._touch.visible = true
	for extent: Vector2i in [Vector2i(1280, 720), Vector2i(1024, 600), Vector2i(1024, 768)]:
		get_window().size = extent
		await settle()
		for i: int in 4:
			var rect := fight._identity_panels[i].get_global_rect()
			check(fight.get_global_rect().encloses(rect), "Four-seat HUD panel stays on screen")
			check(rect.end.y <= fight.size.y * 0.34 and rect.position.y > fight._clock_label.get_global_rect().end.y, "Touch HUD stays above the stage and below the clock")
			if i > 0:
				check(not rect.intersects(fight._identity_panels[i - 1].get_global_rect()), "Adjacent seat HUD panels do not overlap")
		await capture("lan-four-seat-%dx%d" % [extent.x, extent.y])
	check("(You)" in fight._name_labels[2].text, "Seat three has the local identity marker")
	main._on_match_finished(&"ib_flatform", false)
	await settle()


func verify_combat_motion(main: IBMainController) -> void:
	var id := &"tf_slippin_cyd"
	var other_id := &"il_empress_rachel"
	for card: StringName in [id, other_id]:
		CardCollectionMgr.add_card(card, "verification")
	IconBrawlSaveManager.set_deck([id, other_id])
	get_window().size = Vector2i(1280, 720)
	main._start_match({"stage_id": &"ib_flatform", "training": true, "fighter_id": id, "opponent_id": other_id})
	var match_view: IBMatchController = main._match_instance
	var fighter := match_view._fighters[0]
	var foe := match_view._fighters[1]
	for _i: int in 26:
		await get_tree().physics_frame
	fighter.set_physics_process(false)
	foe.set_physics_process(false)
	match_view._resolver.set_physics_process(false)
	match_view._touch.hide()
	var camera := match_view._camera
	camera.fov = 42.0
	match_view.set_process(false)
	camera.position = Vector3(-3.2, 1.48, 6.0)
	# Force the original camera-relative backdrop quad to fit the test's tighter lens.
	camera.get_child(0)._resize()
	var motion = preload("res://icon_brawl/scripts/render/ib_combat_motion.gd")
	var animation_player := fighter._animator.get_player()
	for style: StringName in [&"jab", &"sweep", &"air_up", &"air_back", &"air_down", &"breaker", &"spin", &"shot"]:
		fighter.global_position.y = match_view._stage.main_floor_top().y + (0.60 if String(style).begins_with("air_") else 0.0)
		var windup: StringName = motion.attack(style, false)
		var contact: StringName = motion.attack(style, true)
		check(animation_player.has_animation(windup) and animation_player.has_animation(contact), "Production model loads both combat phases")
		fighter.present_pose(windup, 0.22)
		animation_player.speed_scale = 0.0
		animation_player.seek(animation_player.current_animation_length * 0.45, true)
		if style in [&"breaker", &"shot"]:
			await capture("motion-%s-windup" % style)
		fighter.present_pose(contact, 0.32)
		animation_player.speed_scale = 0.0
		animation_player.seek(0.0, true)
		await capture("motion-%s-contact" % style)
	# Now catch and throw through the production input, simulation and animation.
	animation_player.speed_scale = 1.0
	var floor := match_view._stage.main_floor_top().y
	fighter.global_position = Vector3(-3.65, floor + 0.05, 0.0)
	foe.global_position = Vector3(-2.45, floor + 0.05, 0.0)
	foe._iframe_time = 0.0
	fighter._set_facing(1)
	fighter.set_physics_process(true)
	foe.set_physics_process(true)
	match_view._resolver.set_physics_process(true)
	await settle()
	Input.action_press(&"brawl_grab")
	for frame: int in 11:
		await get_tree().physics_frame
	Input.action_release(&"brawl_grab")
	check(foe._held_by == fighter and animation_player.current_animation == "brawl/grab_hold" and foe._animator.get_player().current_animation == "brawl/grabbed", "Live grab plays both sustained grip poses")
	await capture("motion-live-grab")
	Input.action_press(&"brawl_move_left")
	for frame: int in 3:
		await get_tree().physics_frame
	Input.action_release(&"brawl_move_left")
	check(foe._held_by == null and foe.global_position.x < fighter.global_position.x, "Live Back input releases the victim on the rear side")
	await capture("motion-live-back-throw")
	match_view.set_process(true)
	match_view._show_pause_menu()
	for extent: Vector2i in [Vector2i(1280, 720), Vector2i(1024, 600), Vector2i(1024, 768)]:
		get_window().size = extent
		await settle()
		var drills := match_view._pause_overlay.find_children("*", "OptionButton", true, false)
		check(drills.size() == 1 and (drills[0] as OptionButton).size.x >= 220.0, "Training dummy labels fit inside their visible control")
		await capture("training-frame-step-and-dummy-%dx%d" % [extent.x, extent.y])
	main._on_match_finished(&"ib_flatform", false)
	await settle()


func verify_named_casts(main: IBMainController) -> void:
	var cases := [
		[&"mg_arch_mage_mara", &"", "mara-charged-ball-lightning", 26],
		[&"mg_arch_mage_mara", &"brawl_aim_up", "mara-thunderbolt", 14],
		[&"mg_ice_mage_ram", &"brawl_drop", "ram-ice-ward", 13],
		[&"mg_fire_mage_mik", &"brawl_aim_up", "mik-fire-disk", 16],
		[&"mg_heal_mage_misha", &"brawl_drop", "misha-arcane-barrier", 13],
		[&"tf_slippin_cyd", &"brawl_move_right", "cyd-power-slide", 13],
		[&"il_blademaster_rio", &"brawl_drop", "rio-counter-parry", 7],
	]
	var foe := &"il_empress_rachel"
	var roster: Array[StringName] = [foe]
	for sample: Array in cases:
		if sample[0] not in roster:
			roster.append(sample[0])
	for id in roster:
		CardCollectionMgr.add_card(id, "identity presentation verification")
	IconBrawlSaveManager.set_deck(roster)
	get_window().size = Vector2i(1280, 720)
	for sample: Array in cases:
		main._start_match({"stage_id": &"ib_flatform", "training": true, "fighter_id": sample[0], "opponent_id": foe})
		var fight: IBMatchController = main._match_instance
		var player := fight._fighters[0]
		check(player.definition.id == sample[0] and player.ability_names().size() == 4, "Named visuals use the production fighter")
		player.global_position = Vector3(-1.6, 0.08, 0.0)
		fight._fighters[1].global_position = Vector3(7.0, 0.08, 0.0)
		fight._camera.fov = 49
		fight._camera.position = Vector3(-0.4, 2.4, 9.5)
		fight._camera.get_child(0)._resize()
		fight.set_process(false)
		for tick: int in 12:
			await get_tree().physics_frame
		var action: StringName = sample[1]
		if action != &"":
			Input.action_press(action)
		Input.action_press(&"brawl_special")
		for tick: int in int(sample[3]):
			await get_tree().physics_frame
		if action != &"":
			Input.action_release(action)
		check(player._current_move != null and not player._current_move.kit.is_empty(), "Named cast receives live input")
		await capture(str(sample[2]))
		Input.action_release(&"brawl_special")
		main._on_match_finished(&"ib_flatform", false)
		await settle()
