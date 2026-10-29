extends Node
const Collection=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Menu=preload("res://mods/iconic_elements/scripts/menu.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures:=0
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func _ready():
 if not Guard.require_isolated("Quantum campaign"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 ProfileMgr.create_profile("Quantum succession", "res://icons_tcg/data/test/test_player_deck.tres")
 ModLoader.set_mod_enabled("iconic_elements",true)
 var collection=Collection.new();collection.configure(TCGModContext.elements_catalog());check(collection.choose_starter(6)==OK,"starter")
 CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID,"quantum-fixture",1000,{},str(ProfileMgr.get_profile_id()))
 MiniGameSettings.set_video(&"tcg",&"animation_speed",2)
 var menu=Menu.new();add_child(menu)
 for i in 8:await get_tree().process_frame
 for game in 2:
  MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",0 if game==0 else 3)
  var foe=menu.catalog.deck_definition("etg_deck_ai3_10");foe.level=menu.catalog.level_definitions()[3].duplicate(true);foe.level.deck_name="Quantum"
  menu._start_level(3,foe)
  check(menu._overlay!=null,"real Level 3 campaign mounts")
  if menu._overlay==null:break
  var m=menu.match_state;var board=menu._overlay;var start=Time.get_ticks_msec();var actions=0;var checkpoint=start
  while m.winner<0 and Time.get_ticks_msec()-start<300000 and actions<1000:
   await get_tree().process_frame
   if m.turn==0 and not menu._play_pending and not board.is_presenting_actions():
    if not m.ai_step(0):m.end_turn(0,0 if m.players[0].hand.size()>=8 else -1)
    actions+=1;board.refresh()
    if m.winner>=0:
     menu._reward_flow.settle();menu._show_results.call_deferred()
    else:menu._begin_ai_if_needed()
   if Time.get_ticks_msec()-checkpoint>20000:
    print("QUANTUM_PROGRESS|game=",game+1,"|revision=",m.revision,"|turn=",m.turn,"|pending=",menu._play_pending);checkpoint=Time.get_ticks_msec()
  check(m.winner>=0,"successive Quantum campaign reaches natural terminal state")
  if m.winner<0:
   board.recover_presentation("test deadline");print("QUANTUM_INCOMPLETE|",m.revision);break
  var wait_start=Time.get_ticks_msec()
  while menu._overlay==board and Time.get_ticks_msec()-wait_start<20000:await get_tree().process_frame
  check(menu._overlay!=board and menu._results_shown,"real result screen replaces settled battle")
  var balance=CurrencyMgr.get_currency(Collection.CURRENCY_ID)
  menu._reward_flow.settle();check(CurrencyMgr.get_currency(Collection.CURRENCY_ID)==balance,"reward settlement idempotent")
  print("QUANTUM_COMPLETE|game=",game+1,"|winner=",m.winner,"|revision=",m.revision,"|ms=",Time.get_ticks_msec()-start)
  menu._close_overlay()
  for i in 8:await get_tree().process_frame
  check(menu._overlay==null and not menu._play_pending,"return to campaign clears AI owner")
 menu.queue_free();await get_tree().process_frame
 print("QUANTUM CAMPAIGN: ",failures," failures");AudioMgr.request_quit(0 if failures==0 else 1)
