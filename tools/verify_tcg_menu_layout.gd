## Exercises the production deck selectors and LAN metadata layout with disposable profiles.
extends Node

var failures: int = 0

func check(condition: bool, label: String) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func frames(count: int = 8) -> void:
	for frame: int in count:
		await get_tree().process_frame

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(isolated):
		push_error("Menu layout checks require an isolated profile root")
		get_tree().quit(2)
		return
	await frames()
	get_node("/root/ProfileMgr").create_profile("Layout fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	add_child(viewport)
	var selector: GuildSelectController = load("res://icons_tcg/scenes/guild_select.tscn").instantiate()
	viewport.add_child(selector)
	for dimensions: Vector2i in [Vector2i(1920, 1080), Vector2i(960, 540), Vector2i(1920, 1080)]:
		viewport.size = dimensions
		await frames()
		for seat: bool in [true, false]:
			var picker: VBoxContainer = selector._pickers[seat]
			check(picker._scroll.size.y >= picker.size.y * 0.55, "deck grid dominates closed-filter picker at %s" % dimensions)
			check(not picker._filter_scroll.visible, "filters initially collapsed")
			check(viewport.get_visible_rect().encloses(picker.get_global_rect()), "picker fits viewport at %s" % dimensions)
			var buttons: Dictionary = selector._player_buttons if seat else selector._ai_buttons
			var random_button: Button = buttons[selector._random_key(Constants.Season.S25)]
			check(random_button.size.y <= 48 and random_button.get_parent() == picker.footer, "Random is a compact footer action")
			var tile: Button = picker._deck_tiles[0]
			check(absf(tile.size.x - tile.size.y) <= 1.0 and tile.get_parent().columns in [2, 3, 4], "art tiles remain square on responsive tracks")
			var caption: Label = tile.get_child(1).get_child(0)
			check(tile.get_child(1).size.y >= caption.get_combined_minimum_size().y, "small tiles reserve a complete caption line")
	var picker: VBoxContainer = selector._pickers[true]
	picker._filter_toggle.pressed.emit()
	await frames()
	check(picker._filters_expanded and picker._filter_scroll.visible, "filter disclosure opens real controls")
	var faction_button: Button = null
	for button: Button in picker._buttons:
		if int(button.get_meta("guild")) == Constants.GuildFaction.TRASHFIGHTERS:
			faction_button = button
			break
	check(faction_button != null, "full-name faction control remains available")
	if faction_button != null:
		faction_button.pressed.emit()
		check(picker.filtered_entries().all(func(entry: Dictionary) -> bool: return entry.guild == Constants.GuildFaction.TRASHFIGHTERS), "faction action filters actual deck entries")
	picker._filter_toggle.pressed.emit()
	check(not picker._filter_scroll.visible and picker._filter_toggle.text.contains("Trashfighters"), "collapsed filter summary preserves active faction")
	picker._set_filter(-1, -1)
	picker._search.text = "not a real deck name"
	picker._search.text_changed.emit(picker._search.text)
	check(picker._deck_tiles.is_empty(), "search still filters the catalogue")
	picker._search.text = ""
	picker._search.text_changed.emit("")
	var tile: Button = picker._deck_tiles[0]
	tile.pressed.emit()
	check(selector._player_selection == str(tile.get_meta("entry").key), "tile action selects original key")
	selector._player_buttons[selector._random_key(Constants.Season.S25)].pressed.emit()
	check(selector._is_random_key(selector._player_selection) and selector._resolve_selection(selector._player_selection, true, null) != null, "Random selects and resolves a real deck")
	selector.queue_free()
	await frames()
	var deck: DeckDefinition = load("res://shared/data/decks/s25_starter_decks/trashfighters.tres").duplicate(true)
	deck.card_ids.resize(8)
	var popup := SavedDeckPickerPopup.new()
	popup.entries_provider = func() -> Array: return [{"deck": deck, "key": "custom-eight", "label": "Eight-card roster"}]
	viewport.add_child(popup)
	viewport.size = Vector2i(960, 540)
	await frames()
	check(viewport.get_visible_rect().encloses(popup._panel.get_global_rect()), "saved deck modal fits narrow canvas")
	check(popup._grid._deck_tiles.size() == 1 and popup._grid._deck_tiles[0].get_meta("entry").deck == deck, "provider-supplied eight-card roster remains selectable")
	popup.queue_free()
	await frames()
	var browser: MultiplayerBrowserController = load("res://icons_tcg/scenes/multiplayer_browser.tscn").instantiate()
	viewport.add_child(browser)
	await frames()
	check(browser._client_identity.size.x > 300 and browser._client_identity.get_line_count() <= 2, "client version/platform receives readable width")
	check(viewport.get_visible_rect().encloses(browser._client_identity.get_global_rect()), "client metadata stays in viewport")
	check(browser._client_identity.text.contains(Constants.BUILD_VERSION), "client identity preserves actual build")
	browser.queue_free()
	await frames()
	var lobby: MultiplayerLobbyController = load("res://icons_tcg/scenes/multiplayer_lobby.tscn").instantiate()
	viewport.add_child(lobby)
	var identity := {"name": "Cross-platform participant", "role": MultiplayerSession.Role.PLAYER, "ready": true,
		"build_version": Constants.BUILD_VERSION, "build_os": "Windows", "build_arch": "x86_64"}
	lobby._on_lobby_changed([identity])
	await frames()
	var label := lobby._roster_box.get_child(0).get_node("BuildIdentity") as Label
	check(label.text.contains(Constants.BUILD_VERSION) and label.text.contains("Windows") and label.text.contains("amd64"), "roster identity preserves version OS and binary architecture")
	check(label.size.x > 300 and label.get_line_count() <= 2, "roster identity uses a readable full row")
	check(viewport.get_visible_rect().encloses(label.get_global_rect()), "roster identity stays in viewport")
	lobby.queue_free()
	await frames()
	viewport.queue_free()
	await frames()
	print("TCG MENU LAYOUT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
