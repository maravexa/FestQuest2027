extends Node
## Actual shared browser/lobby, sealed battle choices and friendly postgame in two OS processes.
const Controller=preload("res://mods/iconic_elements/scripts/seasons/s25_multiplayer.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Bridge=preload("res://mods/iconic_elements/scripts/seasons/s25_network_bridge.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var role_name:="host"
var failures:=0
var controller:Control
var closed:=false
func check(ok:bool,label:String)->void:
 print(("PASS: " if ok else "FAIL: ")+label)
 if not ok:failures+=1
func wait_for(predicate:Callable,seconds:float=20)->bool:
 var deadline:int=Time.get_ticks_msec()+int(seconds*1000)
 while Time.get_ticks_msec()<deadline:
  if predicate.call():return true
  await get_tree().create_timer(.02).timeout
 var detail:String=""
 if is_instance_valid(controller.bridge):detail=" rev=%d turn=%d pending=%s error=%s presenting=%s"%[controller.bridge.engine.revision,controller.bridge.engine.turn,str(controller.bridge.presentation_pending()),str(controller.bridge.error),str(controller.battle.is_presenting_actions()) if is_instance_valid(controller.battle) else "none"]
 check(false,"Timed out waiting for S25 production UI"+detail);return false
func ready_actions()->bool:
 return is_instance_valid(controller.bridge) and is_instance_valid(controller.battle) and not controller.bridge.presentation_pending() and not controller.battle.is_presenting_actions()
func _ready()->void:
 if not Guard.require_isolated("S25 LAN UI"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 for arg:String in OS.get_cmdline_user_args():
  if arg.begins_with("--ie-role="):role_name=arg.trim_prefix("--ie-role=")
 ProfileMgr.create_profile("S25 LAN "+role_name,"res://icons_tcg/data/test/test_player_deck.tres")
 var catalog:=Catalog.new();catalog.attach_checked_artwork()
 var collection:=Collection.new();collection.configure(catalog);check(collection.choose_starter(6)==OK,"owned S25 starter")
 var collection_sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(Collection.FILE_NAME));var currency_before:Dictionary=Catalog.plain(CurrencyMgr.serialize())
 var owned:Dictionary=collection.active_deck()
 controller=Controller.new();controller.configure(catalog,0,owned.cards);controller.deck_identity=owned
 controller.closed.connect(func()->void:closed=true);add_child(controller)
 await get_tree().process_frame;await get_tree().process_frame;await get_tree().process_frame
 check(controller.browser!=null,"S25 opens actual shared LAN browser")
 if controller.browser==null:finish();return
 check(controller.browser._player_pic() in owned.cards,"session portrait belongs to the sealed submitted deck")
 var bars:Array=controller.browser.get_children().filter(func(child:Node)->bool:return child is ProfileBar)
 check(bars.size()==1 and bars[0].get_script().resource_path.ends_with("s25_profile_bar.gd") and bars[0]._doubloon_count_label.text=="0","browser header reads S25 account and routes season tools")
 bars[0].activate_deck_button();await get_tree().process_frame
 check(is_instance_valid(controller._collection_overlay) and controller._collection_overlay.mode=="deck","LAN header opens owned S25 builder")
 controller._collection_overlay._request_close();await get_tree().process_frame;await get_tree().process_frame
 if role_name=="host":
  controller.browser._host_btn.pressed.emit();controller.session.discovery.stop()
  check(controller.lobby!=null and not controller.lobby._rules_btn.visible and not controller.lobby._tournament_btn.visible,"shared lobby excludes unrelated standard settings/tournament")
  controller.lobby._deck_btn.pressed.emit();await get_tree().process_frame
  check(controller.lobby._deck_popup is SavedDeckPickerPopup and controller.lobby._deck_popup._grid._entries.size()==1,"shared picker offers the owned S25 deck")
  controller.lobby._deck_popup.dismissed.emit();await get_tree().process_frame
  print("ICONIC_ELEMENTS_HOST_READY")
  if await wait_for(func()->bool:return controller.session.has_player_slot_filled()):
   controller.lobby._start_btn.pressed.emit()
   if await wait_for(func()->bool:return is_instance_valid(controller.battle)):
    var deadline:int=Time.get_ticks_msec()+60000
    while Time.get_ticks_msec()<deadline and controller.bridge.engine.winner<0:
     if controller.bridge.engine.turn==0 and ready_actions():controller.bridge.submit_action({"type":"end_turn","discard_index":0 if controller.bridge.engine.players[0].hand.size()>=8 else -1})
     await get_tree().create_timer(.02).timeout
    check(controller.bridge.engine.winner==0,"native S25 result completes on host")
    await get_tree().create_timer(.4).timeout
 else:
  controller.browser._connect_to_server({"address":"127.0.0.1","name":"S25 test","build_info":true,"build_version":Constants.BUILD_VERSION,"mod":Bridge.identity(catalog)},false)
  if await wait_for(func()->bool:return is_instance_valid(controller.battle)):
   check(controller.battle.get_script().resource_path.ends_with("s25_battle_view.gd"),"guest uses typed S25 battle presenter")
   var typed:=false
   for attempt in 16:
    if not await wait_for(func()->bool:return controller.bridge.engine.winner>=0 or controller.bridge.engine.turn==1 and ready_actions()):break
    if controller.bridge.engine.winner>=0:break
    var unit:Dictionary={}
    for body:Dictionary in controller.bridge.engine.players[1].creatures:
     if body.get("native_activation",false) and body.get("can_activate",false):unit=body;break
    if not unit.is_empty():
     controller.battle._board_selected(1,int(unit.uid));await get_tree().process_frame
     var options:Array=controller.battle._choice_popup.find_children("*","Button",true,false).filter(func(button:Button)->bool:return button.text=="CHOOSE ABILITY TARGET")
     if not options.is_empty():
      print("S25 UI choosing native mage ability")
      var revision:int=controller.bridge.engine.revision;options[0].pressed.emit()
      controller.battle._target(0,-1)
      typed=await wait_for(func()->bool:return controller.bridge.engine.revision==revision+1)
      break
    var hand:Array=controller.bridge.engine.players[1].hand_cards;var played:=false
    for index in hand.size():
     if hand[index].get("can_play",false) and not hand[index].get("requires_target",false):
      print("S25 UI playing "+str(hand[index].id))
      var revision:int=controller.bridge.engine.revision;controller.battle._hand_selected(index)
      played=await wait_for(func()->bool:return controller.bridge.engine.revision==revision+1);break
    if played:await wait_for(ready_actions)
    controller.bridge.submit_action({"type":"end_turn","discard_index":0 if controller.bridge.engine.players[1].hand.size()>=8 else -1})
    await get_tree().create_timer(.04).timeout
   check(typed,"guest mage ability and exact target commit one host-authoritative native action over ENet")
   await wait_for(ready_actions);await get_tree().create_timer(.04).timeout
   controller.bridge.submit_action({"type":"concede"});await wait_for(func()->bool:return controller.bridge.engine.winner==0)
 if await wait_for(func()->bool:return is_instance_valid(controller.post_game)):
  check(controller.post_game is PostGameController and controller.post_game.visible,"shared friendly result screen")
  var id:int=controller.post_game.get_instance_id();controller._on_state_changed();controller._on_state_changed()
  check(controller.post_game.get_instance_id()==id,"terminal repeats never remount results")
  check(FileAccess.get_sha256(ProfileMgr.get_profile_path(Collection.FILE_NAME))==collection_sha and Catalog.plain(CurrencyMgr.serialize())==currency_before,"friendly LAN preserves all ownership, account and progression data")
  check(not FileAccess.file_exists(ProfileMgr.get_profile_path("iconic_elements_s25_session.json")),"LAN never creates campaign recovery authority")
  controller.post_game.back_requested.emit()
 else:controller._finish()
 check(closed,"postgame closes to owning menu");controller.queue_free();await get_tree().process_frame;await get_tree().process_frame
 check(get_tree().root.get_node_or_null("MpSession")==null and get_tree().root.get_node_or_null("IconicElementsBridge")==null and not multiplayer.has_multiplayer_peer(),"exit releases owned roots and ENet peer")
 finish()
func finish()->void:
 print("ICONIC_ELEMENTS_NETWORK ui_flow %s: %s"%[role_name,"PASS" if failures==0 else "FAIL"]);AudioMgr.request_quit(1 if failures else 0)
