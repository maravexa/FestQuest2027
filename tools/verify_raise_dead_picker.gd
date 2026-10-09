extends Node

class MenuProbe extends Control:
	var offered: Array[CardDefinition] = []
	func open_for_graveyard(defs: Array[CardDefinition], _source: bool) -> void:
		offered = defs.duplicate()
	func close() -> void:
		hide()

class BoardProbe extends GameBoardController:
	var graves: Array[bool] = []
	func highlight_graveyard(side: bool, _kind: String) -> void:
		graves.append(side)
	func highlight_valid_targets(_cards: Array[TCGCardInstance], _kind: String) -> void:
		pass
	func highlight_identity(_side: bool, _kind: String) -> void:
		pass
	func clear_all_highlights() -> void:
		pass

var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func card(id: StringName, side: bool, net_id: int) -> TCGCardInstance:
	var result := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
	result.net_id = net_id
	return result

func _ready() -> void:
	for viewer: bool in [false, true]:
		var battle := CardBattleController.new()
		battle.is_viewer = viewer
		battle._viewer = BattleViewerController.new(battle)
		battle._v_spawn_points = 9
		battle._v_attacker_inst = 10
		var board := TCGBoardState.new()
		var manager := TCGMatchManager.new()
		manager.board_state = board
		manager.active_spawn_points = 9
		if not viewer:
			battle.match_manager = manager
		var display := BoardProbe.new()
		display.board_state = board
		battle._game_board = display
		var icon := card(&"il_empress_rachel", false, 20)
		var minion := card(&"il_legion_recruit", false, 21)
		board.opponent_graveyard.append_array([icon, minion])
		var menus := GraveyardMenusController.new(battle)
		var menu := MenuProbe.new()
		menus._conjure_menu = menu
		menus._conjure_bg_catcher = ColorRect.new()
		menus._open_conjure_select_menu(false)
		check(menu.offered.has(icon.definition) and menu.offered.has(minion.definition),
			"local/viewer %s offers both Icons and Minions" % viewer)
		for index: int in board.player_front_row.size():
			board.player_front_row[index] = card(&"il_legion_recruit", true, 30 + index)
		menus._open_conjure_select_menu(false)
		check(menu.offered == [icon.definition], "full front row still offers eligible Icon")
		manager.active_spawn_points = 0
		battle._v_spawn_points = 0
		menus._open_conjure_select_menu(false)
		check(menu.offered.is_empty(), "unaffordable Icon is not offered")
		manager.active_spawn_points = 9
		battle._v_spawn_points = 9
		menus._open_conjure_select_menu(false)
		check(menus._find_graveyard_creature_instance(false, icon.definition) == icon,
			"Icon choice resolves exact live graveyard identity")
		if viewer:
			var attacker := card(&"mg_conjurer_michael", true, 10)
			attacker.creature_state = Constants.CreatureState.AWAKE
			attacker.prepare_for_combat()
			board.player_back_row[0] = attacker
			battle._viewer.highlight_attacker_selection(attacker)
			check(display.graves == [false], "empty own graveyard does not suppress opposing Icon highlight")
			var replacement := card(&"il_empress_rachel", false, 99)
			board.opponent_graveyard.erase(icon)
			board.opponent_graveyard.append(replacement)
			check(menus._find_graveyard_creature_instance(false, icon.definition) == null,
				"replacement of same definition cannot retarget staged Icon")
		for index: int in board.player_back_row.size():
			board.player_back_row[index] = card(&"il_empress_rachel", true, 60 + index)
		menus._open_conjure_select_menu(false)
		check(menu.offered.is_empty(), "full class rows offer no unplaceable creature")
		menus._conjure_bg_catcher.free()
		menu.free()
		display.free()
		battle.free()
		manager.free()
	print("RAISE DEAD PICKER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
