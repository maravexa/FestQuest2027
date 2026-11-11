extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Session=preload("res://mods/iconic_elements/scripts/seasons/s25_session.gd")
const JSONStore=preload("res://shared/util/profile_json.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 process restart"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 var phase:=""
 for arg:String in OS.get_cmdline_user_args():
  if arg.begins_with("--s25-restart="):phase=arg.trim_prefix("--s25-restart=")
 if phase=="prepare":ProfileMgr.create_profile("S25 Restart Test","res://icons_tcg/data/test/test_player_deck.tres")
 check(ProfileMgr.has_profile(),"process owns isolated saved profile")
 if not ProfileMgr.has_profile():finish();return
 var frozen:Dictionary={}
 for arg:String in OS.get_cmdline_user_args():
  if not arg.begins_with("--s25-retained="):continue
  var sha:String=arg.trim_prefix("--s25-retained=")
  var index:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Catalog.BackendScript.INDEX_PATH))
  var record:Dictionary=index.get("retained",{}).get(sha,{})
  if not Catalog.BackendScript.valid_record(record,Catalog.BackendScript.platform_key()):check(false,"retained compatibility artifact is required");finish();return
  frozen={"catalog_id":record.catalog_id,"protocol_version":record.protocol_version,"origin_artifact_sha256":sha,"rules_revision":record.rules_revision,"source_digest":record.source_digest,"content_digest":record.content_digest}
 var catalog:=Catalog.new(frozen);var collection:=Collection.new();collection.configure(catalog)
 if phase=="prepare":check(collection.choose_starter(4)==OK,"prepare owned starter")
 var session:=Session.new()
 check(session.configure(catalog,collection),"load valid season session: "+session.error)
 var state_path:String=ProfileMgr.get_profile_path("s25_restart_test.json")
 if phase=="prepare":
  var engine:=Match.new(frozen);var deck:Dictionary=collection.active_deck()
  check(engine.start(catalog.cards,[deck.cards,catalog.starter_deck(2)],[0,0],73,0),"prepare native match")
  engine.configure_level(catalog.level_definitions()[0])
  check(session.begin(engine,0),"prepare atomic admission")
  for index in 34:
   check(engine.ai_step(),"prepare normal move %d"%index)
   check(session.save(engine),"prepare checkpoint %d"%index)
  var expected:Dictionary={"match_id":engine.match_id,"state_digest":Match._digest(engine.native_state()),"balance":collection.balance(),"owned":collection.state().owned,"receipt_count":collection.state().receipts.size()}
  check(JSONStore.write(state_path,expected)==OK,"save independent test expectations")
 elif phase=="recover":
  check(session.has_active(),"fresh process finds active saved run")
  var before:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(Session.FILE_NAME))
  var canceled:Dictionary=await session.restore_async(func()->bool:return false)
  check(not canceled.get("ok",false) and FileAccess.get_sha256(ProfileMgr.get_profile_path(Session.FILE_NAME))==before,"cancel preserves durable session")
  var calls:=[0]
  canceled=await session.restore_async(func()->bool:calls[0]+=1;return calls[0]<8)
  check(not canceled.get("ok",false) and calls[0]>=8 and FileAccess.get_sha256(ProfileMgr.get_profile_path(Session.FILE_NAME))==before,"cancel during chunk/replay yields preserves save")
  var restored:Dictionary=await session.restore_async()
  check(restored.get("ok",false),"fresh process verifies frozen native replay: "+str(restored.get("error","")))
  if restored.get("ok",false):
   var expected:Dictionary=Catalog.plain(JSONStore.read(state_path).data)
   var engine:RefCounted=restored.match
   check(engine.match_id==expected.match_id and Match._digest(engine.native_state())==expected.state_digest,"fresh process retains exact identity/state")
   check(collection.balance()==int(expected.balance) and collection.state().owned==expected.owned and collection.state().receipts.size()==int(expected.receipt_count),"replay does not grant ownership or pay rewards")
   var portable:Dictionary=engine.export_recovery().payload
   portable.identity.origin_artifact_sha256="a".repeat(64)
   var simulation:Dictionary=Match.new().restore_recovery(portable)
   check(simulation.get("ok",false) and simulation.match.export_recovery().payload.identity==portable.identity,"compatible local bytes retain foreign originating identity (simulated portability)")
   check(engine.ai_step() and session.save(engine),"resumed match appends to its existing immutable history")
   expected.state_digest=Match._digest(engine.native_state());check(JSONStore.write(state_path,expected)==OK,"update independent expectation")
 elif phase=="settle":
  var restored:Dictionary=session.restore()
  check(restored.get("ok",false),"second restart restores appended checkpoint")
  if restored.get("ok",false):
   var engine:RefCounted=restored.match
   check(engine.disconnect_side(1) and session.settle(engine),"native terminal result settles after restart")
   var expected:Dictionary=Catalog.plain(JSONStore.read(state_path).data);expected.balance=collection.balance();expected.receipt_count=collection.state().receipts.size()
   check(JSONStore.write(state_path,expected)==OK,"save settled expectation")
 elif phase=="receipt":
  var expected:Dictionary=Catalog.plain(JSONStore.read(state_path).data)
  check(not session.has_active() and session.document.status=="settled","third restart cannot resurrect retired run")
  check(collection.balance()==int(expected.balance) and collection.state().receipts.size()==int(expected.receipt_count) and collection.state().receipts.has(expected.match_id),"third restart retains exactly one payout receipt")
  check(not session.restore().get("ok",false),"retired replay is not resumable")
  ProfileMgr.create_profile("Other S25 Profile","res://icons_tcg/data/test/test_player_deck.tres")
  check(not session.current() and not session.abandon(),"old session cannot write after profile switch")
  var other:=Collection.new();other.configure(catalog)
  check(other.needs_starter() and other.balance()==0 and other.state().owned.is_empty(),"new profile cannot inherit S25 ownership or money")
 else:check(false,"unknown restart phase")
 finish()
func finish()->void:
 print("ELEMENTS S25 RESTART: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
