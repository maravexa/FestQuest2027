## probe_postgame_ui — the three post-game victory-screen behaviours reworked in 0.6.1.
##
##   1. The Spoils of War machine shows its spin count from the moment the screen opens, not only
##      once the player has pressed Spin.
##   2. Winning puts a gold marker on the Rewards tab, and looking at the tab clears it.
##   3. Reward tiles fill the column, and clicking one opens the matching preview (card detail for
##      a won card, the concept-art viewer for a collectable).
##
## Plus the three 0.6.2 fixes to the same screen:
##
##   4. The spins caption is a short token in a fixed row ABOVE the reels, so spending a spin
##      cannot resize the machine mid-spin and the reels can use the full width.
##   5. The rewards grid shows every prize at once and never scrolls, at any prize count.
##   6. A prize preview fits inside the window instead of growing to the detail panel's own
##      (screen-and-a-half tall) minimum size.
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
	_check(not pg.title_label.visible, "victory omits the redundant result word")

	# 1. The spin count is on screen BEFORE anything is pressed.
	_check(slot != null and slot.visible, "the slot machine is shown on a campaign win")
	var status: String = slot._status_label.text if slot != null and slot._status_label != null else "<none>"
	_check(status.strip_edges() != "", "spins caption is populated on arrival", "'%s'" % status)
	_check(status.contains("SPINS:"), "it names the spins remaining", "'%s'" % status)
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
	_check(pg._reward_flash.modulate.a > 0.99 and pg._reward_flash_content.modulate.a > 0.0,
		"a won core card flashes beside the reels")
	_check(pg._reward_flash_name.text == CardDatabase.get_all_cards()[0].card_name,
		"the reel-side flash names the won core card")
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
			# 0.6.2: the preview must fit the SCREEN. CardDetailCreaturePanel reports a combined
			# minimum near 512 x 2143, and handed straight to the centring container that minimum
			# propagated out to the overlay — which grew past the bottom of the window and made a
			# clicked prize look like it did nothing at all.
			var vp: Vector2 = pg.get_viewport_rect().size
			var ov: Control = pg._reward_preview as Control
			_check(ov.size.x <= vp.x + 1.0 and ov.size.y <= vp.y + 1.0,
				"the preview overlay fits inside the window",
				"overlay=%s viewport=%s" % [str(ov.size), str(vp)])
			pg._close_reward_preview()
			await get_tree().process_frame
			_check(pg._reward_preview == null, "and the preview closes again")

	await _check_rewards_never_scroll(pg)
	await _check_spin_count_updates_on_start(pg)
	await _check_machine_geometry_is_stable(pg)

	pg.queue_free()
	await get_tree().process_frame


## The caption describes spins that remain available, excluding the spin already in flight.
## Alternate providers that reject an attempt before yielding faces must still leave it unspent.
func _check_spin_count_updates_on_start(pg: PostGameController) -> void:
	pg.set_active_tab(PostGameController.TAB_SPOILS)
	await get_tree().process_frame
	var slot: SlotMachineController = pg._slot_machine
	var faces: Array = CardDatabase.get_all_cards().slice(0, 3)
	slot.custom_spin_provider = func() -> Dictionary: return {"faces": faces}
	slot._spins_remaining = 1
	slot._update_status()
	slot.spin_all()
	_check(slot.is_spinning(), "a supplied spin enters its animation")
	_check(slot._spins_remaining == 0 and slot._status_label.text == "(SPINS: 0)",
		"the in-flight spin is removed from the remaining count immediately",
		"remaining=%d caption='%s'" % [slot._spins_remaining, slot._status_label.text])
	await slot.finished

	slot.custom_spin_provider = func() -> Dictionary: return {"faces": []}
	slot._spins_remaining = 1
	slot._update_status()
	slot.spin_all()
	_check(not slot.is_spinning() and slot._spins_remaining == 1
		and slot._status_label.text == "(SPINS: 1)",
		"a rejected custom spin is restored for Retry")


## 0.6.2: the rewards grid shows EVERY prize at once — no scrolling, at any prize count. The tile
## size is solved against both axes of the grid's box, so this walks the counts a Tournament run can
## actually pay (1 spin at COMMON through 10 at Tournament, plus headroom) and checks the laid-out
## tiles never reach past the bottom of that box.
func _check_rewards_never_scroll(pg: PostGameController) -> void:
	pg.set_active_tab(PostGameController.TAB_REWARDS)
	await get_tree().process_frame
	var cards: Array = CardDatabase.get_all_cards().slice(0, 12)
	var worst: String = ""
	var thumbnailed: String = ""
	for n: int in [1, 2, 3, 5, 8, 10, 12, 20]:
		pg._reward_entries.clear()
		for i: int in n:
			pg._reward_entries.append({"kind": "card", "card": cards[i % cards.size()]})
		pg._refresh_rewards_hand()
		for _f: int in 4:
			await get_tree().process_frame
		var box: Vector2 = pg._rewards_grid_box()
		var lowest: float = 0.0
		for child: Node in pg._rewards_row.get_children():
			var tile: Control = child as Control
			lowest = maxf(lowest, tile.position.y + tile.size.y)
		if lowest > box.y + 1.0 and worst == "":
			worst = "n=%d needs %.0f px of a %.0f px box" % [n, lowest, box.y]
		# A single prize must still be a full-height tile: the first version of the two-axis fit
		# measured its box mid-relayout and drew one 54 px thumbnail in an empty column.
		if n == 1 and pg._reward_tile_size.y < box.y * 0.8:
			thumbnailed = "one prize drew a %.0f px tile in a %.0f px box" % [
				pg._reward_tile_size.y, box.y]
	_check(worst == "", "the rewards grid fits every prize without scrolling", worst)
	_check(thumbnailed == "", "and a single prize fills the column", thumbnailed)
	pg._reward_entries.clear()
	pg._refresh_rewards_hand()


## 0.6.2: spending a spin must not resize the machine. The spins caption used to sit UNDER the
## reels, where rewriting it re-reported the machine's minimum height and the host re-fitted the
## whole thing — the machine visibly resized while the player watched it spin.
func _check_machine_geometry_is_stable(pg: PostGameController) -> void:
	pg.set_active_tab(PostGameController.TAB_SPOILS)
	for _f: int in 3:
		await get_tree().process_frame
	var slot: SlotMachineController = pg._slot_machine
	if slot == null:
		_check(false, "the machine is present for the geometry check")
		return
	var size_before: Vector2 = slot.size
	var reel_before: Rect2 = (slot._reels[0]["panel"] as Control).get_global_rect()
	var moved: String = ""
	for count: int in [2, 1, 0]:
		slot._spins_remaining = count
		slot._update_status()
		for _f: int in 3:
			await get_tree().process_frame
		if slot.size != size_before or (slot._reels[0]["panel"] as Control).get_global_rect() != reel_before:
			if moved == "":
				moved = "at %d spins: %s -> %s" % [count, str(size_before), str(slot.size)]
	_check(moved == "", "the machine does not resize as spins are spent", moved)
	_check(slot._status_label.text.begins_with("(SPINS:"),
		"and the caption is the short parenthesised token", "'%s'" % slot._status_label.text)
	_check(slot._status_label.global_position.y < reel_before.position.y,
		"which sits ABOVE the reels",
		"caption y=%.0f reels y=%.0f" % [slot._status_label.global_position.y, reel_before.position.y])
	_check(absf(reel_before.size.y - pg.column_content_height() * 0.5) <= 2.0,
		"the squares use half of the Spoils tab's vertical space",
		"reel=%.0f body=%.0f" % [reel_before.size.y, pg.column_content_height()])
	var reel_group: Rect2 = reel_before.merge((slot._reels[2]["panel"] as Control).get_global_rect())
	_check(absf(reel_group.get_center().x - pg.get_viewport_rect().get_center().x) <= 2.0,
		"the three reels stay perfectly centred")
	_check(absf(pg._reward_flash.get_global_rect().end.x - pg._spoils_stage.get_global_rect().end.x) <= 2.0,
		"the latest-prize preview is anchored to the Spoils panel's right border")


func _run_defeat() -> void:
	print("\n--- campaign DEFEAT ---")
	var pg: PostGameController = await _open("defeat", true)
	_check(not pg.tab_has_marker(PostGameController.TAB_REWARDS),
		"a LOSS does not mark the Rewards tab")
	pg.queue_free()
	await get_tree().process_frame
