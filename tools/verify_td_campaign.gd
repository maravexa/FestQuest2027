## Production TD bounty board, shared TCG portrait/style, progression and responsive input.
extends Control

const Campaign = preload("res://icons_td/scripts/ui/td_campaign_controller.gd")
const TCGCampaign = preload("res://icons_tcg/scripts/campaign_main_controller.gd")
const BountyVisuals = preload("res://shared/ui/bounty_poster_visuals.gd")
var failures: int = 0
var chosen: Array[StringName] = []

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func frames() -> void:
	for frame: int in range(12):
		await get_tree().process_frame

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	await frames()
	ProfileMgr.create_profile("TD bounty fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	await _tcg_contract()
	await _td_contract()
	await _quickplay_contract()
	print("TD CAMPAIGN: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _tcg_contract() -> void:
	var campaign: Control = load("res://icons_tcg/scenes/campaign_main.tscn").instantiate()
	add_child(campaign)
	await frames()
	var row: Control = campaign._active_poster_row()
	check("TCG keeps five bounty tiers after extraction", row.get_child_count() == 5)
	for poster: Button in row.get_children():
		check("TCG uses shared registered card portrait", _portrait(poster) != null and _portrait(poster).find_child("CardArt", true, false) is TextureRect)
	await capture("tcg-bounty-1920")
	campaign.queue_free()
	await frames()

func _td_contract() -> void:
	var host := Control.new()
	host.size = Vector2(1920, 1080)
	add_child(host)
	var campaign: Control = load("res://icons_td/scenes/td_campaign.tscn").instantiate()
	host.add_child(campaign)
	campaign.level_selected.connect(func(id: StringName) -> void: chosen.append(id))
	await frames()
	check("exact five built-in IDs retain their order", _level_ids(campaign) == IconsTDSaveManager.BUILT_IN_IDS)
	check("fresh profile unlocks first bounty only", _enabled_count(campaign) == 1 and not campaign._poster_row.get_child(0).disabled)
	check("desktop board presents all five posters in one row", campaign._poster_row.columns == 5)
	check("Campaign uses profile-bar Deck without a duplicate selector", campaign.find_child("ActiveDeckSelector", true, false) == null and campaign._profile_bar != null)
	var ids: Array[StringName] = TDRosterPolicy.starter_ids()
	check("named Campaign deck saves", IconsTDSaveManager.save_named_deck("Bounty squad", ids, ids[0]))
	await frames()
	check("Campaign profile-bar loadout reflects named deck", IconsTDSaveManager.get_deck() == ids)
	for poster: Button in campaign._poster_row.get_children():
		var id := StringName(str(poster.name).trim_prefix("Level_"))
		var level: TDMapDef = campaign.get_bounty(id)
		var card: CardDefinition = CardDatabase.get_card(poster.get_meta("portrait_card_id"))
		var portrait: Control = _portrait(poster)
		check("bounty portrait represents the actual enemy guild: " + str(id), card != null and card.card_class == Constants.CardClass.ICON and card.season == Constants.Season.S25 and card.faction == level.creep_faction)
		check("shared portrait renders card art: " + str(id), portrait != null and portrait.find_child("CardArt", true, false) is TextureRect)
		check("portrait stays inside poster: " + str(id), poster.get_global_rect().encloses(portrait.get_global_rect()))
		check("locked poster preserves TCG bounty tier border: " + str(id), (poster.get_theme_stylebox("disabled" if poster.disabled else "normal") as StyleBoxFlat).border_color == (BountyVisuals.TOURNAMENT_COLOR if level.endless else BountyVisuals.RARITY_COLORS[level.tier]))
		check("only locked bounty has disabled focus and lock band: " + str(id), (poster.focus_mode == Control.FOCUS_NONE) == poster.disabled and (poster.get_node_or_null("LockBand") != null) == poster.disabled)
	await capture("td-bounty-1920")
	var first: Button = campaign._poster_row.get_child(0)
	first.grab_focus()
	await _accept()
	check("Enter starts the focused level with its original ID", chosen == [IconsTDSaveManager.CAMPAIGN_IDS[0]])
	var session := TDRunSession.new()
	session.begin(IconsTDSaveManager.CAMPAIGN_IDS[0], "campaign")
	check("qualified test clear commits", session.settle(true, 3, {}).saved)
	await frames()
	check("first clear saves stars but leaves Odd locked until five wins", _enabled_count(campaign) == 1)
	for _n: int in 4:
		var replay := TDRunSession.new()
		replay.begin(IconsTDSaveManager.CAMPAIGN_IDS[0], "campaign")
		replay.settle(true, 3, {})
	await frames()
	check("fifth qualified clear unlocks Odd", _enabled_count(campaign) == 2)
	first = campaign._poster_row.get_child(0)
	check("earned stars appear on refreshed poster", first.find_child("Stars", true, false).get_meta("earned_stars") == 3)
	check("focused level survives progress refresh", first.has_focus())
	IconsTDSaveManager.record_clear(IconsTDSaveManager.CAMPAIGN_IDS[1], 3)
	var quick := TDRunSession.new()
	quick.begin(IconsTDSaveManager.CAMPAIGN_IDS[1], "quickplay")
	quick.settle(true, 3, {})
	await frames()
	check("legacy and Quick Play clears do not unlock next bounty", _enabled_count(campaign) == 2)
	for index: int in range(1, 4):
		for _n: int in [5, 10, 15, 25][index]:
			var clear := TDRunSession.new()
			clear.begin(IconsTDSaveManager.CAMPAIGN_IDS[index], "campaign")
			clear.settle(true, 3, {})
	await frames()
	for dimensions: Vector2 in [Vector2(960, 720), Vector2(560, 720)]:
		host.size = dimensions
		await frames()
		check("narrow board wraps and scrolls at %d" % int(dimensions.x), campaign._poster_row.columns < 5 and campaign._scroll.get_v_scroll_bar().visible)
		print("LAYOUT ", dimensions.x, " campaign=", campaign.size, " row=", campaign._poster_row.size, " scroll=", campaign._scroll.size)
		check("narrow board fits viewport width at %d" % int(dimensions.x), campaign.size.x <= dimensions.x and campaign._poster_row.size.x <= campaign._scroll.size.x)
		campaign._poster_row.get_child(0).grab_focus()
		campaign._scroll.scroll_vertical = 0
		await frames()
		await capture("td-bounty-" + str(int(dimensions.x)), dimensions)
		var last: Button = campaign._poster_row.get_child(4)
		last.grab_focus()
		await frames()
		check("keyboard focus scrolls to final bounty at %d" % int(dimensions.x), campaign._scroll.scroll_vertical > 0 and campaign._scroll.get_global_rect().intersects(last.get_global_rect()))
		await capture("td-bounty-" + str(int(dimensions.x)) + "-focused", dimensions)
	ProfileMgr.create_profile("TD bounty other profile", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var previous_choices: int = chosen.size()
	campaign._select_level(IconsTDSaveManager.ENDLESS_ID)
	check("stale unlocked button cannot launch after profile switch", chosen.size() == previous_choices)
	await frames()
	check("open board refreshes locks and stars for a new profile", _enabled_count(campaign) == 1 and campaign._poster_row.get_child(0).find_child("Stars", true, false).get_meta("earned_stars") == 0)
	check("new profile drops previous named deck", IconsTDSaveManager.get_deck().is_empty())
	host.queue_free()
	await frames()

func _enabled_count(campaign: Control) -> int:
	var count: int = 0
	for poster: Button in campaign._poster_row.get_children():
		if not poster.disabled:
			count += 1
	return count

func _level_ids(campaign: Control) -> Array[StringName]:
	var ids: Array[StringName] = []
	for poster: Node in campaign._poster_row.get_children():
		ids.append(StringName(str(poster.name).trim_prefix("Level_")))
	return ids

func _portrait(poster: Button) -> Control:
	return poster.find_child("BountyPortrait", true, false) as Control

func _accept() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().process_frame
	key = InputEventKey.new()
	key.keycode = KEY_ENTER
	Input.parse_input_event(key)
	await get_tree().process_frame

func capture(label: String, crop: Vector2 = Vector2.ZERO) -> void:
	var output: String = OS.get_environment("TD_BOUNTY_CAPTURE_DIR")
	if output.is_empty():
		return
	await RenderingServer.frame_post_draw
	var screenshot: Image = get_viewport().get_texture().get_image()
	if crop != Vector2.ZERO:
		screenshot = screenshot.get_region(Rect2i(Vector2i.ZERO, Vector2i(crop)))
	check("capture " + label, screenshot.save_png(output.path_join(label + ".png")) == OK)

func _quickplay_contract() -> void:
	var host := Control.new()
	host.size = Vector2(1920, 1080)
	add_child(host)
	var quick: TDLevelSelectController = load("res://icons_td/scenes/td_level_select.tscn").instantiate()
	host.add_child(quick)
	var selections: Array[StringName] = []
	quick.level_selected.connect(func(id: StringName) -> void: selections.append(id))
	await frames()
	check("Quick Play uses profile-bar Deck without duplicate selector", quick._profile_bar != null and quick.find_child("ActiveDeckSelector", true, false) == null)
	for card: Button in quick._list.get_children():
		var thumbnail: Control = card.find_child("MapThumbnail", true, false)
		var portraits: Control = card.find_child("EnemyIcons", true, false)
		check("map action has thumbnail and possible enemy Icon portraits", thumbnail != null and thumbnail.map == card.map and portraits != null and portraits.get_child_count() > 0)
		for portrait: TextureRect in portraits.get_children():
			var enemy: CardDefinition = CardDatabase.get_card(portrait.get_meta("card_id"))
			check("preview portraits match production enemy guild", enemy.card_class == Constants.CardClass.ICON and enemy.faction == card.map.creep_faction and portrait.texture != null)
	for dimensions: Vector2 in [Vector2(1920, 1080), Vector2(960, 720), Vector2(560, 720)]:
		host.size = dimensions
		await frames()
		var first: Button = quick._list.get_child(0)
		check("large map actions fit width at %d" % int(dimensions.x), first.size.y >= 210 and first.size.x <= dimensions.x - 48 and first.get_global_rect().encloses(first.find_child("MapThumbnail", true, false).get_global_rect()))
		check("map details fit their action at %d" % int(dimensions.x), first.get_global_rect().encloses(first.find_child("EnemyIcons", true, false).get_global_rect()))
		await capture("td-quickplay-" + str(int(dimensions.x)), dimensions)
	var first: Button = quick._list.get_child(0)
	var art: Control = first.find_child("EnemyIcons", true, false).get_child(0)
	var motion := InputEventMouseMotion.new()
	motion.position = art.get_global_rect().get_center()
	get_viewport().push_input(motion, true)
	await frames()
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = art.get_global_rect().get_center()
		click.global_position = click.position
		click.pressed = pressed
		get_viewport().push_input(click, true)
		await frames()
	check("clicking an enemy portrait launches its map", selections == [IconsTDSaveManager.CAMPAIGN_IDS[0]])
	var last: Button = quick._list.get_child(quick._list.get_child_count() - 1)
	last.grab_focus()
	await frames()
	check("Quick Play follows keyboard focus to last map", (quick._list.get_parent() as ScrollContainer).scroll_vertical > 0)
	await _accept()
	check("keyboard launches Endless from Quick Play", selections.size() == 2 and selections[-1] == IconsTDSaveManager.ENDLESS_ID)
	host.queue_free()
	await frames()
