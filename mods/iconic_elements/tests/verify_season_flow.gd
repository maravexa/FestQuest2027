extends Node
## Exercise the production menu routes with isolated profiles and actual mod toggles.
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const MAIN_SCENE := "res://icons_tcg/scenes/tcg_main.tscn"
const PICKER_SCENE := "res://icons_tcg/scenes/guild_select.tscn"
const MOD_PICKER := "res://mods/iconic_elements/scripts/quickplay_select.gd"
const MOD_COLLECTION := "res://mods/iconic_elements/scripts/collection_view.gd"
const BountyVisuals = preload("res://shared/ui/bounty_poster_visuals.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var checks := 0
var failures := 0
var capture_dir := ""

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Elements flow checks require an isolated TCG_CONTRACT_USER_ROOT.")
		get_tree().quit(2)
		return
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Elements season flow: " + label)

func frames(count: int = 8) -> void:
	for _index in count:
		await get_tree().process_frame

func contrast_ratio(foreground: Color, background: Color) -> float:
	var front := foreground.srgb_to_linear().get_luminance()
	var back := background.srgb_to_linear().get_luminance()
	return (maxf(front, back) + 0.05) / (minf(front, back) + 0.05)

func capture(label: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await frames()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))

func script_path(node: Object) -> String:
	return node.get_script().resource_path if is_instance_valid(node) and node.get_script() != null else ""

func has_label_text(root: Node, text: String) -> bool:
	if root is Label and root.text == text:
		return true
	if root is Button and root.text == text:
		return true
	for child: Node in root.get_children():
		if has_label_text(child, text):
			return true
	return false

func left_click() -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	return event

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	ProfileMgr.create_profile("Elements Menu Flow", "res://icons_tcg/data/test/test_player_deck.tres")
	ProfileMgr.set_profile_picture(&"mg_fire_mage_mik")
	ModLoader.set_mod_enabled("iconic_elements", true)
	DevTools.set_dev_tools_enabled(false)
	check(TCGModContext.elements_enabled(), "bundled mod is available and enabled")
	var starter_collection := Collection.new()
	starter_collection.configure(TCGModContext.elements_catalog())
	check(starter_collection.choose_starter(6) == OK, "established route fixture selects its Original starter")
	var menu: TCGMainController = load(MAIN_SCENE).instantiate()
	add_child(menu)
	await frames()
	var bar: ProfileBar = menu._profile_bar
	check(menu._campaign_btn.text == "CAMPAIGN" and menu._quickplay_btn.text == "QUICKPLAY", "main menu keeps CAMPAIGN and uses QUICKPLAY")
	check(menu._icons_word.text == "ICONIC" and not menu._amp_word.visible
		and menu._minions_word.text == "ELEMENTS" and menu._icons_word.material != null
		and menu._icons_word.material == menu._minions_word.material
		and (menu._icons_word.material as ShaderMaterial).shader.code.contains("1.0 - t")
		and menu._icons_word.get_theme_color("font_outline_color") == Color.BLACK,
		"active mod title uses one continuous twelve-element fill with its reversed gradient outline")
	check(not bar._dev_console_button.visible, "shared console button is hidden with Dev Tools disabled")
	await capture("main")

	menu._campaign_btn.pressed.emit()
	await frames()
	check(menu._elements_instance != null and menu._elements_instance.launch_mode == "campaign" and menu._campaign_instance == null, "CAMPAIGN opens the Elements level menu")
	if menu._elements_instance != null:
		check(menu._elements_instance.level_buttons.size() == 6 and menu._elements_instance._profile_bar.visible, "Elements campaign omits Top 50 and retains the profile bar")
		var campaign: Control = menu._elements_instance
		check(not campaign._quest_reward_marker.visible and campaign._oracle_reward_marker.visible
			and campaign._quest_reward_marker.marker_color == campaign._quest_button.get_theme_color("font_color")
			and campaign._oracle_reward_marker.marker_color == campaign._oracle_button.get_theme_color("font_color"),
			"campaign reward markers follow claim availability and inherit each button accent")
		check(campaign.level_buttons.back().disabled, "False Gods remain disabled until quest chain is complete")
		check(campaign._quest_button.text == "QUESTS", "campaign quest action keeps its stable QUESTS label")
		check(campaign._score_button != null and campaign._score_button.text == "SCORE: 0"
			and campaign._score_button.get_theme_stylebox("normal") != null,
			"campaign score is a bordered gold tracker button")
		campaign._score_button.pressed.emit()
		await frames()
		check(campaign._overlay != null
			and script_path(campaign._overlay) == "res://mods/iconic_elements/scripts/score_tracker.gd"
			and campaign._overlay._chart.entries.is_empty()
			and campaign._overlay._result_body.text.contains("next settled Campaign result"),
			"score button opens the full-screen graph with an honest empty-history state")
		var score_readout := campaign._overlay.find_child("ScoreReadout", true, false) as Label
		check(score_readout != null and absf(score_readout.get_global_rect().get_center().x
			- campaign._overlay.get_global_rect().get_center().x) < 2.0,
			"score readout is centered in the tracker top bar")
		var point_fixture := {"match_id": "fixture-3", "settled_at": 1, "level": 2,
			"opponent": "Test Opponent", "opponent_deck": "Test Deck",
			"opponent_portrait_id": "etg_v_1603", "match_duration_seconds": 125,
			"turns": 14, "opponent_hp": 23, "opponent_max_hp": 100,
			"player_deck_remaining": 9, "opponent_deck_remaining": 11,
			"won": false, "player_hp": -3, "max_hp": 100,
			"score_before": 12, "score_delta": -5, "score_after": 7}
		var point_history := [
			{"match_id": "fixture-1", "settled_at": 1, "level": 0, "opponent": "Trainer",
				"won": true, "player_hp": 40, "max_hp": 50, "score_before": 0, "score_delta": 5, "score_after": 5},
			{"match_id": "fixture-2", "settled_at": 1, "level": 1, "opponent": "Random",
				"won": true, "player_hp": 75, "max_hp": 100, "score_before": 5, "score_delta": 7, "score_after": 12},
			point_fixture,
		]
		campaign._overlay.history = point_history
		campaign._overlay._chart.set_entries(point_history)
		campaign._overlay._chart.select_point(2)
		check(campaign._overlay._result_heading.text == "MATCH 3"
			and campaign._overlay._result_body.text.contains("DEFEAT")
			and campaign._overlay._result_body.text.contains("Score change: -5")
			and campaign._overlay._result_body.text.contains("Deck: Test Deck")
			and campaign._overlay._result_body.text.contains("Match length: 2:05")
			and campaign._overlay._result_body.text.contains("Turns: 14")
			and campaign._overlay._portrait.visible,
			"selecting a score point reveals deck identity, portrait, match stats and signed score change")
		var chart_type := campaign._overlay.find_child("ChartType", true, false) as OptionButton
		chart_type.select(1)
		chart_type.item_selected.emit(1)
		check(campaign._overlay._chart.chart_type == &"candle", "score tracker offers candle charts")
		chart_type.select(2)
		chart_type.item_selected.emit(2)
		check(campaign._overlay._chart.chart_type == &"points"
			and campaign._overlay._chart._entry_color(point_history[0]) == Color("67d47a")
			and campaign._overlay._chart._entry_color(point_fixture) == Color("e5484d"),
			"score tracker offers points and colors gains green and losses red")
		await capture("score-tracker")
		campaign._overlay.closed.emit()
		await frames()
		var locked_false_god: Button = campaign.level_buttons.back()
		var locked_title := locked_false_god.find_child("LevelTitle", true, false) as Label
		var locked_rarity := locked_false_god.find_child("RarityLabel", true, false) as Label
		var locked_portrait := locked_false_god.find_child("BountyPortrait", true, false) as Control
		var locked_caption := locked_portrait.get_child(locked_portrait.get_child_count() - 1) as Label
		var locked_frame := locked_false_god.find_child("ArtFrame", true, false) as PanelContainer
		var locked_art := locked_false_god.find_child("CardArt", true, false) as TextureRect
		var locked_fill := locked_false_god.find_child("RedactedArt", true, false) as ColorRect
		var locked_art_caption := locked_false_god.find_child("RedactedCaption", true, false) as Label
		var locked_frame_style := locked_frame.get_theme_stylebox("panel") as StyleBoxFlat
		var revealed_identity: Dictionary = campaign._campaign_identity(
			campaign.catalog.level_definitions()[6], campaign._level_opponents[6], true)
		check(locked_title.text == "???" and locked_rarity.text == "???" and locked_caption.text == "???"
			and locked_caption.visible and locked_caption.custom_minimum_size.y > 0.0
			and locked_art_caption.text == "?"
			and locked_art_caption.get_theme_color("font_color") == Color.BLACK,
			"locked False God identity is redacted while retaining the shared caption spacing")
		check(locked_fill != null and locked_fill.color == campaign.LOCKED_FALSE_GOD_COLOR
			and locked_art != null and not locked_art.visible
			and locked_frame_style.border_color == campaign.LOCKED_FALSE_GOD_COLOR,
			"locked False God portrait and border use a solid grey redaction")
		check(revealed_identity.title == "False God" and revealed_identity.rarity == "False God"
			and revealed_identity.caption == str(campaign._level_opponents[6].name) and not revealed_identity.concealed,
			"False God identity restores when the quest unlock gate opens")
		await verify_quest_claim(campaign)
		CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "fixture:entryfunds", 100, {}, str(ProfileMgr.get_profile_id()))
		var balance: int = CurrencyMgr.get_currency(Collection.CURRENCY_ID)
		var foe: Dictionary = campaign.catalog.opponent_definition(2, 6, 2027)
		var invalid_foe := foe.duplicate(true)
		invalid_foe.cards = ["unavailable_card"]
		campaign._start_level(2, invalid_foe)
		check(campaign._overlay == null and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "failed native startup never charges the entry fee")
		campaign.collection.load_profile()
		var progression_before_forfeit: Dictionary = campaign.collection.progression_state()
		var history_before_forfeit: int = progression_before_forfeit.get("score_history", []).size()
		campaign._start_level(2, foe)
		check(campaign._overlay != null and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance - 5, "successful Level 2 launch charges the displayed five Electrum once")
		campaign._start_level(2, foe)
		check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance - 5, "duplicate launch while battle is open cannot charge again")
		campaign._overlay.exit_requested.emit()
		await frames()
		campaign.collection.load_profile()
		var progression_after_forfeit: Dictionary = campaign.collection.progression_state()
		var forfeit_point: Dictionary = progression_after_forfeit.score_history.back()
		check(campaign.match_state.winner == 1
			and progression_after_forfeit.score_history.size() == history_before_forfeit + 1
			and not forfeit_point.won and forfeit_point.score_delta == -5
			and int(progression_after_forfeit.score) == int(progression_before_forfeit.score) - 5,
			"quitting a live Campaign match records one immediate loss and score deduction")
		check(not has_label_text(menu._elements_instance, "CHOOSE YOUR CHALLENGER"), "Elements campaign does not reserve a challenger heading row")
		var foresight := preload("res://mods/iconic_elements/scripts/oracle_service.gd").new()
		foresight.configure(campaign.catalog)
		check(foresight.claim().get("fresh", false), "revealed portrait fixture earns Oracle foresight")
		campaign._refresh_menu()
		await frames()
		var first_poster: Button = menu._elements_instance.level_buttons[0]
		check(first_poster.find_child("LevelIcon", true, false) == null,
			"campaign level headers contain text without level icons")
		var first_title := first_poster.find_child("LevelTitle", true, false) as Label
		check(first_title.get_theme_color("font_outline_color") == Color.BLACK
			and first_title.get_theme_constant("outline_size") >= 8,
			"campaign level text uses a bold black outline")
		var art := first_poster.find_child("CardArt", true, false) as TextureRect
		var frame := first_poster.find_child("ArtFrame", true, false) as Control
		var first_art_deadline := Time.get_ticks_msec() + 10000
		while art.texture == null and Time.get_ticks_msec() < first_art_deadline: await get_tree().process_frame
		var full_art_ratio := float(art.texture.get_width()) / float(art.texture.get_height()) if art != null and art.texture != null else 0.0
		var frame_ratio := frame.size.x / frame.size.y if frame != null and frame.size.y > 0.0 else 0.0
		check(art != null and art.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED and is_equal_approx(frame_ratio, full_art_ratio), "Elements bounty posters reuse the shared portrait with an uncropped source-art frame")
		check(menu._elements_instance._campaign_portrait_texture({"mark": 7}, &"") == Adapter.pip_texture(7),
			"artless campaign opponents fall back to their quanta symbol")
		var abomination: Dictionary = menu._elements_instance.catalog.deck_definition("etg_deck_ai2_5")
		var schrodinger: Dictionary = menu._elements_instance.catalog.deck_definition("etg_deck_ai3_3")
		check(menu._elements_instance._representative_art_id(abomination, 2) == &"etg_v_1102"
			and menu._elements_instance._representative_art_id(schrodinger, 3) == &"etg_v_1114",
			"named campaign decks prefer illustrated matching creatures")
		var mixed_art := {"name": "Mixed", "cards": ["etg_v_1114", "etg_v_3114"], "mark": 1}
		check(menu._elements_instance._representative_art_id(mixed_art, 4) == &"etg_v_3114"
			and menu._elements_instance._representative_art_id(mixed_art, 5) == &"etg_v_3114",
			"orange and red campaign tiers prefer upgraded card art")
		check(menu._elements_instance._deck_border_elements({"mark": 11, "cards": ["etg_v_2101"]}) == [11]
			and menu._elements_instance._deck_border_elements({"mark": 11, "cards": ["etg_v_2101", "etg_v_1201"]}) == [11, 2]
			and menu._elements_instance._deck_border_elements({"mark": 11, "cards": ["etg_v_2101", "etg_v_1201", "etg_v_1602"]}) == [11, 2, 6]
			and menu._elements_instance._deck_border_elements({"mark": 11, "cards": ["etg_v_2101", "etg_v_1201", "etg_v_1602", "etg_v_1709"]}).size() == 4,
			"campaign border classification distinguishes mono, duo, three-tone and rainbow decks")
		var expected_accents: Array[Color] = [Color("4f8cff"), Color("35d7e8"), Color("67d47a"),
			Color("f2cc4d"), Color("f39a3c"), Color("e5484d")]
		var expected_taglines := ["Trainer", "Random", "Normal", "Elder", "Half-Blood", "False God"]
		var poster_bands_valid := true
		for index: int in menu._elements_instance.level_buttons.size():
			var poster: Button = menu._elements_instance.level_buttons[index]
			var portrait := poster.find_child("BountyPortrait", true, false) as Control
			var portrait_art := poster.find_child("CardArt", true, false) as TextureRect
			var pictured_id := StringName(str(portrait.get_meta("card_id", ""))) if portrait != null else &""
			var pictured_card: Dictionary = menu._elements_instance.catalog.cards.get(str(pictured_id), {})
			var level_id: int = [0, 1, 2, 3, 4, 6][index]
			var opponent: Dictionary = menu._elements_instance._level_opponents[level_id]
			var expected_portrait: Texture2D = menu._elements_instance._campaign_portrait_texture(opponent, pictured_id)
			var border_elements: Array[int] = menu._elements_instance._deck_border_elements(opponent)
			var actual_colors: Array = portrait.get_meta("border_colors", []) if portrait != null else []
			var expected_colors: Array[Color] = []
			var concealed := level_id == 6 and poster.disabled
			if concealed:
				expected_colors.append(Color("777777"))
			else:
				for element: int in border_elements:
					expected_colors.append(Adapter.element_color(element))
			var art_deadline := Time.get_ticks_msec() + 10000
			while not concealed and portrait_art != null and portrait_art.texture == null and Time.get_ticks_msec() < art_deadline:
				await get_tree().process_frame
			check(portrait_art != null and ((concealed and not portrait_art.visible) or (portrait_art.texture == expected_portrait
				and (Adapter.card_art(pictured_card) != null or portrait_art.texture == Adapter.pip_texture(int(opponent.mark))))),
				"campaign poster uses bundled card art or its opponent quanta fallback")
			check(actual_colors == expected_colors and bool(portrait.get_meta("rainbow_border", false)) == (not concealed and border_elements.size() > 3)
				and ((poster.find_child("GradientBorder", true, false) != null) == (not concealed and border_elements.size() > 1)),
				"campaign portrait border renders the deck's mono, gradient or rainbow element palette")
			var normal := poster.get_theme_stylebox("disabled" if poster.disabled else "normal") as StyleBoxFlat
			var reward_panel := poster.find_child("RewardPanel", true, false) as PanelContainer
			var rarity := poster.find_child("RarityLabel", true, false) as Label
			var title := poster.find_child("LevelTitle", true, false) as Label
			var separators := poster.find_children("*", "HSeparator", true, false)
			poster_bands_valid = poster_bands_valid and normal != null and normal.border_color == expected_accents[index] \
				and reward_panel != null and reward_panel.size_flags_vertical == Control.SIZE_SHRINK_END \
				and reward_panel.size.y >= poster.size.y * 0.29 and reward_panel.size.y <= poster.size.y * 0.35 \
				and rarity != null and title != null and rarity.get_parent() != title.get_parent() \
				and separators.size() == 1
			check(rarity != null and rarity.text == ("???" if concealed else expected_taglines[index]),
				"campaign poster shows the requested tier tagline")
			var reward_rows := reward_panel.get_child(0)
			var reward_background := (reward_panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
			check(reward_rows.get_child_count() == 7, "four reward lines have three separators")
			for separator_index: int in [1, 3, 5]:
				var separator := reward_rows.get_child(separator_index) as ColorRect
				check(separator != null and separator.custom_minimum_size.y == 1
					and separator.size.x > separator.size.y * 10 and separator.color.a >= 0.9
					and contrast_ratio(separator.color, reward_background) >= 1.5,
					"reward separators remain thin visible horizontal lines across the rarity palettes")
			for row_name: String in ["MASTERY", "COST", "SPINS", "HP"]:
				var reward_row := reward_rows.get_node(row_name)
				var value := reward_row.find_child("Value", true, false) as Label
				var text_color := value.get_theme_color("font_color")
				var semantic_color := text_color == MenuStyle.COIN_GOLD if row_name in ["MASTERY", "COST"] else (text_color.g > text_color.r and text_color.g > text_color.b if row_name == "HP" else true)
				check(semantic_color and reward_row.get_child(0).get_theme_color("font_color") == text_color
					and text_color.a >= 0.9 and contrast_ratio(text_color, reward_background) >= 4.5,
					"reward labels and values share readable colors, with gold currency and green health")
				var coin := reward_row.find_child("ElectrumIcon", true, false) as Control
				check((coin != null) == (row_name == "MASTERY" or row_name == "COST" and value.text != "FREE"), "Electrum symbol precedes paid values and leaves FREE alone")
				check(not "DB" in value.text, "reward amounts omit the DB suffix")
		check(poster_bands_valid, "level posters use the blue-to-red campaign colors with one line beneath each subtitle and separate expanding reward bands")
		await capture("campaign")
		menu._elements_instance._close()
	await frames()
	check(menu._elements_instance == null and menu._menu_container.visible and bar.visible, "campaign exit restores the main menu")

	menu._quickplay_btn.pressed.emit()
	await frames()
	var picker: Control = menu._guild_select_instance
	check(picker != null and picker.scene_file_path == PICKER_SCENE and script_path(picker) == MOD_PICKER, "QUICKPLAY reuses the shared two-seat picker scene with the mod controller")
	if picker != null:
		var picker_deadline := Time.get_ticks_msec() + 10000
		while not picker.get_meta("menu_ready", false) and Time.get_ticks_msec() < picker_deadline:
			await get_tree().process_frame
		check(picker.get_meta("menu_ready", false), "Quickplay reaches interactive readiness")
		check(picker.season_filter == [Constants.Season.MOD] and picker._visible_seasons() == [Constants.Season.MOD], "Quickplay exposes only the EtG mod season")
		var only_original: bool = not picker._original_decks.is_empty()
		for deck: Dictionary in picker._original_decks.values():
			only_original = only_original and deck.cards.all(func(id: String) -> bool: return id.begins_with("etg_v_") and picker.catalog.cards.has(id))
		check(only_original, "every Quickplay loadout contains only original Elements card IDs")
		for seat: bool in [true, false]:
			var grid: Control = picker._pickers[seat]
			check(grid.catalog_label == "EtG" and not grid._filter_toggle.visible, "shared deck grids identify EtG without core faction controls")
			var key := "etg_starter_6" if seat else "etg_starter_7"
			var entries: Array = grid._entries.filter(func(entry: Dictionary) -> bool: return entry.key == key)
			check(entries.size() == 1, "original starter is selectable from the shared grid")
			if not entries.is_empty():
				grid._scroll.scroll_vertical = int(grid._entry_rects[key].position.y)
				grid._update_virtual_window()
				await frames()
				var tile: Button = grid._deck_tiles.filter(func(button: Button) -> bool:
					return str(button.get_meta("entry").key) == key)[0]
				var tile_deadline := Time.get_ticks_msec() + 10000
				while (tile.get_child(0) as TextureRect).texture == null and Time.get_ticks_msec() < tile_deadline:
					await get_tree().process_frame
				check((tile.get_child(0) as TextureRect).texture != null,
					"Quickplay shared deck tiles resolve the Original deck portrait")
				grid.entry_picked.emit(entries[0])
		await capture("quickplay")
		picker._start_btn.pressed.emit()
		await frames()
		var match_menu: Control = menu._elements_instance
		check(match_menu != null and match_menu.launch_mode == "quickplay" and menu._battle_instance == null, "START MATCH routes through the Elements match flow")
		if match_menu != null:
			check(match_menu._overlay != null and match_menu.match_state._backend != null and match_menu.match_state.error.is_empty() and match_menu.match_state.players.size() == 2, "selected EtG decks start the native Original engine")
			check(match_menu.match_state.players[0].mark == 6 and match_menu.match_state.players[1].mark == 7, "grid selections preserve each deck element in the native match")
			check(match_menu._overlay._combat_log.game_context == DevCheats.Game.ICONIC_ELEMENTS, "in-match console uses the Elements command context")
			var balance_before := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
			var progression_before: Dictionary = match_menu.collection.progression_state()
			match_menu.match_state.winner = 0
			var practice: Dictionary = match_menu._reward_flow.settle()
			match_menu.collection.load_profile()
			check(not practice.fresh and practice.spins == 0 and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance_before and match_menu.collection.progression_state() == progression_before, "Quickplay cannot farm currency, cards or tutorial quests")
			match_menu._overlay.exit_requested.emit()
			await frames()
		check(menu._elements_instance == null and menu._guild_select_instance == picker and picker.visible and picker.process_mode == Node.PROCESS_MODE_INHERIT, "match exit returns to the same shared Quickplay picker")
		picker.back_requested.emit()
	await frames()

	menu._multiplayer_btn.pressed.emit()
	await frames()
	var pvp: Control = menu._elements_instance
	check(script_path(pvp) == "res://mods/iconic_elements/scripts/multiplayer_controller.gd" and menu._mp_browser_instance == null, "MULTIPLAYER routes to the Elements PVP controller")
	if pvp != null:
		check(pvp.browser is MultiplayerBrowserController and pvp.session.mod_identity.get("id") == "iconic_elements", "PVP uses the shared browser with Elements server identity")
		check(pvp.session.mod_loadout.deck_ids.all(func(id: String) -> bool: return id.begins_with("etg_v_")), "PVP loadout uses only EtG cards")
		var square_art := pvp.browser._deck_profile_btn.get_child(0) as TextureRect
		check(not pvp.browser._deck_profile_btn.disabled and square_art != null and square_art.texture != null,
			"PVP bottom-left deck square shows the selected Original portrait and remains interactive")
		pvp.browser._deck_profile_btn.pressed.emit()
		await frames()
		check(pvp.browser._deck_popup is SavedDeckPickerPopup
			and not pvp.browser._deck_popup._grid._entries.is_empty(),
			"PVP deck square opens the shared saved-deck picker")
		if pvp.browser._deck_popup != null:
			var popup_tile: Button = pvp.browser._deck_popup._grid._deck_tiles[0]
			var popup_art_deadline := Time.get_ticks_msec() + 10000
			while (popup_tile.get_child(0) as TextureRect).texture == null and Time.get_ticks_msec() < popup_art_deadline:
				await get_tree().process_frame
			check((popup_tile.get_child(0) as TextureRect).texture != null,
				"PVP saved-deck picker uses the same Original portrait flow")
			pvp.browser._deck_popup.dismissed.emit()
			await frames()
		pvp.browser.back_requested.emit()
	await frames()
	check(menu._elements_instance == null and get_tree().root.get_node_or_null(NodePath(str(MultiplayerSession.SESSION_NODE_NAME))) == null, "PVP exit releases the shared network session")

	for shop: bool in [false, true]:
		var chip: Control = bar._shop_button if shop else bar._deck_button
		chip.gui_input.emit(left_click())
		await frames()
		var editor: Control = bar._editor_overlay
		check(script_path(editor) == MOD_COLLECTION and editor.shop_mode == shop, "profile shortcut opens the corresponding EtG collection view")
		if editor != null:
			check(not editor.card_ids.is_empty() and editor.card_ids.all(func(id: String) -> bool: return id.begins_with("etg_v_")), "profile collection route contains only Original cards")
			editor.closed.emit()
		await frames()

	menu._mods_btn.pressed.emit()
	await frames()
	check(script_path(menu._mods_instance) == "res://shared/ui/unified_mods.gd", "MODS retains the shared management screen")
	check(not has_label_text(menu._mods_instance, "PLAY ICONIC ELEMENTS"), "Mods uses only the Iconic Elements toggle row without a duplicate launch button")
	menu._mods_instance.back_requested.emit()
	await frames()
	menu._exit_btn.pressed.emit()
	await frames()
	var exit_dialog: StyledConfirmDialog
	for child: Node in menu.get_children():
		if child is StyledConfirmDialog and child.visible:
			exit_dialog = child
	check(exit_dialog != null, "EXIT retains the shared confirmation flow")
	if exit_dialog != null:
		exit_dialog._on_cancel()
		exit_dialog.queue_free()

	var catalog := TCGModContext.elements_catalog()
	var collection := Collection.new()
	collection.configure(catalog)
	var before_etg: Dictionary = collection.owned_cards()
	var before_core: Dictionary = CardCollectionMgr.owned_cards.duplicate(true)
	var denied: Array = DevCheats.run("/cardcollector", DevCheats.Game.ICONIC_ELEMENTS)
	collection.load_profile()
	check(denied.size() == 1 and denied[0].level == "error" and collection.owned_cards() == before_etg, "Elements grant commands cannot bypass the Dev Tools toggle")
	DevTools.set_dev_tools_enabled(true)
	await frames()
	check(bar._dev_console_button.visible, "enabling Dev Tools reveals the shared console button")
	bar._dev_console_button.gui_input.emit(left_click())
	await frames()
	var console: DevConsoleController = bar._dev_console_overlay
	check(console != null and console.game_context == DevCheats.Game.ICONIC_ELEMENTS, "shared console opens in the Elements context")
	if console != null:
		var console_bar: ProfileBar
		for child: Node in console.get_children():
			if child is ProfileBar:
				console_bar = child
		check(console_bar != null, "console retains its own shared profile header")
		if console_bar != null:
			for widget: Control in [console_bar._banner_panel, console_bar._profile_pic_frame, console_bar._profile_name_label, console_bar._counter_panel, console_bar._sound_button, console_bar._deck_button, console_bar._shop_button, console_bar._exit_button]:
				check(widget.is_visible_in_tree() and widget.size.x > 0 and widget.size.y > 0 and get_viewport().get_visible_rect().encloses(widget.get_global_rect()), "console profile widget remains visible within the viewport: " + widget.get_class())
			check(console_bar._profile_pic.texture != null and not console_bar._dev_console_button.visible, "console header retains the selected profile picture and suppresses recursive console entry")
			console_bar._shop_button.gui_input.emit(left_click())
			await frames()
			check(script_path(console_bar._editor_overlay) == MOD_COLLECTION and console_bar._editor_overlay.shop_mode, "console header SHOP opens the EtG collection overlay")
			if console_bar._editor_overlay != null:
				console_bar._editor_overlay.closed.emit()
			await frames()
			check(console_bar._editor_overlay == null and console.is_visible_in_tree(), "closing the nested shop returns to the same console")
		console._input.text_submitted.emit("/cardcollector")
		await frames()
		collection.load_profile()
		check(catalog.cards.keys().all(func(id: String) -> bool: return collection.owned_count(id) == int(before_etg.get(id, 0)) + (0 if bool(catalog.cards[id].get("token", false)) else 5)), "console command grants five copies of each collectible Original card")
		check(CardCollectionMgr.owned_cards == before_core, "Elements cheats leave the core card collection unchanged")
		check(console._output.get_parsed_text().contains("Iconic Elements cardcollector complete"), "shared terminal renders the mod command result")
		console._input.text_submitted.emit("/help")
		await capture("console")
		if console_bar != null:
			console_bar._exit_button.gui_input.emit(left_click())
		else:
			console.back_requested.emit()
	await frames()
	check(bar._dev_console_overlay == null and menu._menu_container.visible, "console header Exit returns to the main menu")

	ModLoader.set_mod_enabled("iconic_elements", false)
	await frames()
	check(not TCGModContext.elements_enabled() and TCGModContext.effective_game(DevCheats.Game.ICONS_MINIONS) == DevCheats.Game.ICONS_MINIONS, "disabling the mod restores the core context immediately")
	check(menu._icons_word.text == "ICONS" and menu._amp_word.visible and menu._amp_word.text == "&"
		and menu._minions_word.text == "MINIONS" and menu._icons_word.material == null,
		"disabling the mod restores the core main-menu title")
	check(TCGModContext.effective_game(DevCheats.Game.ICONS_TD) == DevCheats.Game.ICONS_TD, "other games retain their own console context")
	denied = DevCheats.run("/cardcollector", DevCheats.Game.ICONIC_ELEMENTS)
	check(denied.size() == 1 and denied[0].level == "error", "disabled mod cannot execute retained Elements commands")
	menu._campaign_btn.pressed.emit()
	await frames()
	check(menu._campaign_instance is CampaignMainController and menu._elements_instance == null, "CAMPAIGN restores the core campaign when the mod is disabled")
	menu._campaign_instance.back_requested.emit()
	await frames()
	menu._quickplay_btn.pressed.emit()
	await frames()
	picker = menu._guild_select_instance
	check(picker != null and picker.scene_file_path == PICKER_SCENE and script_path(picker) == "res://icons_tcg/scripts/guild_select_controller.gd" and Constants.Season.MOD not in picker.season_filter, "QUICKPLAY restores the core seasonal catalogue")
	picker.back_requested.emit()
	await frames()
	menu._multiplayer_btn.pressed.emit()
	await frames()
	check(menu._mp_browser_instance is MultiplayerBrowserController and menu._elements_instance == null and menu._mp_session.mod_identity.is_empty(), "MULTIPLAYER restores the standard server browser")
	menu._mp_browser_instance.back_requested.emit()
	await frames()
	for shop: bool in [false, true]:
		if shop:
			bar.activate_shop_button()
		else:
			bar.activate_deck_button()
		await frames()
		check(bar._editor_overlay is DeckBuilderController, "profile DECK and SHOP restore the core editor when mod is disabled")
		bar._close_editor()
		await frames()
	bar._dev_console_button.gui_input.emit(left_click())
	await frames()
	check(bar._dev_console_overlay is DevConsoleController and bar._dev_console_overlay.game_context == DevCheats.Game.ICONS_MINIONS, "console restores the core command context when mod is disabled")
	bar._close_dev_console()
	menu.queue_free()
	await frames()
	print("ICONIC ELEMENTS SEASON FLOW: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func verify_quest_claim(campaign: Control) -> void:
	campaign._quest_button.pressed.emit()
	await frames()
	var popup: StyledConfirmDialog = _quest_popup(campaign)
	check(popup != null, "Quests menu button opens the shared popup")
	if popup == null:
		return
	var claim: Button = _quest_claim_button(popup)
	check(claim != null and claim.disabled, "initial quest cannot be claimed before its objective")
	popup.confirmed.emit()
	await frames()
	var prepared: Dictionary = campaign.collection.prepare_match_progress(true, 0, 100, 100)
	check(prepared.error == OK, "prepare a completed tutorial objective through collection API")
	var saved := CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "fixture:quest-ui-objective", 0,
		{Collection.FILE_NAME: prepared.data}, str(ProfileMgr.get_profile_id()))
	check(saved == OK, "save tutorial objective without paying a quest reward")
	var balance := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	campaign._refresh_menu()
	await frames()
	check(campaign._quest_reward_marker.visible
		and campaign._quest_reward_marker.marker_color == campaign._quest_button.get_theme_color("font_color")
		and campaign._quest_button.text == "QUESTS",
		"claimable quest raises the Quests button's accent-colored reward marker")
	campaign._quest_button.pressed.emit()
	await frames()
	popup = _quest_popup(campaign)
	claim = _quest_claim_button(popup) if popup != null else null
	check(claim != null and not claim.disabled, "reopened quest reads newly completed objective and enables claim")
	if claim == null or claim.disabled:
		return
	var old_menu: Control = campaign._menu
	claim.pressed.emit()
	await frames()
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance + 10, "popup claim awards exactly ten Electrum")
	check(not is_instance_valid(popup) and campaign._menu != old_menu and campaign._menu.is_visible_in_tree(), "successful claim closes popup and replaces the visible campaign menu")
	var current: Dictionary = campaign.collection.quest_status()
	check(current.index == 1 and not current.ready and campaign._quest_button.text == "QUESTS"
		and campaign._quest_button.tooltip_text == current.text and not campaign._quest_reward_marker.visible,
		"refreshed menu points to the next uncompleted deck quest")
	campaign._quest_button.pressed.emit()
	await frames()
	popup = _quest_popup(campaign)
	claim = _quest_claim_button(popup) if popup != null else null
	check(claim != null and claim.disabled and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance + 10,
		"reopening next quest cannot repeat the previous reward")
	if popup != null:
		popup.confirmed.emit()
	await frames()

func _quest_popup(campaign: Node) -> StyledConfirmDialog:
	for child: Node in campaign.get_children():
		if child is StyledConfirmDialog and child.visible:
			return child
	return null

func _quest_claim_button(popup: Node) -> Button:
	for child: Node in popup.find_children("*", "Button", true, false):
		if child.text == "CLAIM REWARD":
			return child
	return null
