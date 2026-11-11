extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Session=preload("res://mods/iconic_elements/scripts/seasons/s25_session.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 session"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 Session Test","res://icons_tcg/data/test/test_player_deck.tres")
 var catalog:=Catalog.new()
 if not catalog.error.is_empty():check(false,catalog.error);finish();return
 var collection:=Collection.new();collection.configure(catalog)
 check(collection.choose_starter(4)==OK,"select an independent owned starter")
 var session:=Session.new()
 check(session.configure(catalog,collection) and not session.has_active(),"new profile has no S25 session")
 var engine:=Match.new();var deck:Dictionary=collection.active_deck()
 check(engine.start(catalog.cards,[deck.cards,catalog.starter_deck(2)],[0,0],73,0),"start legal season challenge")
 engine.configure_level(catalog.level_definitions()[0])
 check(session.begin(engine,0) and session.has_active(),"atomic admission retains replay and entry receipt: "+session.error)
 if not session.has_active():finish();return
 var stale:=Session.new();check(stale.configure(catalog,collection),"second session can inspect current disk state")
 for index in 38:
  if engine.winner>=0:break
  check(engine.ai_step(),"normal typed move before checkpoint %d"%index)
  check(session.save(engine),"incremental durable checkpoint %d: %s"%[index,session.error])
 check(session.document.payload.chunks.size()>=1 and session.document.payload.tail.size()<32,"sealed immutable chunks bound the mutable journal tail")
 check(not stale.save(engine),"stale session cannot overwrite a newer checkpoint")
 var restored:Dictionary=session.restore()
 check(restored.get("ok",false),"disk chunk replay restores authoritative state: "+str(restored.get("error","")))
 if restored.get("ok",false):
  check(Match._digest(restored.match.native_state())==Match._digest(engine.native_state()) and restored.match.match_id==engine.match_id,"resume retains exact state and match identity")
  engine=restored.match
 var before:int=collection.balance()
 engine.winner=0
 check(not session.settle(engine) and collection.balance()==before,"mutable presentation winner cannot authorize settlement")
 engine.winner=int(engine.native_state().winner)
 check(engine.disconnect_side(1),"terminal result follows native forfeit processing")
 check(engine.native_state().winner==0,"native result identifies player winner")
 var expected:Dictionary=Policy.reward(0,int(engine.native_state().players[0].hp),int(engine.native_state().players[0].max_hp),true)
 check(session.settle(engine) and not session.has_active() and collection.balance()==before+int(expected.electrum),"receipt and terminal session settle together: "+session.error)
 var snapshot:Dictionary=collection.state()
 check(session.settle(engine) and collection.state()==snapshot,"repeated result cannot credit twice")
 var reload_collection:=Collection.new();reload_collection.configure(catalog)
 var reload:=Session.new()
 var reloaded:bool=reload.configure(catalog,reload_collection)
 check(reloaded and reload.document.get("status")=="settled" and not reload.has_active(),"reload retains retirement and collection payout")
 check(not reload.restore().get("ok",false),"retired result cannot return as active")
 # Existing old chunks remain immutable when a new admitted run replaces its manifest.
 var prior_hash:String=str(session.document.payload.base.hash)
 var prior_path:String=ProfileMgr.get_profile_dir().path_join("active_sessions/iconic_elements_s25_chunks").path_join(engine.match_id).path_join(prior_hash+".json")
 var prior_sha:String=FileAccess.get_sha256(prior_path)
 var next:=Match.new();check(next.start(catalog.cards,[deck.cards,catalog.starter_deck(1)],[0,0],74,0),"prepare next challenge")
 next.configure_level(catalog.level_definitions()[0])
 check(reload.begin(next,0) and reload.abandon() and not reload.has_active(),"new run admission and explicit abandonment preserve distinct identities")
 check(FileAccess.get_sha256(prior_path)==prior_sha and not prior_sha.is_empty(),"previous run chunks remain intact")
 finish()
func finish()->void:
 print("ELEMENTS S25 SESSION: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
