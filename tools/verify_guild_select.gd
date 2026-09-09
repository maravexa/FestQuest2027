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

	var s25_page: Control = selector._season_pages[true][Constants.Season.S25]
	var s26_page: Control = selector._season_pages[true][Constants.Season.S26]
	selector._switch_panel_season(true, Constants.Season.S26, false)
	_ok("S26 tab slides into the player panel", is_zero_approx(s26_page.position.x))
	_ok("S25 page slides left out of the player panel", s25_page.position.x < 0.0)

	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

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
