extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Bridge=preload("res://mods/iconic_elements/scripts/seasons/s25_network_bridge.gd")
var session:MultiplayerSession
var bridge:Node
var catalog:RefCounted
var role_name:=""
var scenario:="duel"
var failures:=0
var rejections:=0
var disconnected:=false
var connections:=0
var departures:=0
var sync_failures:=0
var config_seen:Dictionary={}
func _ready()->void:run.call_deferred()
func check(ok:bool,label:String)->void:
 print(("PASS: " if ok else "FAIL: ")+label)
 if not ok:failures+=1
func wait_for(predicate:Callable,seconds:float=12)->bool:
 var deadline:int=Time.get_ticks_msec()+int(seconds*1000)
 while Time.get_ticks_msec()<deadline:
  if predicate.call():return true
  await get_tree().create_timer(.02).timeout
 check(false,"Timed out waiting for network state");return false
func run()->void:
 for arg:String in OS.get_cmdline_user_args():
  if arg.begins_with("--ie-role="):role_name=arg.trim_prefix("--ie-role=")
  if arg.begins_with("--ie-case="):scenario=arg.trim_prefix("--ie-case=")
 catalog=Catalog.new();check(catalog.error.is_empty(),"sealed local catalogue")
 if not catalog.error.is_empty():finish();return
 session=MultiplayerSession.new();session.name=MultiplayerSession.SESSION_NODE_NAME;session.mod_identity=Bridge.identity(catalog)
 if role_name=="host" and scenario=="reverse_mismatch":session.mod_identity={}
 if role_name!="host" and scenario=="mismatch":session.mod_identity={}
 if role_name!="host" and scenario=="wrong_version":session.mod_identity.content_digest="0".repeat(64)
 get_tree().root.add_child(session)
 multiplayer.peer_connected.connect(func(_id:int)->void:connections+=1)
 multiplayer.peer_disconnected.connect(func(_id:int)->void:departures+=1)
 session.match_starting.connect(start_match)
 session.connection_failed.connect(func(reason:String)->void:
  check(reason.contains("Different game rules"),"mismatched season/content rejected before role admission");rejections+=1)
 session.server_disconnected.connect(func()->void:disconnected=true)
 var deck:Array=catalog.starter_deck(4 if role_name=="host" else 2)
 if role_name=="host":
  check(session.host_game("S25 test","Host",deck,0)==OK,"ENet host with Chroma mark")
  session.discovery.stop();print("ICONIC_ELEMENTS_HOST_READY")
  if scenario in ["mismatch","wrong_version","reverse_mismatch"]:
   await wait_for(func()->bool:return connections>0);await wait_for(func()->bool:return departures>0)
   check(session.lobby_roster.size()==1,"incompatible peer never obtains a role")
  elif await wait_for(func()->bool:return session.has_player_slot_filled()):
   session.start_match()
   if await wait_for(func()->bool:return is_instance_valid(bridge) and not bridge._sent_catalog.is_empty()):
    if scenario in ["forbidden_payload","forbidden_snapshot"]:
     var view:Dictionary=bridge.engine.view_for_side(1);var definitions:Dictionary={"illegal":{"id":"etg_v_1600"}}
     if scenario=="forbidden_snapshot":definitions={};view.s25_identity.content_digest="0".repeat(64)
     bridge._rpc_sync.rpc_id(int(config_seen.client_peer_id),definitions,view)
     await wait_for(func()->bool:return departures>0)
    elif scenario=="host_disconnect":
     await get_tree().create_timer(.5).timeout;session.leave()
    else:
     if await wait_for(func()->bool:return not bridge.presentation_pending()):
      if bridge.engine.turn==0:bridge.submit_action({"type":"end_turn"})
     await wait_for(func()->bool:return bridge.engine.winner==0,18)
     var terminal:int=bridge.engine.revision;bridge._process(120)
     check(bridge.engine.revision==terminal and bridge.engine.winner==0,"terminal result survives later clock/disconnect")
     await get_tree().create_timer(.4).timeout
 else:
  check(session.join_game("127.0.0.1",role_name=="spectator","Guest",deck,0,"",Constants.BUILD_VERSION,true)==OK,"ENet guest joins")
  if scenario in ["mismatch","wrong_version","reverse_mismatch"]:await wait_for(func()->bool:return rejections==1)
  elif scenario in ["forbidden_payload","forbidden_snapshot"]:
   await wait_for(func()->bool:return sync_failures==1)
   check(session.role==MultiplayerSession.Role.NONE,"invalid host view closes session without installing data")
  elif await wait_for(func()->bool:return is_instance_valid(bridge) and bridge.engine.players.size()==2):
   check(not config_seen.has("seed") and not config_seen.has("host_deck_ids") and not config_seen.has("client_deck_ids"),"viewer config omits both decks and seed")
   check(bridge.engine.players[0].hand.all(func(id:Variant)->bool:return id==""),"opponent hand hidden")
   check(bridge.engine.players.all(func(player:Dictionary)->bool:return player.deck.all(func(id:Variant)->bool:return id=="")),"all deck order hidden")
   check(not bridge.engine.recovery_capability().get("ok",false),"remote view has no save authority")
   if role_name=="spectator":
    check(bridge.engine.players[1].hand.all(func(id:Variant)->bool:return id==""),"spectator sees neither hand")
    var revision:int=bridge.engine.revision;bridge._rpc_action.rpc_id(1,{"type":"concede"},revision)
    await get_tree().create_timer(.3).timeout
    check(bridge.engine.revision==revision and bridge.engine.winner<0,"spectator commands cannot decide the match")
   elif scenario=="host_disconnect":
    await wait_for(func()->bool:return disconnected);check(bridge.engine.winner==-1,"host loss invents no result")
   elif scenario=="disconnect":session.leave()
   else:
    if scenario=="presentation":
     var revision:int=bridge.engine.revision
     bridge._rpc_action.rpc_id(1,{"type":"end_turn"},revision)
     await get_tree().create_timer(.2).timeout
     check(bridge.engine.revision==revision,"opening presentation barrier rejects actions")
     bridge.presentation_finished(revision)
    if await wait_for(func()->bool:return bridge.engine.turn==1 and not bridge.presentation_pending()):
     var revision:int=bridge.engine.revision
     bridge._rpc_action.rpc_id(1,{"type":"stance","source_uid":1,"stance":0},revision-1)
     await get_tree().create_timer(.05).timeout
     check(bridge.engine.revision==revision,"stale typed action preserves native state")
     bridge.submit_action({"type":"stance","source_uid":1,"stance":0})
     await get_tree().create_timer(.05).timeout
     check(bridge.engine.revision==revision,"illegal exact actor is rejected")
     if scenario=="spectator":
      print("ICONIC_ELEMENTS_SPECTATOR_HISTORY_READY")
      await wait_for(func()->bool:return session.lobby_roster.size()==3)
      await wait_for(func()->bool:return session.lobby_roster.size()==2)
     bridge.submit_action({"type":"concede"})
     await wait_for(func()->bool:return bridge.engine.winner==0)
 finish()
func start_match(config:Dictionary)->void:
 config_seen=config.duplicate(true)
 if role_name=="host":config.seed=12
 bridge=Bridge.new();bridge.name=Bridge.NODE_NAME
 check(bridge.configure(session,catalog,config),"matching sealed bridge configures: "+bridge.error)
 bridge.action_rejected.connect(func(_reason:String)->void:rejections+=1)
 bridge.sync_failed.connect(func(reason:String)->void:print("SYNC REJECT: "+reason);sync_failures+=1)
 bridge.state_changed.connect(func()->void:
  if not (scenario=="presentation" and role_name=="client" and bridge.engine.revision==0):bridge.presentation_finished(bridge.engine.revision)
  if role_name=="host" and bridge.engine.winner<0 and bridge.engine.turn==0 and bridge.engine.players[1].get("resigned",false):finish_resignation.call_deferred())
 get_tree().root.add_child(bridge)
 if role_name=="host":bridge.presentation_finished(bridge.engine.revision)
func finish()->void:
 if is_instance_valid(session):session.leave()
 if is_instance_valid(bridge):bridge.queue_free()
 if is_instance_valid(session):session.queue_free()
 await get_tree().create_timer(.15).timeout
 print("ICONIC_ELEMENTS_NETWORK %s %s: %s"%[scenario,role_name,"PASS" if failures==0 else "FAIL"])
 AudioMgr.request_quit(0 if failures==0 else 1)

func finish_resignation()->void:
 if await wait_for(func()->bool:return not bridge.presentation_pending()):
  bridge.submit_action({"type":"end_turn","discard_index":0 if bridge.engine.players[0].hand.size()>=8 else -1})
