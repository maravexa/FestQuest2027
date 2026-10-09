## Campaign bracket format and real settlement checks: one grand final, no reset.
extends Node

class TestHost extends TCGMainController:
	var returned_to_campaign: bool = false
	func _ready() -> void:
		pass
	func _return_to_campaign() -> void:
		returned_to_campaign = true
	func _compute_loss_penalty() -> int:
		return 7

class TestBattle extends CardBattleController:
	func _ready() -> void:
		pass
	func _exit_tree() -> void:
		pass

class PriorVictoryBattle extends TestBattle:
	var normal_results: Array[String] = []
	func _on_match_ended(result: String) -> void:
		if not _leaving_via_concession:
			normal_results.append(result)

class TestMatchView extends MultiplayerBattleViewController:
	func _ready() -> void:
		pass
	func _exit_tree() -> void:
		pass

class TestLeader extends TournamentLeaderController:
	func _ready() -> void:
		pass

var failures: int = 0
var completed: Array[String] = []

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func _ready() -> void:
	await get_tree().process_frame
	var root_path := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root_path.is_empty() or not OS.get_user_data_dir().begins_with(root_path + "/"):
		check("isolated user data is required", false)
		get_tree().quit(1)
		return
	ProfileMgr.create_profile("Tournament concession fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	_paths()
	_rewards()
	_forfeit()
	for section: String in ["paths", "rewards", "forfeit"]:
		check("completed " + section, completed.has(section))
	await get_tree().process_frame
	print("TCG TOURNAMENT CONTRACTS: %s (%d failures; %d/3 sections)" % ["PASS" if failures == 0 else "FAIL", failures, completed.size()])
	get_tree().quit(0 if failures == 0 else 1)

func run_fixture(size: int = 8) -> TournamentRun:
	var run := TournamentRun.new(size)
	run._rng.seed = 987654
	var entrants: Array = []
	for i: int in size:
		entrants.append({"name": "Contestant %d" % i, "is_player": i == 0, "eliminated": false})
	run.seed(entrants)
	return run

func advance_to_final(run: TournamentRun, lose_first: bool = false) -> void:
	for i: int in 40:
		var next: Dictionary = run.next_player_match()
		if next.is_empty() or String(next["bracket"]) == "GF":
			return
		run.report_player_result(next["id"], not (lose_first and i == 0))
	check("bracket reached final within bounded steps", false)

func _paths() -> void:
	for size: int in [8, 16, 32]:
		var run := run_fixture(size)
		advance_to_final(run)
		check("%d undefeated path reaches grand final" % size, run.player_current_bracket() == "GF" and not run.player_came_through_losers())
		run.report_player_result(&"GF", true)
		check("%d undefeated champion ends bracket" % size, run.player_won_tournament() and run.is_player_finished() and run.next_player_match().is_empty())
		var finals: int = 0
		for match_entry: Dictionary in run.get_matches():
			if match_entry["bracket"] == "GF":
				finals += 1
		check("%d has exactly one final, no reset" % size, finals == 1)

		var loser := run_fixture(size)
		var first: Dictionary = loser.next_player_match()
		loser.report_player_result(first["id"], false)
		check("%d first Winners loss continues in Losers" % size, loser.player_current_bracket() == "L" and not loser.player_eliminated() and loser.player_just_dropped_to_losers())
		advance_to_final(loser)
		loser.report_player_result(&"GF", true)
		check("%d Losers champion wins after single final" % size, loser.player_won_tournament() and loser.player_came_through_losers())

		var final_loser := run_fixture(size)
		advance_to_final(final_loser)
		final_loser.report_player_result(&"GF", false)
		check("%d undefeated final loser eliminated on first loss" % size, final_loser.player_eliminated() and not final_loser.player_won_tournament() and final_loser.next_player_match().is_empty())
	completed.append("paths")

func host_fixture(run: TournamentRun) -> TestHost:
	var scene: PackedScene = load("res://icons_tcg/scenes/tcg_main.tscn")
	var host := scene.instantiate()
	host.set_script(TestHost)
	add_child(host)
	host._tournament_run = run
	host._tournament_active = true
	host._campaign_mode = true
	host._campaign_tier_id = "tournament"
	host._campaign_season = Constants.Season.S25
	host._reward_multiplier = 7.5
	return host

func result_fixture(won: bool) -> TCGMatchManager:
	var mm := active_match_fixture()
	mm.concede(not won, "test")
	return mm

func active_match_fixture() -> TCGMatchManager:
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	mm.stats = TCGMatchStats.new()
	mm.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	return mm

func battle_fixture(mm: TCGMatchManager, record: bool = false) -> TestBattle:
	var battle := TestBattle.new()
	battle.match_manager = mm
	add_child(battle)
	mm.match_ended.connect(battle._on_match_ended)
	if record:
		battle._replay_recorder = MatchReplayRecorder.new()
		battle._replay_recorder.setup(battle)
		battle._history_profile_id = str(ProfileMgr.get_profile_id()) if ProfileMgr.has_profile() else ""
	return battle

func settle(host: TestHost, mm: TCGMatchManager) -> int:
	var next: Dictionary = host._tournament_run.next_player_match()
	host._tournament_current_match_id = next.get("id", &"")
	host._tournament_reported = false
	host._tournament_round = host._tournament_run.player_matches_played() + 1
	return host._award_match_doubloons("victory" if mm.match_state == TCGMatchManager.MatchState.VICTORY else "defeat", mm)

func _rewards() -> void:
	var stats := get_node("/root/StatsMgr")
	for lose_first: bool in [false, true]:
		var host := host_fixture(run_fixture())
		var win := result_fixture(true)
		var loss := result_fixture(false)
		var start_balance: int = CurrencyMgr.get_doubloons_raw()
		var campaign_wins: int = stats.get_campaign_wins("tournament")
		var campaign_losses: int = stats.get_campaign_losses("tournament")
		var first: bool = true
		for i: int in 20:
			if host._tournament_run.player_current_bracket() == "GF":
				break
			var won: bool = not (lose_first and first)
			check("intermediate result pays no currency", settle(host, win if won else loss) == 0)
			var info: Dictionary = host._tournament_postgame_info("victory" if won else "defeat")
			check("intermediate result cannot open championship rewards", not info.is_final and not info.champion and not info.has("total") and info.entrants == 8)
			first = false
		check("intermediate path leaves purse and tournament counters unchanged", CurrencyMgr.get_doubloons_raw() == start_balance and stats.get_campaign_wins("tournament") == campaign_wins and stats.get_campaign_losses("tournament") == campaign_losses)
		var paid: int = settle(host, win)
		check("champion receives HP-scaled final purse", paid >= 300 and paid <= 375 and CurrencyMgr.get_doubloons_raw() == start_balance + paid)
		var final_info: Dictionary = host._tournament_postgame_info("victory")
		check("champion context carries final and Losers reward policy", final_info.champion and final_info.is_final and final_info.through_losers == lose_first)
		check("championship counts exactly once", stats.get_campaign_wins("tournament") == campaign_wins + 1 and host._award_tournament_match(win) == 0 and CurrencyMgr.get_doubloons_raw() == start_balance + paid and stats.get_campaign_wins("tournament") == campaign_wins + 1)
		win.free()
		loss.free()
		host.free()

	var run := run_fixture()
	advance_to_final(run)
	var host := host_fixture(run)
	var loss := result_fixture(false)
	var before: int = CurrencyMgr.get_doubloons_raw()
	var losses: int = stats.get_campaign_losses("tournament")
	check("undefeated final loss pays nothing and charges no penalty", settle(host, loss) == 0 and CurrencyMgr.get_doubloons_raw() == before)
	var info: Dictionary = host._tournament_postgame_info("defeat")
	check("final loss marks elimination and one tournament loss", info.is_final and not info.champion and stats.get_campaign_losses("tournament") == losses + 1)
	loss.free()
	host.free()
	completed.append("rewards")

func _forfeit() -> void:
	var stats := get_node("/root/StatsMgr")
	var run := run_fixture()
	var host := host_fixture(run)
	host._tournament_current_match_id = run.next_player_match()["id"]
	var match_id: StringName = host._tournament_current_match_id
	var before: int = CurrencyMgr.get_doubloons_raw()
	var losses: int = stats.get_campaign_losses("tournament")
	var mm := active_match_fixture()
	var battle := battle_fixture(mm, true)
	var provider_calls: Array[String] = []
	battle.reward_provider = func(result: String, _manager: TCGMatchManager) -> int:
		provider_calls.append(result)
		return 0
	var exits: Array[String] = []
	battle.match_finished.connect(func(result: String, _action: String) -> void: exits.append(result))
	battle.match_finished.connect(host._on_battle_finished)
	var history_before: int = MatchHistoryMgr.list_matches().size()
	battle._confirm_match_forfeit()
	battle._confirm_match_forfeit()
	check("confirmed Leave ends engine once at player HP zero", mm.match_state == TCGMatchManager.MatchState.DEFEAT and mm.board_state.player_hp == 0 and mm.board_state.opponent_hp == 100 and mm.last_end_cause == "forfeit" and exits == ["forfeit"])
	check("Leave bypasses ordinary reward provider before one menu settlement", provider_calls.is_empty())
	check("forfeit records current match loss before leaving run", run.matches[match_id].played and run.matches[match_id].loser == 0)
	check("forfeit ends tournament without currency penalty", not host._tournament_active and host.returned_to_campaign and CurrencyMgr.get_doubloons_raw() == before)
	check("forfeit counts one tournament loss", stats.get_campaign_losses("tournament") == losses + 1)
	var entries: Array[Dictionary] = MatchHistoryMgr.list_matches()
	check("Leave saves exactly one real replay after engine conclusion", entries.size() == history_before + 1 and battle._replay_recorder._finalized)
	if entries.size() > history_before:
		var replay: Dictionary = MatchHistoryMgr.load_replay(entries[0].id)
		var snaps: Array = replay.get("snapshots", [])
		check("forfeit history and final replay snapshot carry losing HP zero", replay.header.result == "forfeit" and replay.header.player_hp == 0 and not snaps.is_empty() and snaps[-1].snap.you.hp == 0 and snaps[-1].snap.them.hp == 100)
	battle.free()
	mm.free()
	host.free()
	_campaign_and_tutorial_leave()
	_prior_victory_leave()
	_disconnect_concessions()
	_referee_concessions()
	completed.append("forfeit")

func _campaign_and_tutorial_leave() -> void:
	var stats := get_node("/root/StatsMgr")
	for tutorial: bool in [false, true]:
		var host := host_fixture(run_fixture())
		host._tournament_active = false
		host._campaign_mode = not tutorial
		host._campaign_tier_id = "" if tutorial else "common"
		host._tutorial_level_id = "tutorial_1" if tutorial else ""
		var mm := active_match_fixture()
		var battle := battle_fixture(mm)
		battle.match_finished.connect(host._on_battle_finished)
		CurrencyMgr.add_doubloons(20)
		stats.record_match_result(true)
		var streak: int = stats.get_current_win_streak()
		var balance: int = CurrencyMgr.get_doubloons_raw()
		var losses: int = stats.get_campaign_losses("common")
		battle._confirm_match_forfeit()
		battle._confirm_match_forfeit()
		if tutorial:
			check("tutorial Leave remains a free walk-away after engine defeat", mm.board_state.player_hp == 0 and CurrencyMgr.get_doubloons_raw() == balance and stats.get_current_win_streak() == streak and stats.get_campaign_losses("common") == losses)
		else:
			check("campaign Leave charges its one penalty and loss", mm.board_state.player_hp == 0 and CurrencyMgr.get_doubloons_raw() == balance - 7 and stats.get_current_win_streak() == 0 and stats.get_campaign_losses("common") == losses + 1)
		battle.free()
		mm.free()
		host.free()

func _prior_victory_leave() -> void:
	var mm := active_match_fixture()
	var battle := PriorVictoryBattle.new()
	battle.match_manager = mm
	add_child(battle)
	mm.match_ended.connect(battle._on_match_ended)
	var exits: Array[String] = []
	battle.match_finished.connect(func(result: String, _action: String) -> void: exits.append(result))
	mm.board_state.set_hp(false, 0)
	battle._confirm_match_forfeit()
	check("Leave cannot replace a previously lethal opponent with a forfeit", mm.match_state == TCGMatchManager.MatchState.VICTORY and mm.board_state.player_hp == 100 and mm.last_end_cause == "face_lethal" and battle.normal_results == ["victory"] and exits == ["exit"])
	battle.free()
	mm.free()

func _disconnect_concessions() -> void:
	for tournament: bool in [false, true]:
		for losing_a: bool in ([false, true] if tournament else [false]):
			var mm := active_match_fixture()
			var battle := TestBattle.new()
			battle.match_manager = mm
			var view := TestMatchView.new()
			var session := MultiplayerSession.new()
			session.role = MultiplayerSession.Role.HOST
			view.session = session
			view._host_battle = battle
			view.tournament_match = tournament
			view._seat_a_peer = 11
			view._seat_b_peer = 22
			view._opponent_peer_id = 22
			var results: Array[String] = []
			mm.match_ended.connect(func(result: String) -> void: results.append(result))
			view._on_match_peer_disconnected(99)
			view._on_match_peer_disconnected(0)
			check("spectator/unfilled-seat disconnect leaves both players alive", mm.match_state == TCGMatchManager.MatchState.IN_PROGRESS and mm.board_state.player_hp == 100 and mm.board_state.opponent_hp == 100)
			view._on_match_peer_disconnected(11 if losing_a else 22)
			view._on_match_peer_disconnected(22 if losing_a else 11)
			check("seated disconnect concedes correct side once (tournament=%s, seatA=%s)" % [tournament, losing_a], mm.board_state.get_hp(losing_a) == 0 and mm.board_state.get_hp(not losing_a) == 100 and results == ["defeat" if losing_a else "victory"] and mm.last_end_cause == "disconnect")
			view.free()
			battle.free()
			mm.free()
			session.free()

func _referee_concessions() -> void:
	for winner_a: bool in [false, true]:
		var leader := TestLeader.new()
		add_child(leader)
		leader._build_chrome()
		leader._run = run_fixture()
		var match_entry: Dictionary = leader._run.next_player_match()
		leader._active_match_id = match_entry.id
		# Exercise actual seat mapping when the bracket's A/B entrants have swapped seats.
		leader._seat_a_idx = match_entry.b
		leader._seat_b_idx = match_entry.a
		leader._phase = NetTournamentBridge.PHASE_MATCH
		var mm := active_match_fixture()
		var battle := TestBattle.new()
		battle.match_manager = mm
		var view := TestMatchView.new()
		view.referee = true
		view._host_battle = battle
		leader._match_view = view
		leader._match_screen.add_child(view)
		mm.match_ended.connect(view._on_host_match_ended)
		view.referee_concluded.connect(leader._on_referee_concluded)
		leader._on_admin_action(&"end_match")
		check("referee choice retains live engine without fabricating a result", leader._match_view == view and leader._phase == NetTournamentBridge.PHASE_MATCH and mm.match_state == TCGMatchManager.MatchState.IN_PROGRESS and mm.board_state.player_hp == 100 and mm.board_state.opponent_hp == 100 and not leader._post_a_btn.disabled)
		var winner: int = leader._seat_a_idx if winner_a else leader._seat_b_idx
		var loser: int = leader._seat_b_idx if winner_a else leader._seat_a_idx
		if winner_a:
			leader._on_declare_a()
		else:
			leader._on_declare_b()
		check("referee choice commits HP-zero loss before postmatch", mm.board_state.get_hp(not winner_a) == 0 and mm.board_state.get_hp(winner_a) == 100 and mm.last_end_cause == "referee" and leader._phase == NetTournamentBridge.PHASE_POSTMATCH and leader._match_view == null and leader._declared_winner_idx == winner)
		leader._declare_winner(loser)
		leader._on_referee_concluded(not winner_a)
		check("completed referee result cannot be overwritten", leader._declared_winner_idx == winner and leader._post_a_btn.disabled and leader._post_b_btn.disabled)
		leader._on_next()
		check("referee Next settles original seat winner in bracket", leader._run.matches[match_entry.id].played and leader._run.matches[match_entry.id].winner == winner)
		leader.free()
		battle.free()
		mm.free()
