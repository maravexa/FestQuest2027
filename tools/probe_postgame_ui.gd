## probe_postgame_ui — the three post-game victory-screen behaviours reworked in 0.6.1.
##
##   1. The Spoils of War machine shows its spin count from the moment the screen opens, not only
##      once the player has pressed Spin.
##   2. Winning puts a gold marker on the Rewards tab, and looking at the tab clears it.
##   3. Reward tiles fill the column, and clicking one opens the matching preview (card detail for
##      a won card, the concept-art viewer for a collectable).
##
##   godot --headless tools/probe_postgame_ui.tscn
extends Node

var _failures: int = 0
var _checks: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("PASS  %s%s" % [label, ("  — " + detail) if detail != "" else ""])
	else:
		_failures += 1
		print("FAIL  %s%s" % [label, ("  — " + detail) if detail != "" else ""])


func _ready() -> void:
	await get_tree().process_frame
	get_window().size = Vector2i(1920, 1080)
	await _run_victory()
	await _run_defeat()
	print("\n%d checks, %d failures" % [_checks, _failures])
	print("RESULT: %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures > 0 else 0)


func _stats() -> Dictionary:
	return {
		"player_damage_dealt": 40, "opponent_damage_dealt": 22, "total_turns": 18,
		"player_creatures_spawned": 9, "opponent_creatures_spawned": 8,
		"player_specials_used": 3, "opponent_specials_used": 2,
		"player_damage_by_element": {}, "opponent_damage_by_element": {},
		"enemy_slain_by_class": {}, "ally_slain_by_class": {},
		"enemy_slain_by_rarity": {}, "ally_slain_by_rarity": {},
		"elements_inflicted": {}, "elements_taken": {},
		"ally_resurrected_by_rarity": {}, "enemy_resurrected_by_rarity": {},
		"ally_resurrected_by_class": {}, "enemy_resurrected_by_class": {},
		"player_healing": 10, "player_damage_resisted": 4,
		"gear_equipped_by_subclass": {}, "dodges_self": 0, "dodges_enemy": 0,
		"stuns_self": 0, "stuns_enemy": 0, "steals_self": 0, "steals_enemy": 0,
		"gear_destroyed_self": 2, "gear_destroyed_enemy": 1,
		"player_board_timeline": [], "opponent_board_timeline": [],
	}


func _open(result: String, is_campaign: bool) -> PostGameController:
	var pg: PostGameController = PostGameController.new()
	get_tree().root.add_child(pg)
	var cards: Array = CardDatabase.get_all_cards().slice(0, 10)
	pg.show_results(result, 0, 1, 18, null, _stats(), 120, is_campaign,
		Constants.Rarity.RARE, cards, {}, 0)
	for i: int in 8:
		await get_tree().process_frame
	return pg


func _run_victory() -> void:
	print("\n--- campaign VICTORY ---")
	var pg: PostGameController = await _open("victory", true)
	var slot: SlotMachineController = pg._slot_machine

	# 1. The spin count is on screen BEFORE anything is pressed.
	_check(slot != null and slot.visible, "the slot machine is shown on a campaign win")
	var status: String = slot._status_label.text if slot != null and slot._status_label != null else "<none>"
	_check(status.strip_edges() != "", "spins caption is populated on arrival", "'%s'" % status)
	_check(status.contains("Spins remaining"), "it names the spins remaining", "'%s'" % status)
	_check(slot._status_label.visible, "and the caption is actually visible")

	# 2. The Rewards tab is marked, and clears once looked at.
	_check(pg.tab_has_marker(PostGameController.TAB_REWARDS),
		"Rewards tab carries the new-rewards marker after a win")
	_check(not pg.tab_has_marker(PostGameController.TAB_SPOILS),
		"the Spoils tab is not marked")
	pg.set_active_tab(PostGameController.TAB_REWARDS)
	await get_tree().process_frame
	_check(not pg.tab_has_marker(PostGameController.TAB_REWARDS),
		"visiting the Rewards tab clears the marker")
	pg.set_active_tab(PostGameController.TAB_SPOILS)
	await get_tree().process_frame
	_check(not pg.tab_has_marker(PostGameController.TAB_REWARDS),
		"and it stays cleared after leaving again")

	# 3. Reward tiles: sized to the column, and clickable into a preview.
	pg._on_slot_card_won(CardDatabase.get_all_cards()[0])
	await get_tree().process_frame
	await get_tree().process_frame
	var tiles: Array[Node] = pg._rewards_row.get_children()
	_check(tiles.size() >= 1, "a won card produced a reward tile", "%d tiles" % tiles.size())
	if tiles.size() >= 1:
		var tile: Control = tiles[0] as Control
		var col_w: float = pg.column_content_width()
		_check(tile.custom_minimum_size.x > 120.0,
			"the tile is sized up to fill the column, not a thumbnail",
			"tile=%.0f column=%.0f" % [tile.custom_minimum_size.x, col_w])
		_check(tile.custom_minimum_size.x <= col_w + 1.0,
			"...but never wider than the column", "tile=%.0f column=%.0f" % [tile.custom_minimum_size.x, col_w])
		_check(tile.mouse_filter != Control.MOUSE_FILTER_IGNORE, "the tile accepts input")
		_check(tile.has_signal("pressed") or tile.gui_input.get_connections().size() > 0,
			"the tile is wired to something on click")
		# The click must actually stand a preview up.
		pg._on_reward_tile_pressed(0)
		await get_tree().process_frame
		_check(pg._reward_preview != null and is_instance_valid(pg._reward_preview),
			"clicking a card tile opens a preview")
		if pg._reward_preview != null and is_instance_valid(pg._reward_preview):
			pg._close_reward_preview()
			await get_tree().process_frame
			_check(pg._reward_preview == null, "and the preview closes again")

	pg.queue_free()
	await get_tree().process_frame


func _run_defeat() -> void:
	print("\n--- campaign DEFEAT ---")
	var pg: PostGameController = await _open("defeat", true)
	_check(not pg.tab_has_marker(PostGameController.TAB_REWARDS),
		"a LOSS does not mark the Rewards tab")
	pg.queue_free()
	await get_tree().process_frame
