extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Common=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Store=preload("res://shared/util/profile_json.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("Shared Elements account migration"):AudioMgr.request_quit(2);return
 run.call_deferred()
func prepare_profile(label:String)->void:
 ProfileMgr.create_profile(label,"res://icons_tcg/data/test/test_player_deck.tres")
 var original=preload("res://mods/iconic_elements/scripts/catalog.gd").new();original.rebuild(CardDatabase.get_all_cards())
 var common:=Common.new();common.configure(original);check(common.choose_starter(6)==OK,"existing common collection")
 check(CurrencyMgr.apply_currency_transaction(Common.CURRENCY_ID,"original-fixture",77,{},str(ProfileMgr.get_profile_id()))==OK,"existing shared Electrum")
func run()->void:
 var catalog:=Catalog.new()
 var captured:Dictionary=Catalog.plain(JSON.parse_string(FileAccess.get_file_as_string("res://mods/iconic_elements/tests/fixtures/s25_collection_wallet_v1.json")))
 for version in [1,2]:
  for boundary in 4:
   prepare_profile("Shared S25 v%d boundary %d"%[version,boundary])
   var scope:String=ProfileMgr.get_profile_dir();var legacy:Dictionary=captured.duplicate(true)
   if version==2:
    legacy.version=2;legacy.erase("electrum");legacy.currency_id=Collection.LEGACY_CURRENCY_ID;legacy.wallet_migration=Collection.MIGRATION_PREFIX+"a".repeat(64)
    for id:String in legacy.admissions:legacy.admissions[id]["currency_receipt"]=legacy.wallet_migration;legacy.admissions[id]["legacy_settled"]=legacy.receipts.has(id)
    CurrencyMgr.register_currency(Collection.LEGACY_CURRENCY_ID,{"name":"Old S25 Electrum"})
    check(CurrencyMgr.apply_currency_transaction(Collection.LEGACY_CURRENCY_ID,legacy.wallet_migration,1,{},str(ProfileMgr.get_profile_id()))==OK,"captured old shared-ledger wallet")
   check(Store.write(scope.path_join(Collection.FILE_NAME),legacy)==OK,"captured season data")
   var order:Array=[Collection.FILE_NAME,Common.FILE_NAME,CurrencyMgr.CURRENCY_FILE]
   var before:Dictionary={}
   for name:String in order:before[name]=Store.read(scope.path_join(name)).data
   var service:=Collection.new();service.configure(catalog)
   check(service.error.is_empty() and service.balance()==78,"join old balance without losing common funds: "+service.error)
   if not service.error.is_empty():continue
   check(service.score()==int(captured.score) and service.state().receipts==captured.receipts,"common score and exact old receipts preserved")
   check(Collection.LEGACY_CURRENCY_ID not in CurrencyMgr.account_ids(),"old currency is archived rather than another live tracker")
   var after:Dictionary={}
   for name:String in order:after[name]=Store.read(scope.path_join(name)).data
   for name:String in order:check(Store.write(scope.path_join(name),before[name])==OK,"restore before image "+name)
   for index in boundary:check(Store.write(scope.path_join(order[index]),after[order[index]])==OK,"stage completed replacement "+str(index))
   var journal:Dictionary={"version":1,"files":after,"order":order,"checksum":Store._checksum(after),"before_files":before,"before_checksum":Store._checksum(before)}
   check(Store.write(scope.path_join(Store.JOURNAL),journal)==OK,"interrupted shared-account transaction")
   var recovered:=Collection.new();recovered.configure(catalog)
   check(recovered.error.is_empty() and recovered.balance()==78 and recovered.score()==int(captured.score),"all interrupted replacement boundaries recover once: "+recovered.error)
   var hashes:Dictionary={}
   for name:String in order:hashes[name]=FileAccess.get_sha256(scope.path_join(name))
   check(recovered.load_profile() and recovered.balance()==78,"repeat load cannot credit again")
   for name:String in order:check(hashes[name]==FileAccess.get_sha256(scope.path_join(name)),"repeat load is byte stable "+name)
 # A missing old ledger receipt is corruption; the migration must not manufacture it.
 prepare_profile("Shared wallet corruption")
 var broken:Dictionary=captured.duplicate(true);broken.version=2;broken.erase("electrum");broken.currency_id=Collection.LEGACY_CURRENCY_ID;broken.wallet_migration=Collection.MIGRATION_PREFIX+"b".repeat(64)
 for id:String in broken.admissions:broken.admissions[id]["currency_receipt"]=broken.wallet_migration;broken.admissions[id]["legacy_settled"]=broken.receipts.has(id)
 var path:String=ProfileMgr.get_profile_path(Collection.FILE_NAME);Store.write(path,broken)
 var before_sha:String=FileAccess.get_sha256(path);var money_sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE))
 var refused:=Collection.new();refused.configure(catalog)
 check(not refused.error.is_empty() and refused.state().is_empty(),"missing old ledger receipt blocks mutation")
 check(before_sha==FileAccess.get_sha256(path) and money_sha==FileAccess.get_sha256(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE)),"corrupt participants are byte preserved")
 print("ELEMENTS S25 ACCOUNT: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
