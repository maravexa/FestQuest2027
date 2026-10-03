## Private reveal uses authoritative knowledge and the real seat-filtered snapshot builder.
extends Node

var failures: int = 0


func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1


func _ready() -> void:
	var root: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		get_tree().quit(1)
		return
	var definitions: Array[CardDefinition] = CardDatabase.get_all_cards()
	var board := TCGBoardState.new()
	var a: TCGCardInstance = TCGCardInstance.create_from_definition(definitions[0], true)
	var b: TCGCardInstance = TCGCardInstance.create_from_definition(definitions[1], false)
	var next_b: TCGCardInstance = TCGCardInstance.create_from_definition(definitions[2], false)
	board.player_deck.assign([a])
	board.opponent_deck.assign([next_b, b])
	check("no implicit access to either deck", board.get_revealed_enemy_deck_top(true) == null and board.get_revealed_enemy_deck_top(false) == null)
	check("reveal observes actual next draw without moving it", board.reveal_enemy_deck_top(true) == b and board.opponent_deck.size() == 2 and board.opponent_hand.is_empty())
	var manager := TCGMatchManager.new()
	manager.rules = TCGMatchRules.standard()
	manager.board_state = board
	var battle := CardBattleController.new()
	battle.match_manager = manager
	var view := MultiplayerBattleViewController.new()
	view.tournament_match = true
	view._seat_a_peer = 11
	view._seat_b_peer = 22
	view._host_battle = battle
	var seat_a: Dictionary = view._build_snapshot_for_peer(11)
	var seat_b: Dictionary = view._build_snapshot_for_peer(22)
	var spectator: Dictionary = view._build_snapshot_for_peer(33)
	check("only owner receives enemy top card", seat_a.you.revealed_enemy_top != null and seat_a.them.revealed_enemy_top == null and seat_b.you.revealed_enemy_top == null and seat_b.them.revealed_enemy_top == null)
	check("spectator receives no private reveal", spectator.you.revealed_enemy_top == null and spectator.them.revealed_enemy_top == null)
	check("no hidden hand cards leak with reveal", seat_a.them.hand.is_empty() and spectator.you.hand.is_empty() and spectator.them.hand.is_empty())
	var display := TCGBoardState.new()
	display.apply_display_side(true, seat_a.you)
	display.apply_display_side(false, seat_a.them)
	check("viewer reconstructs only disclosed identity", display.get_revealed_enemy_deck_top(true).definition.id == b.definition.id and display.opponent_deck.back() == null)
	board.reveal_enemy_deck_top(false)
	seat_b = view._build_snapshot_for_peer(22)
	display.apply_display_side(true, seat_b.you)
	display.apply_display_side(false, seat_b.them)
	check("mirrored seat receives its own reveal", display.get_revealed_enemy_deck_top(true).definition.id == a.definition.id and seat_b.them.revealed_enemy_top == null)
	var old_side: Dictionary = seat_b.you.duplicate()
	old_side.erase("revealed_enemy_top")
	display.apply_display_side(true, old_side)
	check("old snapshots clear stale private knowledge", display.get_revealed_enemy_deck_top(true) == null)
	var drawn: Dictionary = board.draw_cards(false, 1)
	check("draw consumes revealed card and clears knowledge", drawn.cards_drawn[0] == b and board.get_revealed_enemy_deck_top(true) == null)
	check("subsequent top is not automatically revealed", board.opponent_deck.back() == next_b and view._build_snapshot_for_peer(11).you.revealed_enemy_top == null)
	board.reveal_enemy_deck_top(true)
	board.shuffle_cards(board.opponent_deck)
	check("shuffle clears knowledge even for one card", board.get_revealed_enemy_deck_top(true) == null)
	board.opponent_deck.clear()
	check("empty deck reveal is harmless", board.reveal_enemy_deck_top(true) == null)
	var square := DeckSquare.new()
	add_child(square)
	square.size = Vector2(50, 90)
	square.update_revealed_card(a)
	await get_tree().process_frame
	check("revealed deck indicator is visible", square._deck_label.text == "SEEN" and square.tooltip_text.contains(a.definition.card_name))
	check("revealed indicator preserves a 50px deck footprint", square.get_combined_minimum_size().x <= 50.0 and square.size.x == 50.0)
	square.update_revealed_card(null)
	check("cleared reveal removes indicator and identity", square._deck_label.text == "DECK" and square.tooltip_text.is_empty())
	square.free()
	await _check_revealed_inspection(board, manager, b)
	view.free()
	battle.match_manager = null
	battle.free()
	manager.free()
	print("TCG PRIVATE REVEAL: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)


func _find_button(node: Node, label: String) -> Button:
	if node is Button and node.text == label:
		return node
	for child: Node in node.get_children():
		var found := _find_button(child, label)
		if found != null:
			return found
	return null


func _find_detail(node: Node) -> CardDetailCreaturePanel:
	if node is CardDetailCreaturePanel:
		return node
	for child: Node in node.get_children():
		var found := _find_detail(child)
		if found != null:
			return found
	return null


func _check_revealed_inspection(board: TCGBoardState, manager: TCGMatchManager, card: TCGCardInstance) -> void:
	var ui := load("res://icons_tcg/scenes/card_battle.tscn").instantiate() as CardBattleController
	add_child(ui)
	ui.match_manager = manager
	ui._game_board.board_state = board
	board.opponent_deck.assign([card])
	board.reveal_enemy_deck_top(true)
	ui._info_popups.open_deck_panel(false)
	var inspect := _find_button(ui._info_popups._body, "Inspect Revealed Card")
	check("earned reveal offers an inspect action", inspect != null)
	if inspect != null:
		inspect.pressed.emit()
		await get_tree().process_frame
		check("revealed-card inspection keeps battle actions modal", ui._info_popups.is_open() and ui._is_popup_open())
		# Touch releases and crossing a board square produce these ordinary hover exits.
		ui._hover.on_slot_hover_exited()
		ui._on_hand_hover_exited()
		var detail := _find_detail(ui._info_popups._body)
		check("hover exit preserves explicit revealed-card details", detail != null and detail.is_visible_in_tree() and detail._card_name_label.text.contains(card.definition.card_name))
		ui._info_popups.close()
		check("closing inspection dismisses its details", not ui._info_popups.is_open() and (detail == null or not detail.is_visible_in_tree()))
		ui._info_popups.open_deck_panel(false)
		inspect = _find_button(ui._info_popups._body, "Inspect Revealed Card")
		board.draw_cards(false, 1)
		if inspect != null:
			inspect.pressed.emit()
		check("inspection rechecks knowledge after the top card is drawn", _find_detail(ui._info_popups._body) == null and _find_button(ui._info_popups._body, "Inspect Revealed Card") == null)
	ui.match_manager = null
	ui.queue_free()
	await get_tree().process_frame
