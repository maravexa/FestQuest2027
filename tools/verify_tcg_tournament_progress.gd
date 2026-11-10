extends Node
const Progress = preload("res://icons_tcg/scripts/persistence/tcg_tournament_progress.gd")
const Fixture = preload("res://tools/verify_tcg_tournament_checkpoint.gd")
const MatchFixture = preload("res://tools/verify_tcg_match_checkpoint.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
var failures:=0
func check(value: bool,label: String) -> void:
	print(("PASS " if value else "FAIL ")+label)
	if not value:failures+=1
func _ready() -> void:
	var root:=OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):AudioMgr.request_quit(2);return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Tournament progress", "res://icons_tcg/data/test/test_player_deck.tres")
	var factory:=Fixture.new();var bracket:=factory.fixture(8);factory.free()
	var context:={"campaign":{"tier":"tournament","season":0,"multiplier":7.5},"bounty":"","season_filter":[0]}
	var started:=Progress.start(bracket,context)
	check(started.error==OK,"run starts with durable identity and bracket")
	if started.error!=OK:print(started);finish();return
	var before_rng: String=str(started.run._rng.state)
	var loaded:=Progress.read_current()
	check(loaded.error==OK and loaded.record.run_id==started.record.run_id and str(loaded.run._rng.state)==before_rng,"reload preserves run identity and exact bracket RNG")
	var match_id: String=str(loaded.run.next_player_match().id)
	var player: DeckDefinition=loaded.run.entrants[0].deck
	var opponent: DeckDefinition=loaded.run.entrants[loaded.run.opponent_index(StringName(match_id))].deck
	var launch:={"mode":"tournament","player_deck":{"name":player.deck_name,"portrait":str(player.profile_card_id),"cards":player.card_ids},"opponent_deck":{"name":opponent.deck_name,"portrait":str(opponent.profile_card_id),"cards":opponent.card_ids},"player_guild":0,"opponent_guild":1,"season_filter":[0],"campaign":{"tier":"tournament","season":0,"faction":1,"multiplier":7.5}}
	var admitted:=Progress.begin_match(str(loaded.record.run_id),launch,0)
	check(admitted.error==OK,"match admission freezes seed, AI and receipt identity")
	if admitted.error!=OK:print(admitted);finish();return
	var retry:=Progress.begin_match(str(loaded.record.run_id),launch,1)
	check(retry.error==OK and retry.record.launch==admitted.record.launch,"retry does not reroll match admission")
	var maker:=MatchFixture.new();var manager:=maker.fixture();maker.free()
	manager.match_state=TCGMatchManager.MatchState.VICTORY
	var ref: Dictionary=admitted.record.launch.tournament
	var base:=Settlement.frozen_result(str(ref.session),manager)
	var frozen:=Progress.freeze(admitted.record.launch,str(ref.session),manager,base,[],true)
	check(frozen.error==OK and Progress.valid_transition(frozen.terminal.tournament_transition,str(ref.session)),"terminal freezes one exact bracket transition")
	if frozen.error!=OK:print(frozen);manager.free();finish();return
	var docs:={}
	check(Progress.prepare_transaction(frozen.terminal,str(ref.session),docs).error==OK and docs.has(Progress.FILE),"bracket after-image is a profile transaction participant")
	var clone: Dictionary=frozen.terminal.duplicate(true);clone.tournament_transition.after.context.campaign.multiplier=1
	check(not Progress.valid_transition(clone.tournament_transition,str(ref.session)),"changed terminal after-image cannot retain transition marker")
	var error:=preload("res://shared/util/profile_json.gd").commit(ProfileMgr.get_profile_dir(),docs)
	check(error==OK and Progress.read_current().record.completed.has(ref.session),"durable participant advancement publishes marker")
	check(Progress.prepare_transaction(frozen.terminal,str(ref.session),{},true).error==OK,"settled transition replays idempotently")
	check(Progress.prepare_transaction(frozen.terminal,str(ref.session),{}).error!=OK,"unreceipted duplicate cannot advance stale run")
	manager.free();finish()
func finish() -> void:
	print("TCG TOURNAMENT PROGRESS: %s"%("PASS" if failures==0 else "FAIL"))
	AudioMgr.request_quit(0 if failures==0 else 1)
