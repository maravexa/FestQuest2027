## Focused runtime checks for the Quickplay two-panel deck catalogue.
extends Node

var failures: int = 0

func _ready() -> void:
	var selector: GuildSelectController = load(
		"res://icons_tcg/scenes/guild_select.tscn").instantiate()
	add_child(selector)
	await get_tree().process_frame
	await get_tree().process_frame

	var s25_keys: Array = selector._player_decks.keys().filter(
		func(key: Variant) -> bool: return String(key).begins_with("s25:"))
	var s26_keys: Array = selector._player_decks.keys().filter(
		func(key: Variant) -> bool: return String(key).begins_with("s26:"))
	_ok("S25 tab contains all 18 Exotic decks", s25_keys.size() == 18)
	_ok("S26 tab contains all seven Exotic decks", s26_keys.size() == 7)
	var s25_names: Array[String] = []
	for key: Variant in s25_keys:
		s25_names.append(String((selector._player_decks[key] as DeckDefinition).deck_name))
	_ok("Mages pillar decks use their renamed catalogue titles",
		s25_names.has("EXOTIC - Furious Conflagration")
		and s25_names.has("EXOTIC - Cold Spell")
		and s25_names.has("EXOTIC - Nightspark Chaos"))
	_ok("existing saved pillar names migrate without losing their rarity prefix",
		DeckMgr._migrated_shipped_deck_name("COMMON - Elemental Storm")
			== "COMMON - Furious Conflagration"
		and DeckMgr._migrated_shipped_deck_name("EXOTIC - Arcane Academy")
			== "EXOTIC - Cold Spell"
		and DeckMgr._migrated_shipped_deck_name("ODD - Alchemical Chaos")
			== "ODD - Nightspark Chaos")
	var first_tile: Button = selector._player_buttons[s25_keys[0]] as Button
	_ok("deck tiles preserve a square three-column footprint",
		absf(first_tile.size.x - first_tile.size.y) <= 1.0)
	for guild: int in range(6):
		var count: int = 0
		for key: Variant in s25_keys:
			if int(selector._player_guilds.get(key, -1)) == guild:
				count += 1
		_ok("S25 faction %d occupies one three-deck row" % guild, count == 3)
	_ok("custom deck dropdown was removed", _descendants_of_type(selector, "OptionButton") == 0)
	_ok("Random appears once per panel after the S25 core decks",
		selector._player_buttons.keys().filter(
			func(key: Variant) -> bool: return selector._is_random_key(String(key))).size() == 1)
	_ok("each side owns an independently scrollable page per season",
		_descendants_of_type(selector, "ScrollContainer") >= 4)
	_ok("Match Rules sits left of the selection summary",
		selector._rules_btn.global_position.x < selector._player_selection_label.global_position.x)
	_ok("Start Match sits on the bottom right",
		selector._start_btn.global_position.x > selector._ai_selection_label.global_position.x)
	_ok("Match Rules uses Mods orange",
		selector._rules_btn.get_theme_color("font_color").is_equal_approx(MenuStyle.MOD_ORANGE))
	var player_s25: Button = selector._season_tabs[true][Constants.Season.S25]
	var player_s26: Button = selector._season_tabs[true][Constants.Season.S26]
	_ok("season tabs divide the panel width evenly", absf(player_s25.size.x - player_s26.size.x) <= 1.0)
	_ok("active season tab uses standard gold text",
		player_s25.get_theme_color("font_color").is_equal_approx(MenuStyle.ACTIVE_TAB_GOLD))
	_ok("bottom-bar deck summaries use subtitle-sized text",
		selector._player_selection_label.get_theme_font_size("font_size") >= 20)

	var s25_page: Control = selector._season_pages[true][Constants.Season.S25]
	var s26_page: Control = selector._season_pages[true][Constants.Season.S26]
	selector._switch_panel_season(true, Constants.Season.S26, false)
	_ok("S26 tab slides into the player panel", is_zero_approx(s26_page.position.x))
	_ok("S25 page slides left out of the player panel", s25_page.position.x < 0.0)
	_ok("new active season tab uses standard gold text",
		player_s26.get_theme_color("font_color").is_equal_approx(MenuStyle.ACTIVE_TAB_GOLD))

	await _check_saved_deck_picker()
	await _check_multiplayer_loadout()

	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _check_saved_deck_picker() -> void:
	var host := Control.new()
	host.size = Vector2(1280, 720)
	add_child(host)
	var picker := SavedDeckPickerPopup.new()
	host.add_child(picker)
	await get_tree().process_frame
	await get_tree().process_frame
	_ok("deck picker fills at least 80% of a 1280x720 screen",
		picker._panel.size.x >= 1024.0 and picker._panel.size.y >= 576.0)
	_ok("deck picker offers alphabetical and faction sort buttons",
		picker._sort_buttons.size() == 2
		and picker._sort_buttons[0].text == "A–Z"
		and picker._sort_buttons[1].text == "FACTION")
	_ok("expanded popup grows its deck squares with the grid",
		picker._deck_tiles.is_empty() or picker._deck_tiles[0].custom_minimum_size.x > 200.0)
	picker._sort_buttons[1].pressed.emit()
	await get_tree().process_frame
	_ok("faction sort becomes visibly active",
		picker._sort_buttons[1].get_theme_color("font_color").is_equal_approx(
			MenuStyle.ACTIVE_TAB_GOLD))
	var faction_ordered: bool = true
	var previous_faction: int = -1
	for deck: DeckDefinition in picker._decks:
		var faction: int = MultiplayerSession.deck_guild_of(deck)
		if faction < previous_faction:
			faction_ordered = false
		previous_faction = faction
	_ok("faction sort groups decks in faction order", faction_ordered)
	host.queue_free()
	await get_tree().process_frame


func _check_multiplayer_loadout() -> void:
	var browser: MultiplayerBrowserController = load(
		"res://icons_tcg/scenes/multiplayer_browser.tscn").instantiate()
	add_child(browser)
	await get_tree().process_frame
	await get_tree().process_frame
	var frame: Control = browser._deck_profile_btn.get_parent() as Control
	_ok("multiplayer deck square fills its control-column width",
		absf(browser._deck_profile_btn.size.x - frame.size.x) <= 1.0)
	_ok("multiplayer deck square clears the bottom edge",
		browser._deck_profile_label.global_position.y + browser._deck_profile_label.size.y
			+ 15.0 <= browser.global_position.y + browser.size.y)
	browser.queue_free()
	await get_tree().process_frame

func _ok(label: String, condition: bool) -> void:
	print(("  ok   " if condition else "  FAIL ") + label)
	if not condition:
		failures += 1

func _descendants_of_type(root: Node, class_name_string: String) -> int:
	var count: int = 0
	for child: Node in root.get_children():
		if child.is_class(class_name_string):
			count += 1
		count += _descendants_of_type(child, class_name_string)
	return count
