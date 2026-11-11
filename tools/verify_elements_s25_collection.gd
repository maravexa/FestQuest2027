extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const ProfileJSON=preload("res://shared/util/profile_json.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 collection"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 Collection Test","res://icons_tcg/data/test/test_player_deck.tres")
 var catalog:=Catalog.new()
 check(catalog.error.is_empty() and catalog.cards.size()==210,"compiled catalogue: "+catalog.error)
 if not catalog.error.is_empty() or catalog.cards.size()!=210:finish();return
 var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Catalog.IDENTITY_PATH))
 var faction_names:Dictionary={"BARDS_COLLEGE":1,"SHADOW_LEGION":2,"TRASHFIGHTERS":3,"IMPERIAL_LEGION":4,"GOURMET_GUILD":5,"MAGES_GUILD":6}
 for row:Dictionary in source.cards:
  check(int(catalog.cards[catalog.id_for_source(row.id)].source_faction)==int(faction_names[row.traits.faction]),"source faction preserved: "+row.id)
 var original_accounts:Dictionary=CurrencyMgr.serialize()
 var protected_files:Dictionary={}
 var scope:String=ProfileMgr.get_profile_dir()
 for name:String in DirAccess.get_files_at(scope):
  if name!="currency.json" and not name.begins_with("iconic_elements_s25_"):protected_files[name]=FileAccess.get_sha256(scope.path_join(name))
 var service:=Collection.new();service.configure(catalog)
 check(service.needs_starter() and not FileAccess.file_exists(scope.path_join(Collection.FILE_NAME)),"browsing starts without a disk write")
 for faction in range(1,7):
  var starter:Dictionary=catalog.starter_definition(faction)
  check(starter.get("cards",[]).size()==48 and catalog.validate_deck(starter.cards).is_empty(),"faction %d starter is a legal 48-card deck"%faction)
  for tier in 6:
   var opponent:Dictionary=catalog.opponent_definition(tier,faction,101)
   check(opponent.get("valid",false) and opponent.cards.size()==48 and opponent==catalog.opponent_definition(tier,faction,101),"faction %d tier %d is reproducible and admitted"%[faction,tier])
 check(catalog.level_definitions().map(func(row:Dictionary)->String:return row.name)==Policy.LEVEL_NAMES,"six requested challenge labels")
 check(service.choose_starter(1)==OK and service.active_deck().cards.size()==48,"starter grants season-owned cards and deck")
 check(service.choose_starter(2)==ERR_UNAUTHORIZED,"starter selection cannot grant twice")
 check(service.balance()==0 and service.score()==0,"new season has no second starting balance or score")
 var deck:Dictionary=service.active_deck()
 check(not service.validate_owned_deck(["etg_v_1601"]).is_empty(),"Original cards never enter S25 decks")
 check(service.save_deck("mixed","Mixed",0,deck.cards)==OK and service.active_deck().mark==0,"Chroma mark admits owned mixed-deck drafts")
 var first:String=deck.cards[0]
 check(service.sell(first)==ERR_UNAVAILABLE,"selling cannot destroy the final playable deck")
 var stale:=Collection.new();stale.configure(catalog)
 var session_files:Dictionary={Collection.SESSION_FILE_NAME:{"test":"active","id":"m1"}}
 check(service.admit_entry("m1",0,session_files)==OK,"entry and active session commit together")
 var admitted:Dictionary=service.state()
 check(service.admit_entry("m1",0,session_files)==OK and service.state()==admitted,"matching duplicate admission is a no-op")
 check(service.admit_entry("m1",0,{Collection.SESSION_FILE_NAME:{"test":"wrong"}})==ERR_INVALID_DATA and service.state()==admitted,"duplicate admission cannot replace its session participant")
 check(stale.select_deck(deck.id)==ERR_BUSY,"stale service cannot overwrite a newer collection")
 check(Policy.reward(0,-7,100,false).hp==-7 and Policy.reward(0,-7,100,true).electrum==1,"negative terminal HP remains measured while win health bonus is nonnegative")
 var reward:Dictionary=Policy.reward(0,100,100,true)
 var malformed:Dictionary=reward.duplicate();malformed.tier=false
 check(service.settle("m1",malformed,session_files)==ERR_INVALID_DATA,"malformed reward is rejected without coercion")
 malformed=reward.duplicate();malformed.version=false
 check(service.settle("m1",malformed,session_files)==ERR_INVALID_DATA,"malformed version is rejected without comparison error")
 check(service.settle("m1",reward)==ERR_INVALID_PARAMETER,"settlement requires its session participant")
 check(service.settle("never-admitted",reward,session_files)==ERR_UNAUTHORIZED,"unadmitted reward cannot mint currency")
 session_files[Collection.SESSION_FILE_NAME]={"test":"settled","id":"m1"}
 check(service.settle("m1",reward,session_files)==OK and service.balance()==2 and service.score()==2,"settlement credits exact frozen reward once")
 var snapshot:Dictionary=service.state()
 check(service.settle("m1",reward,session_files)==OK and service.state()==snapshot,"duplicate settlement is an idempotent no-op")
 check(service.settle("m1",Policy.reward(0,50,100,true),session_files)==ERR_INVALID_DATA,"duplicate with changed outcome is rejected")
 check(service.admit_entry("m1",0,session_files)==ERR_UNAUTHORIZED,"settled identity cannot be readmitted")
 check(service.admit_entry("costly",5,session_files)==ERR_UNAVAILABLE,"entry cannot overdraw season wallet")
 check(ProfileJSON.read(scope.path_join(Collection.SESSION_FILE_NAME)).data.test=="settled","session participant agrees with committed receipt")
 var reload:=Collection.new();reload.configure(catalog)
 check(reload.state()==snapshot and reload.error.is_empty(),"JSON round-trip preserves ownership and receipts")
 var original_owned:int=service.owned_count(first)
 check(service.buy(first)==ERR_UNAVAILABLE and service.owned_count(first)==original_owned,"shop respects shared balance")
 var accounts:Dictionary=CurrencyMgr.serialize();accounts.custom_currencies.erase(Collection.CURRENCY_ID)
 check(accounts==original_accounts,"S25 account changes preserve all existing core and Original currency accounts")
 check(not service.state().has("electrum") and service.state().currency_id==Collection.CURRENCY_ID,"schema two has one shared account authority")
 for name:String in protected_files:
  check(FileAccess.get_sha256(scope.path_join(name))==protected_files[name],"preserve existing profile participant "+name)
 # Valid JSON with invalid schema is preserved, never silently reset.
 var saved:String=FileAccess.get_file_as_string(scope.path_join(Collection.FILE_NAME))
 var bad:Dictionary=snapshot.duplicate(true);bad.receipts.m1.tier=false
 check(ProfileJSON.write(scope.path_join(Collection.FILE_NAME),bad)==OK,"write isolated malformed fixture")
 var damaged:=Collection.new();damaged.configure(catalog)
 check(damaged.state().is_empty() and not damaged.error.is_empty() and FileAccess.get_file_as_string(scope.path_join(Collection.FILE_NAME)).contains('"tier": false'),"malformed receipt blocks use and preserves bytes")
 var out:=FileAccess.open(scope.path_join(Collection.FILE_NAME),FileAccess.WRITE);out.store_string(saved);out.close()
 # A failed atomic participant write must not debit or create an admission.
 var original_session:String=FileAccess.get_file_as_string(scope.path_join(Collection.SESSION_FILE_NAME))
 var collection_sha:String=FileAccess.get_sha256(scope.path_join(Collection.FILE_NAME))
 var broken:=FileAccess.open(scope.path_join(Collection.SESSION_FILE_NAME),FileAccess.WRITE);broken.store_string("{broken");broken.close()
 var before_failure:Dictionary=service.state()
 check(service.admit_entry("failed-participant",0,session_files)!=OK and service.state().is_empty(),"failed transaction blocks use until explicit reload/recovery")
 check(FileAccess.get_sha256(scope.path_join(Collection.FILE_NAME))==collection_sha and FileAccess.get_file_as_string(scope.path_join(Collection.SESSION_FILE_NAME))=="{broken","failed participant preserves collection and corrupt bytes")
 broken=FileAccess.open(scope.path_join(Collection.SESSION_FILE_NAME),FileAccess.WRITE);broken.store_string(original_session);broken.close()
 check(service.load_profile() and service.state()==before_failure,"repair/reload restores prior state without an entry debit")
 finish()
func finish()->void:
 print("ELEMENTS S25 COLLECTION: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
