extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Common=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle=preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Season=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Owned=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Backend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Session=preload("res://mods/iconic_elements/scripts/seasons/s25_session.gd")
var failures:=0
var checks:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("Oracle extension and retained saves"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("Oracle extension retained","res://icons_tcg/data/test/test_player_deck.tres")
 var original:=Catalog.new();original.rebuild(CardDatabase.get_all_cards())
 var common:=Common.new();common.configure(original);check(common.choose_starter(6)==OK,"Original starter")
 var extensions:PackedStringArray=GDExtensionManager.get_loaded_extensions()
 var oracle:=Oracle.new();oracle.configure(original)
 check(oracle._season_catalog!=null and oracle._season_catalog._backend==null and GDExtensionManager.get_loaded_extensions()==extensions,"Oracle reads compiler-generated rewards without loading a season engine")
 var seed_value:=-1;var chosen_id:=""
 for candidate in 500:
  var rng:=RandomNumberGenerator.new();rng.seed=candidate
  var element:int=rng.randi_range(1,12);var pool:Array=oracle.eligible_cards(element,rng.randi_range(0,99)<3)
  if pool.is_empty():continue
  var id:String=pool[rng.randi_range(0,pool.size()-1)]
  if oracle.reward_card(id).get("season","")=="s25":seed_value=candidate;chosen_id=id;break
 check(seed_value>=0,"deterministic extension reward")
 if seed_value<0:finish();return
 check(oracle.claim(81000,seed_value).get("ok",false),"single daily Oracle awards S25")
 var frozen:Dictionary={}
 var index:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Backend.INDEX_PATH))
 for row:Dictionary in index.retained.values():
  if row.platform=="linux" and row.rules_revision=="0.7.4-Alpha" and row.content_digest=="0ce4d3067479c8d81fddf1a3458d77b6bbcb3fa6bc6df187f6a8bdb773e65cca":
   frozen={"catalog_id":row.catalog_id,"protocol_version":1,"origin_artifact_sha256":row.sha256,"rules_revision":row.rules_revision,"source_digest":row.source_digest,"content_digest":row.content_digest};break
 check(not frozen.is_empty(),"previous code37 engine remains installed")
 var retained:=Season.new(frozen)
 check(retained.error.is_empty() and retained.backend_identity().content_digest==frozen.content_digest,"an old engine can still load after visiting Oracle: "+retained.error)
 if not retained.error.is_empty():finish();return
 var collection:=Owned.new();collection.configure(retained)
 var granted:int=collection.owned_count(chosen_id)
 check(granted>0 and collection.choose_starter(3)==OK and collection.owned_count(chosen_id)>=granted,"choosing a starter preserves earlier Oracle awards")
 var deck:Dictionary=collection.active_deck();var engine:=Match.new(frozen)
 check(engine.start(retained.cards,[deck.cards,retained.starter_deck(2)],[int(deck.mark),4],73,0),"old frozen match starts")
 engine.configure_level(retained.level_definitions()[0])
 var session:=Session.new();check(session.configure(retained,collection) and session.begin(engine,0),"old frozen session admission")
 check(engine.ai_step() and session.save(engine),"old frozen session saves native progress")
 var path:String=ProfileMgr.get_profile_path(Session.FILE_NAME);var before:String=FileAccess.get_sha256(path);var digest:String=engine._digest(engine.native_state())
 var second:=Oracle.new();second.configure(original)
 check(second.claim(81001,seed_value).get("ok",false),"Oracle remains usable while the old engine is loaded")
 check(before==FileAccess.get_sha256(path),"Oracle does not rewrite the active session")
 var restored:Dictionary=await session.restore_async(func()->bool:return true)
 check(restored.get("ok",false) and restored.match._digest(restored.match.native_state())==digest,"unchanged frozen session replays exactly after an Oracle reward")
 ModLoader.set_mod_enabled("iconic_elements_s25",false)
 var disabled:=Oracle.new();disabled.configure(original)
 check(disabled.current_fortune().get("card_id")==chosen_id,"saved S25 fortune remains readable after disabling the mod")
 check(disabled.eligible_cards(6,false).all(func(id:String)->bool:return disabled.reward_card(id).get("season","")!="s25"),"disabled extension adds no new rewards")
 finish()
func finish()->void:
 print("ELEMENTS ORACLE EXTENSION: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
