extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Batch = preload("res://icons_tcg/scripts/persistence/tcg_postmatch_batch.gd")
const JSONStore = preload("res://shared/util/profile_json.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
class Host extends TCGMainController:
 func _ready() -> void: pass
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
 checks+=1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:=8) -> void:
 for i in n:await get_tree().process_frame
func _ready() -> void:
 if not Guard.require_isolated("Championship rewards"):AudioMgr.request_quit(2);return
 run.call_deferred()
func host_fixture(final:=true) -> Host:
 var host: Control=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
 host.set_script(Host);add_child(host)
 host._tournament_active=true;host._campaign_mode=true;host._campaign_tier_id="tournament";host._campaign_season=Constants.Season.S25;host._reward_multiplier=7.5
 host._last_match_config={"opponent_guild":0}
 var run := TournamentRun.new(8);run._rng.seed=1234
 var entrants: Array=[]
 for i in 8:entrants.append({"name":"Entrant %d"%i,"is_player":i==0,"eliminated":false})
 run.seed(entrants)
 if final:
  for i in 40:
   var match_entry:=run.next_player_match()
   if match_entry.get("bracket")=="GF":break
   run.report_player_result(match_entry.id,true)
 host._tournament_run=run;host._tournament_current_match_id=run.next_player_match().id
 for card: CardDefinition in CardDatabase.get_all_cards():
  if card.rarity==Constants.Rarity.EXOTIC and card.card_class==Constants.CardClass.ICON and card.season==Constants.Season.S25:
   host._tournament_bounty_card_id=card.id;break
 return host
func manager_fixture(won:=true) -> TCGMatchManager:
 var manager:=TCGMatchManager.new();manager.board_state=TCGBoardState.new();manager.stats=TCGMatchStats.new()
 manager.match_state=TCGMatchManager.MatchState.VICTORY if won else TCGMatchManager.MatchState.DEFEAT
 manager.board_state.player_hp=100
 return manager
func run() -> void:
 TCGRulesetHost.launch_identity = &"core_tcg"
 if "--recover" not in OS.get_cmdline_user_args():
  ProfileMgr.create_profile("Championship batch", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
  var host:=host_fixture();var manager:=manager_fixture()
  var before:=CurrencyMgr.get_currency("doubloons");var wins:=StatsMgr.get_tournaments_won()
  var staged: Dictionary=host._prepare_postmatch_rewards("victory",manager,[CardDatabase.get_card(&"tf_scraphopper")])
  check(staged.error==OK,"championship stages a durable reward plan")
  var batch: RefCounted=staged.flow
  check(batch.terminal.spins.size()==10 and batch.terminal.spins[0].card==str(host._tournament_bounty_card_id),"ten spins preserve undefeated bounty guarantee")
  check(host._tournament_run.player_won_tournament() and StatsMgr.get_tournaments_won()==wins and CurrencyMgr.get_currency("doubloons")==before,"bracket presentation advances without awarding profile rewards")
  var repeated: Dictionary=host._prepare_postmatch_rewards("victory",manager,[])
  check(repeated.get("flow")==batch,"repeated terminal callback reuses plan: "+str(repeated.get("message","")))
  var pending_before:=FileAccess.get_file_as_string(ProfileMgr.get_profile_path(Batch.FILE))
  var expected:=before+int(batch.terminal.reward);var owned: Dictionary={}
  for spin: Dictionary in batch.terminal.spins:
   if spin.kind=="card":
    if not owned.has(spin.card):owned[spin.card]=CardCollectionMgr.get_owned_count(StringName(spin.card))
    owned[spin.card]=int(owned[spin.card])+1
   elif spin.kind=="jackpot":expected+=1000
   check(batch.claim().faces.size()==3,"championship spin reveals without saving")
  check(FileAccess.get_file_as_string(ProfileMgr.get_profile_path(Batch.FILE))==pending_before and StatsMgr.get_tournaments_won()==wins and CurrencyMgr.get_currency("doubloons")==before,"no per-spin profile or plan writes")
  var blocker:=ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE)+".tmp";DirAccess.make_dir_recursive_absolute(blocker)
  check(not batch.flush(),"interrupted final transaction stays pending")
  check(Batch.read_current().error!=OK,"interrupted storage remains fail closed")
  DirAccess.remove_absolute(blocker)
  check(JSONStore.write("user://championship-oracle.json",{"profile":str(ProfileMgr.get_profile_id()),"expected":expected,"wins":wins+1,"owned":owned,"terminal":batch.terminal,"session":batch.session_id})==OK,"restart oracle retained")
  manager.free();host.queue_free();await frames()
 else:
  var oracle: Dictionary=JSONStore.read("user://championship-oracle.json").data
  check(not oracle.is_empty() and str(ProfileMgr.get_profile_id())==oracle.profile,"restart selects original championship profile")
  var pending:=Batch.read_current()
  check(pending.error==OK and pending.found,"pending plan survives restart")
  var menu: Control=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(menu);await frames(20)
  check(menu.find_child("ResumeMatchButton",true,false)==null,"main menu does not add a recovery button")
  check(not menu._allow_new_recovery_match({},false),"new matches cannot replace pending rewards")
  var recovery:Node=menu.find_child("PendingRewardRecovery",true,false)
  check(recovery!=null,"existing play flow offers pending reward recovery")
  if recovery!=null:recovery.confirmed.emit()
  await frames()
  check(is_instance_valid(menu._resumed_rewards) and menu._resumed_reward_batch.remaining()==0,"real reward screen restores committed cursor")
  check(CurrencyMgr.get_currency("doubloons")==int(oracle.expected) and StatsMgr.get_tournaments_won()==int(oracle.wins),"restart recovers exact payout and one championship")
  for id: String in oracle.owned:check(CardCollectionMgr.get_owned_count(StringName(id))==int(oracle.owned[id]),"restart recovers exact awarded card count")
  menu._resumed_rewards._on_action_pressed();await frames()
  check(not Batch.read_current().found and menu._resumed_rewards==null,"Continue retires only the settled plan")
  check(Settlement.settle(oracle.profile,oracle.session,oracle.terminal,10).error==OK and CurrencyMgr.get_currency("doubloons")==int(oracle.expected) and StatsMgr.get_tournaments_won()==int(oracle.wins),"duplicate completion cannot award twice")
  menu.queue_free();await frames()
  # A non-final result has no championship payout; its ordinary stats wait for exit.
  var host:=host_fixture(false);var manager:=manager_fixture();var before:=CurrencyMgr.get_currency("doubloons");var streak:=StatsMgr.get_current_win_streak()
  var staged: Dictionary=host._prepare_postmatch_rewards("victory",manager,[CardDatabase.get_card(&"tf_scraphopper")]);var batch: RefCounted=staged.flow
  check(batch.terminal.reward==0 and batch.remaining()==0 and StatsMgr.get_current_win_streak()==streak,"intermediate tournament match defers stats and awards no currency or reels")
  check(batch.flush() and StatsMgr.get_current_win_streak()==streak+1 and CurrencyMgr.get_currency("doubloons")==before,"intermediate result commits once on exit")
  manager.free();host.queue_free();await frames()
  # Standard fallback matches use the same journal and keep drafts out of the profile until reels end.
  host=host_fixture(false);host._tournament_active=false;host._campaign_tier_id="exotic";host._reward_multiplier=2.5
  manager=manager_fixture();before=CurrencyMgr.get_currency("doubloons")
  var campaign_wins:=StatsMgr.get_campaign_wins("exotic")
  staged=host._prepare_postmatch_rewards("victory",manager,[CardDatabase.get_card(&"tf_scraphopper")]);batch=staged.flow
  check(batch.remaining()==5 and StatsMgr.get_campaign_wins("exotic")==campaign_wins,"standard result defers profile progress")
  for i in 2:batch.claim()
  check(batch.flush(),"background flush commits revealed standard rewards")
  var recovered:=Batch.new();check(recovered.restore(Batch.read_current().data) and recovered.index==2 and recovered.remaining()==3,"standard reward plan restores partial cursor")
  for i in 3:recovered.claim()
  check(recovered.flush() and StatsMgr.get_campaign_wins("exotic")==campaign_wins+1,"remaining standard spins finish without duplicate progression")
  check(not Batch.read_current().found,"finished standard batch retires")
  var bounty: StringName=host._tournament_bounty_card_id
  var reels=preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd")
  for i in 20:
   var id:="losers-fixture-%d"%i
   var rng:=RandomNumberGenerator.new();rng.seed=("campaign-reels-v1:"+id).hash()
   var promised:=rng.randf()<SlotMachineController.LOSERS_BRACKET_GUARANTEE
   var plan: Array=reels.freeze(id,{"season":Constants.Season.S25},[CardDatabase.get_card(&"tf_scraphopper")],4,bounty,true)
   check(plan.size()==10 and (str(plan[0].get("card",""))==str(bounty))==promised,"Losers guarantee preserves its exact seeded coin flip")
  manager.free();host.queue_free();await frames()
 print("CHAMPIONSHIP REWARDS: %s (%d checks; %d failures)"%["PASS" if failures==0 else "FAIL",checks,failures])
 AudioMgr.request_quit(0 if failures==0 else 1)
