## Real menu geometry, carousel navigation and historic identity captions. Disposable data only.
extends Node
var failures: int = 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func frames(count: int = 8) -> void:
	for _i: int in count: await get_tree().process_frame

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	# SubViewport dimensions below are logical canvas sizes; avoid compensating them twice.
	get_window().size = Vector2i(1920, 1080)
	await frames()
	ProfileMgr.create_profile("Menu layout", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	DevTools.set_dev_tools_enabled(true)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	for path: String in ["res://icons_tcg/scenes/tcg_main.tscn", "res://icons_td/scenes/td_main.tscn", "res://empire_icon/scenes/ei_main.tscn", "res://icon_arena/scenes/ia_main.tscn", "res://icon_brawl/scenes/ib_main.tscn"]:
		if not BuildProfile.is_game_available(StringName(path.get_base_dir().get_base_dir().get_file())): continue
		var menu: Control = load(path).instantiate()
		viewport.add_child(menu)
		await frames()
		for node: Node in menu.find_children("*", "Button", true, false):
			var button := node as Button
			if not button.is_visible_in_tree(): continue
			var expected: Color
			match button.text.to_upper():
				"CAMPAIGN": expected = MenuStyle.COIN_GOLD
				"QUICK PLAY", "QUICKPLAY", "QUICKPLAY VS AI", "PLAY", "SKIRMISH": expected = MenuStyle.QUICK_PLAY_SILVER
				"MODS": expected = MenuStyle.MOD_ORANGE
				"MULTIPLAYER": expected = MenuStyle.DECK_PURPLE
				"MAP EDITOR", "STAGE EDITOR", "FACTION EDITOR": expected = MenuStyle.DEV_TOOL_GREEN
				"EXIT": expected = Color.WHITE
				_: continue
			check(path + " " + button.text + " uses semantic color", button.get_theme_color("font_color").is_equal_approx(expected))
			if button.text.to_upper() == "CAMPAIGN":
				for state: String in ["font_hover_color", "font_focus_color", "font_pressed_color"]:
					check("Campaign keeps currency gold in " + state, button.get_theme_color(state).is_equal_approx(MenuStyle.COIN_GOLD))
			MenuStyle.apply_button_theme(button, UIThemeMgr.get_theme(&"tcg_menu"))
			check(button.text + " retains meaning after theme refresh", button.get_theme_color("font_color").is_equal_approx(expected))
		if "--capture" in OS.get_cmdline_user_args(): await capture(viewport, path.get_file().get_basename())
		menu.queue_free()
		await frames()
	var profile_host := ProfileBar.new()
	viewport.add_child(profile_host)
	await frames()
	profile_host._open_player_profile()
	check("profile opens directly without a loading-shell frame",
		profile_host._player_profile_overlay is PlayerProfileController)
	var profile: PlayerProfileController = profile_host._player_profile_overlay
	await frames()
	check("profile landing defers picture catalogue", profile._card_picker_grid == null and profile._all_picture_items.is_empty())
	check("profile landing avoids constructing a full match board",
		profile.find_children("*", "GameBoardController", true, false).is_empty())
	check("profile landing mirrors one production player side",
		profile._landing_front_surfaces.size() == Constants.FRONT_ROW_SIZE
		and profile._landing_back_surfaces.size() == Constants.BACK_ROW_SIZE
		and profile._landing_identity is IdentitySquare
		and profile._landing_deck is DeckSquare
		and profile._landing_graveyard is GraveyardSquare)
	check("profile player square carries live identity",
		profile._landing_identity.get_bottom_label() == ProfileMgr.get_username())
	var active_profile_deck: DeckDefinition = DeckMgr.get_active_deck()
	check("profile deck square carries live deck count",
		profile._landing_deck._count_label.text == str(active_profile_deck.card_ids.size()))
	check("profile landing banner spans its page", profile._landing_banner_panel.size.x > profile._landing_picture_button.size.x * 3.0)
	check("profile banner action has no placeholder text", profile._landing_banner_button.text.is_empty())
	check("profile username scales with the authored banner", profile._landing_name_label.get_theme_font_size("font_size") > 54)
	profile._landing_banner_button.mouse_entered.emit()
	var hover_banner: StyleBoxFlat = profile._landing_banner_panel.get_theme_stylebox("panel")
	check("banner action hover highlights the whole banner", hover_banner.border_color == profile.HIGHLIGHT_GOLD)
	profile._landing_banner_button.mouse_exited.emit()
	var board_art: Texture2D = ProfileMgr.get_board_background_texture(&"parchment_table")
	check("half-board art follows the standard nine-by-two dimensions",
		board_art != null and board_art.get_width() == 2880 and board_art.get_height() == 640)
	ProfileMgr.set_board_background(&"parchment_table")
	await frames(20)
	check("landing resolves only the selected half-board art",
		profile._landing_board_image.texture == board_art
		and ProfileMgr.get_marker_snapshot().get("board_background", "") == "parchment_table")
	for dimensions: Vector2i in [Vector2i(1920,1080), Vector2i(960,540), Vector2i(480,800), Vector2i(800,450)]:
		viewport.size = dimensions
		await frames(12)
		if profile._compact_profile_actions.visible:
			check("compact profile actions stay inside viewport " + str(dimensions), viewport.get_visible_rect().encloses(profile._compact_profile_actions.get_global_rect()))
			check("compact profile retains four customization actions", profile._compact_profile_actions.get_child(0).get_child_count() == 5)
			continue
		var banner_ratio: float = profile._landing_banner_panel.size.x / maxf(profile._landing_banner_panel.size.y, 1.0)
		check("profile banner keeps fixed ratio " + str(dimensions), absf(banner_ratio - 5.14) < 0.08)
		var board_rect: Rect2 = profile._landing_board_button.get_global_rect()
		var banner_rect: Rect2 = profile._landing_banner_panel.get_global_rect()
		var board_ratio: float = board_rect.size.x / maxf(board_rect.size.y, 1.0)
		check("player board keeps nine-by-two ratio " + str(dimensions),
			absf(board_ratio - profile.PLAYER_SIDE_BOARD_RATIO) < 0.08)
		check("profile landing siblings never overlap " + str(dimensions),
			not banner_rect.intersects(board_rect)
			and board_rect.position.y >= banner_rect.end.y + profile.LANDING_SECTION_GAP - 1.0)
		check("profile landing stays inside viewport " + str(dimensions),
			viewport.get_visible_rect().encloses(banner_rect)
			and viewport.get_visible_rect().encloses(board_rect))
		var sample_slot: Control = profile._landing_front_surfaces[0]
		check("player board slots remain square " + str(dimensions),
			absf(sample_slot.size.x - sample_slot.size.y) < 3.0)
	viewport.size = Vector2i(1920, 1080)
	await frames(12)
	if "--capture" in OS.get_cmdline_user_args(): await capture(viewport, "profile-landing")
	profile._landing_picture_button.pressed.emit()
	await frames(16)
	check("picture click lazily opens full-screen picker", profile._profile_popup != null and profile._card_picker_grid != null)
	check("picture picker exposes search season faction element and type filters",
		profile._picture_filter_search != null and profile._picture_filter_season != null
		and profile._picture_filter_faction != null and profile._picture_filter_element != null
		and profile._picture_filter_type != null)
	profile._picture_filter_season.select(1)
	profile._picture_filter_season.item_selected.emit(1)
	check("picture season filter works on metadata without rebuilding tiles",
		profile._card_picker_grid.item_count() > 0
		and profile._card_picker_grid._items.all(func(item: Dictionary) -> bool:
			return int(item.get("season", -1)) == Constants.Season.S25))
	profile._close_profile_popup()
	await frames()
	profile._landing_name_button.pressed.emit()
	await frames()
	check("username click opens banner text editor", profile._profile_popup != null and profile._banner_text_preview != null)
	profile._close_profile_popup()
	await frames()
	profile._landing_banner_button.pressed.emit()
	await frames(12)
	check("banner region opens banner picker", profile._profile_popup != null and profile._banner_row != null)
	check("banner picker separates unlocked choices above locked choices",
		profile._banner_grids.size() == 2
		and profile._banner_grids[0].get_index() < profile._banner_grids[1].get_index())
	for grid: GridContainer in profile._banner_grids:
		check("banner picker keeps exactly three responsive columns", grid.columns == 3)
		for child: Node in grid.get_children():
			if not child is Button:
				continue
			var banner_button := child as Button
			var ratio: float = banner_button.size.x / maxf(banner_button.size.y, 1.0)
			var banner_label: Label = banner_button.get_meta(&"banner_label") as Label
			var avatar_frame: PanelContainer = banner_button.get_meta(&"avatar_frame") as PanelContainer
			check("banner tile keeps the authored ratio", absf(ratio - profile.BANNER_RATIO) < 0.08)
			check("banner tile names the banner instead of the profile",
				not banner_label.text.is_empty() and banner_label.text != ProfileMgr.get_username())
			var banner_avatar := avatar_frame.get_child(0) as TextureRect
			check("banner tile carries the live profile picture", banner_avatar.texture != null)
			check("banner name starts beside the profile picture",
				banner_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT)
	for locked_button: Node in profile._banner_grids[1].get_children():
		if locked_button is Button:
			check("locked banner remains visible and disabled", (locked_button as Button).disabled)
	profile._close_profile_popup()
	await frames()
	var landing_board_preview: AspectRatioContainer = profile._landing_board_frame
	profile._landing_board_button.pressed.emit()
	await frames(16)
	check("board editor reuses the launcher player-side preview",
		profile._profile_popup != null and profile._landing_board_frame == landing_board_preview
		and profile._board_preview_in_popup)
	check("board editor preview spans the popup %s" % profile._landing_board_frame.size,
		profile._landing_board_frame.size.x > viewport.size.x * 0.85)
	check("board editor preview keeps nine-by-two geometry %s" % profile._landing_board_frame.size,
		absf(profile._landing_board_frame.size.x / profile._landing_board_frame.size.y
			- profile.PLAYER_SIDE_BOARD_RATIO) < 0.08)
	ProfileMgr.set_board_background(&"none")
	await frames(8)
	check("Theme Default clears authored art live and reveals the procedural background",
		profile._landing_board_image.texture == null
		and profile._landing_board_background.is_visible_in_tree())
	ProfileMgr.set_board_background(&"parchment_table")
	await frames(12)
	check("authored board backgrounds update the open editor live",
		profile._landing_board_image.texture == board_art)
	profile._close_profile_popup()
	await frames()
	check("board preview returns to the landing page after close",
		profile._landing_board_frame.get_parent() == profile._landing_page
		and not profile._board_preview_in_popup)
	profile_host._close_player_profile()
	profile_host.queue_free()
	await frames()
	var mini: MiniMainController = load("res://icons_mini/scenes/mini_main.tscn").instantiate()
	viewport.add_child(mini)
	await frames()
	check("carousel lists every launcher-visible registered game",
		mini._games.size() == PluginLoader.get_ui_descriptors().size())
	check("profile Exit uses red on black", mini._profile_bar._exit_button._glyph.color == ExitButton.EXIT_RED and mini._profile_bar._exit_button.get_theme_stylebox("panel").bg_color == Color.BLACK)
	check("TCG square uses the CyberGIRL shortcode", mini._shortcode(mini._games[0]) == "TCG")
	check("carousel shows live Cards Matches and Achievements", mini._tiles[2].get_node("GameMetadata/Content/Progress").text.contains("Cards:") and mini._tiles[2].get_node("GameMetadata/Content/Progress").text.contains("Matches:") and mini._tiles[2].get_node("GameMetadata/Content/Achievements").text.contains("Achievements:"))
	var before_cards: String = mini._tiles[2].get_node("GameMetadata/Content/Progress").text
	CardCollectionMgr.add_card(&"gg_chef_julia", "fixture")
	check("collection changes refresh launcher stats immediately", mini._tiles[2].get_node("GameMetadata/Content/Progress").text != before_cards)
	for dimensions: Vector2i in [Vector2i(1920,1080), Vector2i(1280,720), Vector2i(1024,600), Vector2i(1024,768)]:
		viewport.size = dimensions
		await frames(16)
		check("launcher fits " + str(dimensions), viewport.get_visible_rect().encloses(mini._menu_container.get_global_rect()) and mini._page_area.size.y > 40)
		var bar: ProfileBar = mini._profile_bar
		for chip: Control in [bar._dev_console_button, bar._sound_button, bar._exit_button]:
			check("square action fits " + str(dimensions), chip.size.is_equal_approx(bar._exit_button.size) and is_equal_approx(chip.size.x, chip.size.y) and chip.global_position.y + chip.size.y <= ProfileBar.BAR_BOTTOM + 1)
		for chip: Control in [bar._deck_button, bar._shop_button]:
			check("branded action has 1.6 width " + str(dimensions), is_equal_approx(chip.size.y, bar._exit_button.size.y) and is_equal_approx(chip.size.x, roundf(chip.size.y * 1.6)))
		check("currency height matches actions " + str(dimensions), is_equal_approx(bar._counter_panel.size.y, bar._exit_button.size.y))
		check("banner is flush " + str(dimensions), bar._banner_panel.position.is_zero_approx())
		check("Play is green on black", mini._play_button.get_theme_color("font_color") == MiniMainController.PLAY_GREEN and mini._play_button.get_theme_stylebox("normal").bg_color == Color.BLACK)
		var content: Node = mini._tiles[2].get_node("GameMetadata/Content")
		var title_font: int = content.get_node("Name").get_theme_font_size("font_size")
		var play_font: int = mini._play_button.get_theme_font_size("font_size")
		check("tile title leads progress type " + str(dimensions), title_font > content.get_node("Progress").get_theme_font_size("font_size") and play_font > content.get_node("Achievements").get_theme_font_size("font_size"))
		for control: Control in [mini._play_button, mini._mods_button]:
			check("launcher text and actions stay visible " + str(dimensions), viewport.get_visible_rect().encloses(control.get_global_rect()) and control.get_global_rect().position.y >= ProfileBar.BAR_BOTTOM)
		for button: Button in [mini._mods_button]:
			check("footer matches preview type " + str(dimensions), button.get_theme_font_size("font_size") == mini._code_font and button.size.y >= 48)
		for index: int in mini._games.size():
			mini._select_page(index)
			await get_tree().create_timer(0.25).timeout
			check_carousel(mini, dimensions)
			if "--capture" in OS.get_cmdline_user_args() and index in [0, mini._games.size() - 1]: await capture(viewport, "mini-%dx%d-%s" % [dimensions.x, dimensions.y, mini._games[index].game_id])
		mini._select_page(mini._games.size())
		await get_tree().create_timer(0.25).timeout
	mini._arrows[0].pressed.emit()
	await get_tree().create_timer(0.3).timeout
	check("previous arrow wraps one game to last", mini._active_page == mini._games.size() - 1 and mini._tiles[2].get_meta("game_index") == mini._active_page)
	mini._arrows[1].pressed.emit()
	await get_tree().create_timer(0.3).timeout
	check("next arrow wraps one game to first", mini._active_page == 0 and mini._tiles[2].get_meta("game_index") == 0)
	mini._tiles[3].pressed.emit()
	await get_tree().create_timer(0.3).timeout
	check("neighbor tile selects one game into the center", mini._active_page == 1 and mini._tiles[2].get_meta("game_index") == 1)
	mini._show_mods()
	await frames()
	check("Mods opens with one profile bar", mini._mods_instance != null and not mini._profile_bar.visible)
	mini.handle_back()
	await frames()
	check("Back from Mods restores the carousel", mini._mods_instance == null and mini._profile_bar.visible and mini._menu_container.visible)
	mini.queue_free()
	await frames()
	var log_host := Control.new()
	log_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(log_host)
	var combat_log := CombatLogController.new()
	combat_log.set_anchors_preset(Control.PRESET_TOP_WIDE)
	log_host.add_child(combat_log)
	await frames()
	combat_log.attach_overlay(log_host, CombatLogController.bar_height())
	await frames()
	check("log filter is absent from the permanent match bar", combat_log._filter_btn.get_parent() == log_host and not combat_log._filter_btn.visible)
	combat_log.toggle_expanded()
	await frames()
	check("expanded console shows its floating filter", combat_log._filter_btn.visible and combat_log._filter_btn.position.y >= CombatLogController.bar_height() and is_equal_approx(combat_log._filter_btn.get_global_rect().end.x, log_host.get_global_rect().end.x - 10.0))
	combat_log.toggle_expanded()
	await get_tree().create_timer(0.2).timeout
	check("closing console hides its filter", not combat_log._filter_btn.visible)
	log_host.queue_free()
	await frames()
	var panel := MatchHistoryPanel.new()
	var entry := {"opponent_name": "Hearty Chefs", "opponent_deck": "Hearty Chefs", "opponent_deck_pic": "gg_chef_julia", "mode": "campaign"}
	check("historic duplicate caption resolves the Icon name", panel._identity_name(entry, false) == CardDatabase.get_card(&"gg_chef_julia").card_name)
	entry.mode = "lan"
	check("human LAN name matching a deck remains intact", panel._identity_name(entry, false) == "Hearty Chefs")
	panel.free()
	var battle := CardBattleController.new()
	battle._deck_defs[false] = load("res://shared/data/decks/odd/gourmet_guild_iron_chef.tres")
	check("new AI history records use an Icon name", battle._history_opponent_name() == CardDatabase.get_card(&"gg_chef_julia").card_name)
	battle._history_opponent_card_id = &"gg_chef_liz"
	check("history names the selected bounty portrait", battle._history_opponent_name() == CardDatabase.get_card(&"gg_chef_liz").card_name)
	battle._opponent_display_name = "Hearty Chefs"
	check("new LAN history preserves human names", battle._history_opponent_name() == "Hearty Chefs")
	battle.free()
	viewport.queue_free()
	await frames()
	print("MENU STANDARDS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func check_carousel(mini: MiniMainController, dimensions: Vector2i) -> void:
	var context: String = " at " + str(dimensions)
	check("carousel shows exactly three tiles" + context, mini._tiles.filter(func(tile: Button) -> bool: return tile.visible).size() == 3)
	for slot: int in [1, 2, 3]:
		var tile: Button = mini._tiles[slot]
		var index: int = posmod(mini._active_page + slot - 2, mini._games.size())
		check("tile shows its queued game" + context, tile.get_meta("game_index") == index and tile.get_node("GameMetadata/Content/Name").text == mini._game_name(mini._games[index]))
		check("preview remains square for " + tile.text + context, is_equal_approx(tile.size.x, tile.size.y))
		check("metadata stays inside game square" + context, tile.get_global_rect().grow(1).encloses(tile.get_node("GameMetadata").get_global_rect()))
		check("tile is inside the carousel" + context, mini._track.get_global_rect().encloses(tile.get_global_rect()))
		check("tile has the right dimensional tag" + context, tile.get_node("DimensionTag").text == mini._games[index].dimension_tag)
		var style: StyleBoxFlat = tile.get_theme_stylebox("normal")
		check("only center tile has the gold glow" + context, (style.border_color == MenuStyle.COIN_GOLD and style.shadow_size > 0) if slot == 2 else style.shadow_size == 0)
	check("title follows selected game" + context, mini._tiles[2].get_node("GameMetadata/Content/Name").text == mini._game_name(mini._games[mini._active_page]))

func capture(viewport: SubViewport, name: String) -> void:
	await RenderingServer.frame_post_draw
	viewport.get_texture().get_image().save_png("/tmp/fq-menu-" + name + ".png")
