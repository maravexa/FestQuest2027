extends Node

class SpyManager extends TCGMatchManager:
	var calls: Array[Dictionary] = []
	func apply_remote_launcher(side: bool, attacker: TCGCardInstance,
			stance: Constants.Stance, sacrifice: TCGCardInstance, target: TCGCardInstance) -> bool:
		calls.append({"type": "launcher", "side": side, "attacker": attacker,
			"stance": stance, "sacrifice": sacrifice, "target": target})
		return true
	func apply_remote_empower_icon(side: bool, attacker: TCGCardInstance,
			stance: Constants.Stance, target: TCGCardInstance) -> bool:
		calls.append({"type": "empower_icon", "side": side, "attacker": attacker,
			"stance": stance, "target": target})
		return true
	func apply_remote_special(hand_index: int, target: TCGCardInstance, aux: Variant = null) -> bool:
		calls.append({"type": "special", "hand_index": hand_index, "target": target, "aux": aux})
		return true

class BoardProbe extends GameBoardController:
	func _ready() -> void:
		pass
	func clear_all_highlights() -> void:
		pass
	func highlight_valid_targets(_targets: Array[TCGCardInstance], _kind: String) -> void:
		pass
	func highlight_invalid_targets(_targets: Array[TCGCardInstance]) -> void:
		pass
	func highlight_graveyard(_side: bool, _kind: String) -> void:
		pass
	func highlight_identity(_side: bool, _kind: String) -> void:
		pass

class LogProbe extends CombatLogController:
	func _ready() -> void:
		pass
	func add_event(_text: String, _kind: String = "normal", _action: String = "",
			_card_references: Array = []) -> void:
		pass

class HandProbe extends HandAreaController:
	func _ready() -> void:
		pass
	func deselect_all() -> void:
		pass

var failures := 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func instance(id: StringName, net_id: int, side: bool, card_class: Constants.CardClass = Constants.CardClass.MINION) -> TCGCardInstance:
	var def := CardDefinition.new()
	def.id = id
	def.card_name = String(id)
	def.card_class = card_class
	var out := TCGCardInstance.create_from_definition(def, side)
	out.net_id = net_id
	return out

func fixture() -> Dictionary:
	var mm := SpyManager.new()
	mm.board_state = TCGBoardState.new()
	var battle := CardBattleController.new()
	battle.match_manager = mm
	var dispatch := MultiplayerBattleViewController.new()
	dispatch.tournament_match = true
	dispatch._seat_a_peer = 11
	dispatch._seat_b_peer = 22
	dispatch._host_battle = battle
	return {"mm": mm, "battle": battle, "dispatch": dispatch}

func cleanup(f: Dictionary) -> void:
	(f.mm as TCGMatchManager).free()
	(f.battle as CardBattleController).free()
	(f.dispatch as MultiplayerBattleViewController).free()

func production_regrowth_fixture(side: bool) -> Dictionary:
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	mm.stats = TCGMatchStats.new()
	mm.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	mm.current_phase = Constants.TurnPhase.PLAY
	mm.awaiting_remote_play = true
	mm.remote_player_one = true
	mm.remote_opponent = true
	mm.is_player_turn = side
	mm.active_spawn_points = 99
	var special := TCGCardInstance.create_from_definition(
		CardDatabase.get_card(&"tf_special_regrowth"), side)
	var corpse := TCGCardInstance.create_from_definition(
		CardDatabase.get_card(&"il_legion_recruit"), side)
	special.net_id = 701
	corpse.net_id = 702
	mm.board_state.get_hand(side).append(special)
	mm.board_state.get_graveyard(side).append(corpse)
	var battle := CardBattleController.new()
	battle.match_manager = mm
	var dispatch := MultiplayerBattleViewController.new()
	dispatch.tournament_match = true
	dispatch._seat_a_peer = 11
	dispatch._seat_b_peer = 22
	dispatch._host_battle = battle
	dispatch._net_by_id = {701: special, 702: corpse}
	return {"mm": mm, "battle": battle, "dispatch": dispatch, "special": special, "corpse": corpse}

func _ready() -> void:
	for side: bool in [true, false]:
		var sent: Array[Dictionary] = []
		var guest := CardBattleController.new()
		guest.is_viewer = true
		guest._v_stance = Constants.Stance.DEFENSE
		guest.viewer_action_submitter = func(action: Dictionary) -> void: sent.append(action)
		guest._viewer = BattleViewerController.new(guest)
		guest._viewer.submit_launcher(101, 202, 303)
		guest._viewer.submit_empower_icon(101, 404)
		check("guest specialized submitter uses stable IDs for seat %s" % side,
			sent.size() == 2 and sent[0].attacker_inst == 101 and sent[0].sacrifice_inst == 202 \
			and sent[0].target_inst == 303 and sent[1].type == "empower_icon" \
			and sent[1].target_inst == 404)
		check("guest specialized completion clears staged selection",
			guest._v_sel == CardBattleController.ViewerSel.NONE and guest._v_launch_sacrifice_inst == 0)
		var sent_before_cancel: int = sent.size()
		guest._v_sel = CardBattleController.ViewerSel.LAUNCHER_TARGET
		guest._v_attacker_inst = 101
		guest._v_launch_sacrifice_inst = 202
		guest._viewer.clear_selection()
		check("guest staged Launcher cancellation sends nothing and clears IDs",
			sent.size() == sent_before_cancel and guest._v_sel == CardBattleController.ViewerSel.NONE \
			and guest._v_attacker_inst == 0 and guest._v_launch_sacrifice_inst == 0)
		guest.free()

	var handler_sent: Array[Dictionary] = []
	var handler_guest := CardBattleController.new()
	handler_guest.is_viewer = true
	handler_guest._v_your_turn = true
	handler_guest._v_phase = Constants.TurnPhase.PLAY
	handler_guest.viewer_action_submitter = func(action: Dictionary) -> void: handler_sent.append(action)
	handler_guest._viewer = BattleViewerController.new(handler_guest)
	handler_guest._game_board = BoardProbe.new()
	handler_guest._game_board.board_state = TCGBoardState.new()
	handler_guest._combat_log = LogProbe.new()
	handler_guest._hand_area = HandProbe.new()
	var launcher := TCGCardInstance.create_from_definition(
		CardDatabase.get_card(&"il_imperial_trebuchet"), true)
	launcher.net_id = 801
	var fuel := instance(&"fuel", 802, true)
	var enemy := instance(&"enemy", 803, false)
	for creature: TCGCardInstance in [launcher, fuel, enemy]:
		creature.creature_state = Constants.CreatureState.AWAKE
		creature.current_hp = maxi(creature.current_hp, 1)
		creature.prepare_for_combat()
	var launcher_row := Constants.BoardRow.BACK if launcher.definition.card_class == Constants.CardClass.ICON \
		else Constants.BoardRow.FRONT
	handler_guest._game_board.board_state.place_creature(launcher, launcher_row, 0, true)
	handler_guest._game_board.board_state.place_creature(fuel, Constants.BoardRow.FRONT, 1, true)
	handler_guest._game_board.board_state.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	handler_guest._viewer.select_attacker(launcher)
	check("selecting an eligible authored Launcher enters sacrifice stage",
		handler_guest._v_sel == CardBattleController.ViewerSel.LAUNCHER_SACRIFICE \
		and handler_guest._v_attacker_inst == 801)
	handler_guest._viewer._handle_launcher_sacrifice_click(1, true, true)
	check("launcher handler stages exact sacrifice before target",
		handler_guest._v_sel == CardBattleController.ViewerSel.LAUNCHER_TARGET \
		and handler_guest._v_launch_sacrifice_inst == 802 and handler_sent.is_empty())
	handler_guest._viewer._handle_launcher_target_click(0, true, false)
	check("launcher handler submits exact staged identities",
		handler_sent.size() == 1 and handler_sent[0].type == "launcher" \
		and handler_sent[0].attacker_inst == 801 and handler_sent[0].sacrifice_inst == 802 \
		and handler_sent[0].target_inst == 803)
	handler_sent.clear()
	handler_guest._v_sel = CardBattleController.ViewerSel.LAUNCHER_SACRIFICE
	handler_guest._v_attacker_inst = 801
	handler_guest._v_stance = Constants.Stance.ATTACK
	handler_guest._viewer.on_board_slot_right_clicked(0,
		launcher_row == Constants.BoardRow.FRONT, true)
	check("launcher sacrifice stage right-click relays stance and retains stage",
		handler_sent.size() == 1 and handler_sent[0].type == "stance" \
		and handler_sent[0].attacker_inst == 801 \
		and handler_guest._v_sel == CardBattleController.ViewerSel.LAUNCHER_SACRIFICE)
	handler_sent.clear()
	handler_guest._game_board.board_state.get_front_row(false)[0] = null
	handler_guest._viewer.on_identity_clicked(false)
	check("launcher sacrifice stage retains ordinary face attack",
		handler_sent.size() == 1 and handler_sent[0].type == "direct" \
		and handler_sent[0].attacker_inst == 801)
	handler_sent.clear()
	handler_guest._v_sel = CardBattleController.ViewerSel.LAUNCHER_TARGET
	handler_guest._v_attacker_inst = 801
	handler_guest._v_launch_sacrifice_inst = 802
	handler_guest._viewer.clear_selection()
	check("snapshot selection-reset primitive drops launcher staging without send",
		handler_sent.is_empty() and handler_guest._v_sel == CardBattleController.ViewerSel.NONE \
		and handler_guest._v_attacker_inst == 0 and handler_guest._v_launch_sacrifice_inst == 0)
	handler_guest._combat_log.free()
	handler_guest._hand_area.free()
	handler_guest._game_board.free()
	handler_guest.free()

	var f: Dictionary
	for side: bool in [true, false]:
		f = fixture()
		var mm: SpyManager = f.mm
		mm.is_player_turn = side
		var attacker := instance(&"launcher", 101, side)
		var sacrifice := instance(&"fuel", 202, side)
		var target := instance(&"enemy", 303, not side)
		(f.dispatch as MultiplayerBattleViewController)._net_by_id = {101: attacker, 202: sacrifice, 303: target}
		(f.dispatch as MultiplayerBattleViewController)._on_remote_action({"type": "launcher",
			"attacker_inst": 101, "sacrifice_inst": 202, "target_inst": 303,
			"stance": int(Constants.Stance.ATTACK)}, 11 if side else 22)
		check("dispatcher resolves launcher identities and authenticated seat %s" % side,
			mm.calls.size() == 1 and mm.calls[0].side == side and mm.calls[0].sacrifice == sacrifice \
			and mm.calls[0].target == target)
		cleanup(f)

	# Explicit Regrowth aux is strict at the production manager boundary: invalid choices do not
	# spend the Special, advance revision, or consume RNG before rejection.
	for invalid_kind: String in ["wrong_grave", "moved_to_hand", "noncreature", "full_row"]:
		f = production_regrowth_fixture(false)
		var live_mm: TCGMatchManager = f.mm
		var chosen: TCGCardInstance = f.corpse
		if invalid_kind == "wrong_grave":
			live_mm.board_state.opponent_graveyard.erase(chosen)
			live_mm.board_state.player_graveyard.append(chosen)
		elif invalid_kind == "moved_to_hand":
			live_mm.board_state.opponent_graveyard.erase(chosen)
			live_mm.board_state.opponent_hand.append(chosen)
		elif invalid_kind == "noncreature":
			live_mm.board_state.opponent_graveyard.erase(chosen)
			chosen = TCGCardInstance.create_from_definition(
				CardDatabase.get_card(&"il_imperial_armor"), false)
			live_mm.board_state.opponent_graveyard.append(chosen)
		elif invalid_kind == "full_row":
			for slot: int in range(live_mm.board_state.get_front_row(false).size()):
				var blocker := TCGCardInstance.create_from_definition(
					CardDatabase.get_card(&"il_legion_recruit"), false)
				live_mm.board_state.place_creature(blocker, Constants.BoardRow.FRONT, slot, false)
		var rng_before: int = live_mm.board_state.match_rng.state
		var revision_before: int = live_mm._state_revision
		check("production Regrowth rejects %s without spend/RNG" % invalid_kind,
			not live_mm.apply_remote_special(0, null, chosen) \
			and live_mm.board_state.opponent_hand.has(f.special) \
			and live_mm._state_revision == revision_before \
			and live_mm.board_state.match_rng.state == rng_before)
		cleanup(f)

	f = fixture()
	var mm: SpyManager = f.mm
	mm.is_player_turn = false
	var attacker := instance(&"scholar", 101, false)
	var icon := instance(&"icon", 404, false, Constants.CardClass.ICON)
	(f.dispatch as MultiplayerBattleViewController)._net_by_id = {101: attacker, 404: icon}
	(f.dispatch as MultiplayerBattleViewController)._on_remote_action({"type": "empower_icon",
		"attacker_inst": 101, "target_inst": 404, "stance": int(Constants.Stance.ATTACK)}, 22)
	check("dispatcher resolves empower target", mm.calls.size() == 1 and mm.calls[0].target == icon)
	for bad: Dictionary in [
		{"type": "launcher", "attacker_inst": 101, "target_inst": 404, "stance": 0},
		{"type": "launcher", "attacker_inst": 101, "sacrifice_inst": 999, "target_inst": 404, "stance": 0},
		{"type": "empower_icon", "attacker_inst": 101, "target_inst": 999, "stance": 0},
		{"type": "empower_icon", "attacker_inst": 101, "target_inst": 404, "stance": "0"},
	]:
		(f.dispatch as MultiplayerBattleViewController)._on_remote_action(bad, 22)
	check("malformed and stale specialized packets never dispatch", mm.calls.size() == 1)
	cleanup(f)

	for side: bool in [true, false]:
		f = production_regrowth_fixture(side)
		var live_mm: TCGMatchManager = f.mm
		(f.dispatch as MultiplayerBattleViewController)._on_remote_action({"type": "special",
			"hand_index": 0, "target_inst": -1, "special_inst": 701,
			"regrowth_inst": 702}, 11 if side else 22)
		check("production dispatcher Regrowth commits exact corpse for seat %s" % side,
			live_mm.board_state.get_all_creatures(side).has(f.corpse) \
			and not live_mm.board_state.get_graveyard(side).has(f.corpse) \
			and not live_mm.board_state.get_hand(side).has(f.special))
		cleanup(f)

	f = fixture()
	mm = f.mm
	mm.is_player_turn = false
	var regrowth := instance(&"tf_special_regrowth", 501, false, Constants.CardClass.SPECIAL)
	var replacement := instance(&"other_special", 502, false, Constants.CardClass.SPECIAL)
	var corpse_a := instance(&"duplicate", 601, false)
	var corpse_b := instance(&"duplicate", 602, false)
	mm.board_state.opponent_hand.append(regrowth)
	mm.board_state.opponent_graveyard.append_array([corpse_a, corpse_b])
	(f.dispatch as MultiplayerBattleViewController)._net_by_id = {
		501: regrowth, 502: replacement, 601: corpse_a, 602: corpse_b}
	var exact := {"type": "special", "hand_index": 0, "target_inst": -1,
		"special_inst": 501, "regrowth_inst": 602}
	(f.dispatch as MultiplayerBattleViewController)._on_remote_action(exact, 22)
	check("exact Regrowth preserves duplicate-definition instance identity",
		mm.calls.size() == 1 and mm.calls[0].aux == corpse_b)
	for bad: Dictionary in [
		{"type": "special", "hand_index": 0, "target_inst": -1, "special_inst": 501},
		{"type": "special", "hand_index": 0, "target_inst": -1, "regrowth_inst": 602},
		{"type": "special", "hand_index": 0, "target_inst": -1,
			"special_inst": 501, "regrowth_inst": 999},
	]:
		(f.dispatch as MultiplayerBattleViewController)._on_remote_action(bad, 22)
	mm.board_state.opponent_hand[0] = replacement
	(f.dispatch as MultiplayerBattleViewController)._on_remote_action(exact, 22)
	check("partial, stale, and replaced-hand Regrowth requests reject", mm.calls.size() == 1)
	mm.board_state.opponent_hand[0] = regrowth
	(f.dispatch as MultiplayerBattleViewController)._on_remote_action(
		{"type": "special", "hand_index": 0, "target_inst": -1}, 22)
	check("legacy Regrowth omission preserves null fallback", mm.calls.size() == 2 and mm.calls[1].aux == null)
	cleanup(f)

	print("TCG SPECIALIZED ACTION TRANSPORT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
