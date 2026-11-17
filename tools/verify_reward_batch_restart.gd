extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const JSONStore = preload("res://shared/util/profile_json.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready() -> void:
 if not Guard.require_isolated("Reward batch restart"): AudioMgr.request_quit(2);return
 run.call_deferred()
func run() -> void:
 if "--recover" not in OS.get_cmdline_user_args():
  var fixtures: Array=[]
  for cut in 4:
   ProfileMgr.create_profile("Reward batch cut %d"%cut,"res://shared/data/decks/s25_starter_decks/trashfighters.tres")
   var terminal := {"version":1,"result":"victory","reward":20,"eligible":true,"earnings_eligible":true,"currency_id":"doubloons","stats":{},"campaign":{"tier":"rare","season":Constants.Season.S25,"faction":0,"multiplier":1.5},"spins":[]}
   for i in 2:terminal.spins.append({"kind":"card","card":"tf_scraphopper","faces":["tf_scraphopper","tf_scraphopper","tf_scraphopper"]})
   terminal.spins.append({"kind":"jackpot","faces":["tf_scraphopper","tf_scraphopper","tf_scraphopper"]})
   var fixture := {"profile":str(ProfileMgr.get_profile_id()),"session":"batch-cut-%d"%cut,"terminal":terminal,"money":CurrencyMgr.get_currency("doubloons"),"cards":CardCollectionMgr.get_owned_count(&"tf_scraphopper")}
   var files := [CardCollectionMgr.COLLECTION_FILE,StatsMgr.STATS_FILE,Settlement.RECEIPTS_FILE,CurrencyMgr.CURRENCY_FILE]
   var blocker := ProfileMgr.get_profile_path(files[cut])+".tmp"
   DirAccess.make_dir_recursive_absolute(blocker)
   check(Settlement.settle(fixture.profile,fixture.session,terminal,3).error!=OK,"batch interruption reports failure at "+files[cut])
   check(FileAccess.file_exists(ProfileMgr.get_profile_path(JSONStore.JOURNAL)),"journal retains whole batch")
   DirAccess.remove_absolute(blocker)
   fixtures.append(fixture)
  check(JSONStore.write("user://reward-batch-fixtures.json",{"fixtures":fixtures})==OK,"restart oracle persists")
 else:
  var loaded := JSONStore.read("user://reward-batch-fixtures.json")
  check(loaded.error==OK,"restart oracle readable")
  for fixture: Dictionary in loaded.data.fixtures:
   check(ProfileMgr.switch_profile(fixture.profile),"restart loads original profile")
   var settled := Settlement.settle(fixture.profile,fixture.session,fixture.terminal,3)
   check(settled.error==OK and settled.replayed,"restart reuses committed batch receipt")
   check(CurrencyMgr.get_currency("doubloons")==int(fixture.money)+1020,"restart has exact match plus jackpot payout")
   check(CurrencyMgr.get_gameplay_doubloons()==1020,"restart earns exactly the committed match plus jackpot once")
   check(CardCollectionMgr.get_owned_count(&"tf_scraphopper")==int(fixture.cards)+2,"restart has exactly two awarded cards")
   var receipts := JSONStore.read(ProfileMgr.get_profile_path(Settlement.RECEIPTS_FILE))
   check(int(receipts.data.receipts[fixture.session].claimed)==3,"restart has final spin cursor")
   check(Settlement.settle(fixture.profile,fixture.session,fixture.terminal,3).error==OK and CurrencyMgr.get_currency("doubloons")==int(fixture.money)+1020,"duplicate completion cannot repeat payout")
 print("REWARD BATCH RESTART: %s (%d failures)"%["PASS" if failures==0 else "FAIL",failures])
 AudioMgr.request_quit(0 if failures==0 else 1)
