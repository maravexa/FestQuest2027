extends Node
const Progress=preload("res://icons_tcg/scripts/persistence/tcg_tournament_progress.gd")
const Settlement=preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
const MatchFixture=preload("res://tools/verify_tcg_match_checkpoint.gd")
const JSONStore=preload("res://shared/util/profile_json.gd")
const Session=preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
var failures:=0
var checks:=0
class Battle:
	extends Node
	var match_manager: TCGMatchManager
	var _sandbox_engaged:=false
func check(ok: bool,label: String) -> void:
	checks+=1;print(("PASS " if ok else "FAIL ")+label)
	if not ok:failures+=1
func _ready() -> void:
	var root:=OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):AudioMgr.request_quit(2);return
	run.call_deferred()
func fixture(size: int) -> TournamentRun:
	var result:=TournamentRun.new(size);result._rng.seed=41981+size
	var entries: Array=[]
	for i in size:
		var deck:=DeckDefinition.new();deck.deck_name="Fixed entrant %d"%i
		for index in 30:deck.card_ids.append(&"tf_scraphopper")
		entries.append({"name":"Entrant %d"%i,"deck":deck,"profile_card_id":&"tf_scraphopper","is_player":i==0,"eliminated":false})
	result.seed(entries);return result
func launch(current: Dictionary) -> Dictionary:
	var id: StringName=current.run.next_player_match().id
	return {"mode":"tournament","player_deck":Session.deck_data(current.run.entrants[0].deck),"opponent_deck":Session.deck_data(current.run.entrants[current.run.opponent_index(id)].deck),"player_guild":2,"opponent_guild":2,"season_filter":[Constants.Season.S25],"campaign":{"tier":"tournament","season":Constants.Season.S25,"faction":2,"multiplier":7.5}}
func text(path: String,value: String) -> void:
	var file:=FileAccess.open(path,FileAccess.WRITE);file.store_string(value);file.close()
func run() -> void:
	var bounty:=""
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.rarity==Constants.Rarity.EXOTIC and card.card_class==Constants.CardClass.ICON and card.season==Constants.Season.S25:bounty=str(card.id);break
	check(not bounty.is_empty(),"fixture has an authored Exotic bounty")
	var context:={"campaign":{"tier":"tournament","season":Constants.Season.S25,"multiplier":7.5},"bounty":bounty,"season_filter":[Constants.Season.S25]}
	var maker:=MatchFixture.new()
	for size in [8,16,32]:
		ProfileMgr.create_profile("Tournament %d transaction"%size,"res://icons_tcg/data/test/test_player_deck.tres")
		var started:=Progress.start(fixture(size),context)
		check(started.error==OK,"durable %d entrant run starts"%size)
		if started.error!=OK:continue
		var before:=StatsMgr.get_tournaments_won()
		var current: Dictionary=started
		var prior_terminal: Dictionary={}
		var prior_session:=""
		var guard:=0
		while current.get("found",true) and guard<64:
			guard+=1
			var admitted:=Progress.begin_match(str(current.record.run_id),launch(current),0)
			check(admitted.error==OK,"%d entrant match admits"%size)
			if admitted.error!=OK:break
			var ref: Dictionary=admitted.record.launch.tournament
			if not prior_terminal.is_empty():
				var stable:=JSONStore._checksum(admitted.record)
				check(Settlement.settle(str(ProfileMgr.get_profile_id()),prior_session,prior_terminal).error==OK and JSONStore._checksum(Progress.read_current().record)==stable,"old receipt cannot replace a later active admission")
			var manager:=maker.fixture()
			var won: bool=not(size==16 and guard==1)
			manager.match_state=TCGMatchManager.MatchState.VICTORY if won else TCGMatchManager.MatchState.DEFEAT
			var rng:=manager.board_state.match_rng.state
			var base:=Settlement.frozen_result(str(ref.session),manager)
			var frozen:=Progress.freeze(admitted.record.launch,str(ref.session),manager,base,CardDatabase.get_all_cards(),true)
			check(frozen.error==OK and manager.board_state.match_rng.state==rng,"terminal plan preserves gameplay RNG")
			if frozen.error!=OK:manager.free();break
			var terminal: Dictionary=frozen.terminal
			check(Settlement.valid_terminal(terminal) and terminal.version==2,"versioned bracket terminal validates without impersonating a legacy terminal")
			var settled:=Settlement.settle(str(ProfileMgr.get_profile_id()),str(ref.session),terminal)
			check(settled.error==OK,"profile transaction commits bracket and result together")
			if settled.error!=OK:print(settled);manager.free();break
			var after:=Progress.read_current()
			check(after.error==OK and int(after.record.revision)==int(ref.revision)+1 and after.record.completed.has(ref.session),"one match creates one advancement marker")
			var stable:=JSONStore._checksum(after.record)
			check(Settlement.settle(str(ProfileMgr.get_profile_id()),str(ref.session),terminal).error==OK and JSONStore._checksum(Progress.read_current().record)==stable,"duplicate terminal cannot advance twice")
			if terminal.postgame.champion:
				check(terminal.spins.size()==10 and StatsMgr.get_tournaments_won()==before+1,"championship yields exactly ten reels and one count")
				var expected: Array=Progress.Campaign.freeze(str(ref.session),terminal.campaign,CardDatabase.get_all_cards(),Progress.Campaign.TABLES.TOURNAMENT_TIER,StringName(bounty),size==16)
				check(JSONStore._checksum({"spins":terminal.spins})==JSONStore._checksum({"spins":expected}),"guarantee and Losers policy use the existing deterministic reel owner")
				check(Settlement.settle(str(ProfileMgr.get_profile_id()),str(ref.session),terminal,10).error==OK and Settlement.settle(str(ProfileMgr.get_profile_id()),str(ref.session),terminal,10).error==OK and StatsMgr.get_tournaments_won()==before+1,"all reel claims and repeated completion retain one championship")
			else:check(terminal.reward==0 and terminal.spins.is_empty(),"intermediate result has no championship payout")
			prior_terminal=terminal;prior_session=str(ref.session)
			current=Progress.read_current();manager.free()
		check(not current.get("found",true) and current.get("record",{}).get("phase")=="complete" and guard<64,"%d entrant run finishes durably"%size)
		var corrupt: Dictionary=prior_terminal.duplicate(true)
		corrupt.reward=int(corrupt.reward)+1
		check(Settlement.settle(str(ProfileMgr.get_profile_id()),prior_session,corrupt,10).error!=OK,"changed completed entitlement cannot replay")
	# Malformed/future records and stale/profile callbacks must preserve bytes.
	ProfileMgr.create_profile("Tournament guards","res://icons_tcg/data/test/test_player_deck.tres")
	var started:=Progress.start(fixture(8),context)
	var admitted:=Progress.begin_match(str(started.record.run_id),launch(started),0)
	var manager:=maker.fixture();maker.free()
	var battle:=Battle.new();battle.match_manager=manager;add_child(battle);battle.add_child(manager)
	var coordinator:=Session.new();coordinator.attach(battle,admitted.record.launch)
	var file:=ProfileMgr.get_profile_path(Progress.FILE);var original:=FileAccess.get_file_as_string(file)
	for invalid: String in ["{",'{"version":2}', '{"version":1,"record":[],"checksum":"bad"}']:
		text(file,invalid)
		check(Progress.read_current().error!=OK and not coordinator.checkpoint() and FileAccess.get_file_as_string(file)==invalid,"corrupt/future run blocks capture without overwriting")
	coordinator.request_checkpoint();coordinator._flush_deferred(coordinator._request_generation)
	check(not coordinator.write_error.is_empty() and int(coordinator.autosave_totals.errors)==1,"scheduled corrupt run capture reports an actionable write failure")
	text(file,original)
	manager.match_state=TCGMatchManager.MatchState.DEFEAT
	var frozen:=Progress.freeze(admitted.record.launch,str(admitted.record.launch.tournament.session),manager,Settlement.frozen_result(str(admitted.record.launch.tournament.session),manager),[],true)
	check(frozen.error==OK,"guard fixture terminal freezes")
	for malformed: Variant in [null, [], "unknown"]:
		var damaged_terminal: Dictionary=frozen.terminal.duplicate(true);damaged_terminal.postgame=malformed
		check(not Settlement.valid_terminal(damaged_terminal),"malformed tournament postgame rejects without dereferencing unsupported data")
		var damaged_launch: Dictionary=admitted.record.launch.duplicate(true);damaged_launch.terminal=frozen.terminal.duplicate(true);damaged_launch.terminal.tournament_transition.ref=malformed
		check(not Progress.valid_launch(damaged_launch) and not Session.valid_launch_context(damaged_launch),"malformed terminal reference rejects before launch or settlement")

	check(Settlement.settle(str(ProfileMgr.get_profile_id()),str(admitted.record.launch.tournament.session),frozen.terminal).error==OK and not coordinator.checkpoint() and not Session.read_current().get("found",false),"old live callback cannot republish after bracket advancement")
	var profile:=str(ProfileMgr.get_profile_id())
	ProfileMgr.create_profile("Other tournament profile","res://icons_tcg/data/test/test_player_deck.tres")
	check(not coordinator.checkpoint() and not Progress.read_current().get("found",false),"old profile callback cannot write into new profile")
	check(Progress.freeze(admitted.record.launch,str(admitted.record.launch.tournament.session),manager,Settlement.frozen_result(str(admitted.record.launch.tournament.session),manager),[],true).error!=OK,"old run cannot settle against another profile")
	ProfileMgr.switch_profile(profile);coordinator.close();battle.free()

	ProfileMgr.create_profile("Unqualified tournament", "res://icons_tcg/data/test/test_player_deck.tres")
	var unqualified:=Progress.start(fixture(8),context)
	var launch_data:=Progress.begin_match(str(unqualified.record.run_id),launch(unqualified),0)
	var fixture_maker:=MatchFixture.new();var disqualified:=fixture_maker.fixture();fixture_maker.free()
	disqualified.match_state=TCGMatchManager.MatchState.VICTORY
	var unqualified_base:=Settlement.frozen_result(str(launch_data.record.launch.tournament.session),disqualified,false)
	var rejected_win:=Progress.freeze(launch_data.record.launch,str(launch_data.record.launch.tournament.session),disqualified,unqualified_base,[],false)
	check(rejected_win.error==OK and rejected_win.terminal.tournament_transition.after.phase=="abandoned" and not rejected_win.terminal.postgame.champion and rejected_win.terminal.spins.is_empty(),"ineligible victory abandons rather than advancing a qualified run")
	var unqualified_balance:=CurrencyMgr.get_currency("doubloons");var unqualified_wins:=StatsMgr.get_tournaments_won()
	check(Settlement.settle(str(ProfileMgr.get_profile_id()),str(launch_data.record.launch.tournament.session),rejected_win.terminal).error==OK and not Progress.read_current().get("found",false) and CurrencyMgr.get_currency("doubloons")==unqualified_balance and StatsMgr.get_tournaments_won()==unqualified_wins,"ineligible result cannot grant championship income or count")
	disqualified.free()
	print("TCG TOURNAMENT TRANSACTIONS: %d checks; %d failures"%[checks,failures])
	AudioMgr.request_quit(0 if failures==0 else 1)
