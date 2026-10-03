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
	_ok("S26 tab contains all nine Exotic decks", s26_keys.size() == 9)
	var s25_names: Array[String] = []
	for key: Variant in s25_keys:
		s25_names.append(String((selector._player_decks[key] as DeckDefinition).deck_name))
	_ok("Mages pillar decks use their renamed catalogue titles",
		s25_names.has("Furious Conflagration")
		and s25_names.has("Cold Spell")
		and s25_names.has("Nightspark Chaos"))
	_ok("existing saved pillar names migrate and drop their rarity prefix",
		DeckMgr._migrated_shipped_deck_name("COMMON - Elemental Storm")
			== "Furious Conflagration"
		and DeckMgr._migrated_shipped_deck_name("EXOTIC - Arcane Academy")
			== "Cold Spell"
		and DeckMgr._migrated_shipped_deck_name("ODD - Alchemical Chaos")
			== "Nightspark Chaos")
	var first_tile: Button = selector._player_buttons[s25_keys[0]] as Button
	_ok("deck tiles preserve a square four-column footprint",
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
	_ok("each side owns independently scrollable filters and decks",
		_descendants_of_type(selector, "ScrollContainer") >= 4)
	_ok("Match Rules sits left of the selection summary",
		selector._rules_btn.global_position.x < selector._player_selection_label.global_position.x)
	_ok("Start Match sits on the bottom right",
		selector._start_btn.global_position.x > selector._ai_selection_label.global_position.x)
	_ok("Match Rules uses Mods orange",
		selector._rules_btn.get_theme_color("font_color").is_equal_approx(MenuStyle.MOD_ORANGE))
	var player_picker: VBoxContainer = selector._pickers[true]
	var ai_picker: VBoxContainer = selector._pickers[false]
	player_picker._set_filter(Constants.Season.S26, -1)
	_ok("season filters are independent for each seat", player_picker._season == Constants.Season.S26 and ai_picker._season == -1)
	_ok("season filter only shows S26 entries", player_picker.filtered_entries().all(
		func(entry: Dictionary) -> bool: return Constants.Season.S26 in entry["seasons"]))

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
	_ok("deck picker offers live search instead of sort controls", picker._grid._search is LineEdit)
	var source: DeckDefinition = load("res://shared/data/decks/s26/exotic/redfang_armada/blood_frenzy.tres")
	picker._grid.set_entries([{"deck": source, "key": "sample"}])
	await get_tree().process_frame
	await get_tree().process_frame
	var tile: Button = picker._grid._deck_tiles[0]
	_ok("four-column square tiles even for a single-deck faction", absf(tile.size.x - tile.size.y) <= 1.0 and tile.get_parent().columns == 4)
	_ok("caption occupies the bottom fifth", is_equal_approx(tile.get_child(1).anchor_top, 0.8))
	picker._grid._search.text = "no-such-deck"
	picker._grid._search.text_changed.emit("no-such-deck")
	_ok("search filters immediately", picker._grid._deck_tiles.is_empty())
	picker._grid._search.text = "blood"
	picker._grid._search.text_changed.emit("blood")
	_ok("search is case-insensitive", picker._grid._deck_tiles.size() == 1)
	picker._grid._set_filter(Constants.Season.S25, -1)
	_ok("season combines with search", picker._grid._deck_tiles.is_empty())
	picker._grid._set_filter(Constants.Season.S26, Constants.GuildFaction.REDFANG_ARMADA)
	_ok("faction combines with search", picker._grid._deck_tiles.size() == 1)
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
		browser._deck_profile_btn.global_position.y + browser._deck_profile_btn.size.y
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
