extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Board=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures:=0
var measuring:=false
var frame_ms:Array=[]
var frame_tick:=0
func _process(_delta):
 var now:=Time.get_ticks_usec()
 if measuring and frame_tick>0:frame_ms.append(float(now-frame_tick)/1000.0)
 frame_tick=now
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func _ready():
 if not Guard.require_isolated("Contributor board"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var deck:Array=[];deck.resize(40);deck.fill("etg_v_1600")
 print("PERFORMANCE_HARDWARE|",OS.get_name(),"|",OS.get_processor_name(),"|",RenderingServer.get_video_adapter_name())
 for side in [0,1]:
  for quality in [0,1,3,3,3]:
   MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",quality)
   var model=Match.new();check(model.start(catalog.cards,[deck,deck],[6,6],97,side),"start")
   check(model.sandbox_edit({"operation":"spawn","side":side,"zone":"shield","code":1812}),"Hope")
   for i in 22:check(model.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":i,"code":3801}),"Ray")
   check(model.sandbox_edit({"operation":"spawn","side":side,"zone":"hand","code":3801}),"Ray in hand")
   check(model.sandbox_edit({"operation":"quanta","side":side,"element":8,"value":75}),"Light for cast")
   var board=Board.new();board.configure(catalog,model,side,true);add_child(board)
   await get_tree().process_frame;await board.wait_for_presentations()
   var prior_hp=int(model.players[side].hp);var prior_quanta=model.players[side].quanta.duplicate(true)
   var index=-1
   for i in model.players[side].hand_cards.size():
    if int(model.players[side].hand_cards[i].code)==3801:index=i
   var expected_light=int(prior_quanta[8])-int(model.players[side].hand_cards[index].cost) if index>=0 else -1
   check(index>=0 and model.play(side,index),"play last Ray")
   var links=model.events.filter(func(e):return e.type=="contributor" and str(e.presentation_id).begins_with(str(model.revision)+":"))
   check(links.size()==23,"exact full-board Hope contributors")
   check(int(model.players[side].shield.block)==23,"live Hope block")
   check(model.players[side].hp==prior_hp and int(model.players[side].quanta[8])==expected_light,"derived explanation repeats no side effects")
   frame_ms.clear();measuring=true;frame_tick=0
   var started=Time.get_ticks_msec();board.refresh()
   var arrows:=0
   var particles:=0
   var captured:=false
   var causal_ms:=-1
   while Time.get_ticks_msec()-started<10000:
    await get_tree().process_frame
    arrows=maxi(arrows,board._ability_tracers._arrows.size())
    particles=maxi(particles,board._ability_tracers._particle_effects.size())
    if arrows>=23:
     check(int(board._unit_controls[int(model.players[side].shield.uid)].data.block)==23,"displayed Hope updates at calculation arrival")
    if not captured and arrows>=23 and DisplayServer.get_name()!="headless" and OS.get_environment("PARITY_PERFORMANCE")!="1":
     captured=true
     await RenderingServer.frame_post_draw
     get_viewport().get_texture().get_image().save_png(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/contributors-%d-%d.png"%[side,quality])
    if not board.is_presenting_actions() and causal_ms<0:causal_ms=Time.get_ticks_msec()-started
    # Measure rendered cosmetic frames independently of the new causal boundary.
    if not board.is_presenting_actions() and not board._combat_effects_active():break
   check(arrows==23,"full-board fan-out begins together at calculation arrival")
   check(particles==0 if quality==0 else particles>0,"quality governs native emitters")
   await board.wait_for_presentations()
   print("CONTRIBUTOR_BOARD|side=",side,"|quality=",quality,"|links=",links.size(),"|arrows=",arrows,"|emitters=",particles,"|causal_ms=",causal_ms,"|duration_ms=",Time.get_ticks_msec()-started)
   measuring=false;frame_ms.sort()
   if not frame_ms.is_empty():
    print("FRAME_TIME|side=",side,"|quality=",quality,"|n=",frame_ms.size(),"|p50=",frame_ms[int(frame_ms.size()*.5)],"|p95=",frame_ms[int(frame_ms.size()*.95)],"|max=",frame_ms[-1],"|target_p95_ms=33.334")
    check(float(frame_ms[int(frame_ms.size()*.95)])<=33.334,"full-board p95 meets provisional 30fps desktop budget")
   var before_empty=model.players.duplicate(true)
   for creature:Dictionary in model.players[side].creatures.duplicate():
    check(model.sandbox_edit({"operation":"remove","uid":int(creature.uid)}),"remove contributor")
   model._record_derived_contributors(before_empty)
   var zero_updates=model.events.filter(func(e):return e.get("semantic", "")=="derived_stat_changed" and str(e.presentation_id).begins_with(str(model.revision)+":"))
   check(zero_updates.size()==1 and int(zero_updates[0].state_after.block)==0,"zero contributors still emits captured derived state")
   board.refresh();await get_tree().process_frame;await board.wait_for_presentations()
   check(int(board._unit_controls[int(model.players[side].shield.uid)].data.block)==0,"display clears Hope when last contributor disappears")
   board.queue_free();await get_tree().process_frame
 print("CONTRIBUTOR BOARD: %d failures"%failures)
 AudioMgr.request_quit(0 if failures==0 else 1)
