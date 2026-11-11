extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Store=preload("res://shared/util/profile_json.gd")
const LEGACY="res://mods/iconic_elements/tests/fixtures/s25_collection_wallet_v1.json"
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 shared account and migration"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 var catalog:=Catalog.new()
 if not catalog.error.is_empty():check(false,catalog.error);finish();return
 var legacy:Dictionary=Catalog.plain(JSON.parse_string(FileAccess.get_file_as_string(LEGACY)))
 check(legacy.version==1 and legacy.electrum==1 and legacy.admissions.size()==2 and legacy.receipts.size()==1,"real schema-one fixture retains its captured wallet and match receipts")
 for boundary in 3:
  ProfileMgr.create_profile("S25 Wallet Boundary %d"%boundary,"res://icons_tcg/data/test/test_player_deck.tres")
  CurrencyMgr.register_currency("iconic_elements:electrum",{"name":"Electrum"})
  check(CurrencyMgr.apply_currency_transaction("iconic_elements:electrum","original-fixture",77,{},str(ProfileMgr.get_profile_id()),false,"Original fixture","iconic_elements")==OK,"prepare independent Original account")
  var scope:String=ProfileMgr.get_profile_dir()
  check(Store.write(scope.path_join(Collection.FILE_NAME),legacy)==OK,"prepare captured schema-one wallet")
  var before_currency:Dictionary=Catalog.plain(Store.read(scope.path_join("currency.json")).data)
  var service:=Collection.new();service.configure(catalog)
  check(service.error.is_empty() and service.state().version==2 and service.balance()==1,"migrate exact legacy balance through shared account: "+service.error)
  var state:Dictionary=service.state()
  check(not state.has("electrum") and state.currency_id==Collection.CURRENCY_ID,"schema two has no shadow wallet")
  var original_owned:Dictionary=state.owned.duplicate(true)
  for id:String in state.owned:
   if int(catalog.cards[id].code) in catalog.RESOURCE_CODES:original_owned.erase(id)
  var original_decks:Array=state.decks.duplicate(true)
  for deck:Dictionary in original_decks:deck.cards=deck.cards.filter(func(id:String)->bool:return int(catalog.cards[id].code) not in catalog.RESOURCE_CODES)
  check(original_owned==legacy.owned and original_decks==legacy.decks and state.history==legacy.history and state.receipts==legacy.receipts and state.score==legacy.score,"migration preserves every existing card/deck/history/score identity alongside the starter resource allowance")
  for id:String in state.admissions:
   check(state.admissions[id].currency_receipt==state.wallet_migration and state.admissions[id].legacy_settled==legacy.receipts.has(id),"legacy admission binds the one migration receipt")
  var after_currency:Dictionary=Catalog.plain(Store.read(scope.path_join("currency.json")).data)
  var source_account:Dictionary=after_currency.custom_currencies[Collection.CURRENCY_ID]
  check(source_account.balance==1 and source_account.transactions.size()==2 and source_account.transactions.has(state.wallet_migration) and source_account.transactions.has("iconic_elements_s25:starter-resources:v1"),"migration credits once and separately records the zero-currency resource allowance")
  var histories:Array=CurrencyMgr.get_currency_history(Collection.CURRENCY_ID)
  check(histories.size()==2 and histories[0].opening and histories[1].score_delta==1 and histories[1].game_id=="iconic_elements","history records an opening migration without inventing past individual transactions")
  var existing:Dictionary=after_currency.duplicate(true);existing.custom_currencies.erase(Collection.CURRENCY_ID)
  check(existing==before_currency and CurrencyMgr.get_currency("iconic_elements:electrum")==77,"migration preserves every existing Original/core account")
  # Recreate each interruption boundary using the actual successful before/after images.
  var after_files:Dictionary={Collection.FILE_NAME:state,"currency.json":after_currency}
  var before_files:Dictionary={Collection.FILE_NAME:legacy,"currency.json":before_currency}
  check(Store.write(scope.path_join(Collection.FILE_NAME),legacy)==OK and Store.write(scope.path_join("currency.json"),before_currency)==OK,"stage exact before images")
  var order:Array=[Collection.FILE_NAME,"currency.json"]
  for index in boundary:check(Store.write(scope.path_join(order[index]),after_files[order[index]])==OK,"stage completed replacement %d"%index)
  var journal:Dictionary={"version":1,"files":after_files,"order":order,"checksum":Store._checksum(after_files),"before_files":before_files,"before_checksum":Store._checksum(before_files)}
  check(Store.write(scope.path_join(Store.JOURNAL),journal)==OK,"stage interrupted migration journal")
  var recovered:=Collection.new();recovered.configure(catalog)
  check(recovered.error.is_empty() and recovered.balance()==1 and recovered.state()==state and not FileAccess.file_exists(scope.path_join(Store.JOURNAL)),"recover migration replacement boundary %d exactly once: %s"%[boundary,recovered.error])
  check(recovered.load_profile() and recovered.balance()==1 and CurrencyMgr.get_currency_history(Collection.CURRENCY_ID).size()==2,"repeated migration load does not credit or append history again")
 # A conflicting pre-existing account must never be added to the legacy balance.
 ProfileMgr.create_profile("S25 Wallet Conflict","res://icons_tcg/data/test/test_player_deck.tres")
 CurrencyMgr.register_currency(Collection.CURRENCY_ID,{"name":"S25 Electrum","symbol_overlay":"e"})
 check(CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID,"existing-account",3,{},str(ProfileMgr.get_profile_id()))==OK,"prepare conflicting account")
 var scope:String=ProfileMgr.get_profile_dir();check(Store.write(scope.path_join(Collection.FILE_NAME),legacy)==OK,"prepare conflicting legacy document")
 var before_collection:String=FileAccess.get_sha256(scope.path_join(Collection.FILE_NAME));var before_currency:String=FileAccess.get_sha256(scope.path_join("currency.json"))
 var conflict:=Collection.new();conflict.configure(catalog)
 check(conflict.state().is_empty() and not conflict.error.is_empty() and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==3,"conflicting legacy/account authority blocks use")
 check(FileAccess.get_sha256(scope.path_join(Collection.FILE_NAME))==before_collection and FileAccess.get_sha256(scope.path_join("currency.json"))==before_currency,"conflict preserves both exact documents")
 # Account-only receipts cannot manufacture missing collection/session participants.
 ProfileMgr.create_profile("S25 Account Participant","res://icons_tcg/data/test/test_player_deck.tres")
 var current:=Collection.new();current.configure(catalog);check(current.choose_starter(4)==OK,"prepare schema-two account participant fixture")
 var snapshot:Dictionary=current.state()
 check(CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID,Collection.ENTRY_PREFIX+"orphan",0,{},str(ProfileMgr.get_profile_id()))==OK,"prepare orphan account-only entry receipt")
 check(current.admit_entry("orphan",0,{Collection.SESSION_FILE_NAME:{"fixture":"orphan"}})==ERR_INVALID_DATA and current.state()==snapshot,"orphan account receipt cannot acknowledge unwritten participant documents")
 finish()
func finish()->void:
 print("ELEMENTS S25 ACCOUNT: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
