extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures:=0
var board:Control
var frame_ms:Array=[]
var tick:=0
var particles:=0
var heard:Array=[]
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func _process(_delta):
 var now:=Time.get_ticks_usec()
 if is_instance_valid(board):
  if tick>0:frame_ms.append(float(now-tick)/1000.0)
  particles=maxi(particles,board._ability_tracers._particle_effects.size())
 tick=now
func _ready():
 if not Guard.require_isolated("Chain AV"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var deck:Array=[];deck.resize(40);deck.fill("etg_v_1600")
 AudioMgr.sfx_started.connect(func(id,_stream,_voice):heard.append(str(id)))
 print("CHAIN_HARDWARE|",OS.get_processor_name(),"|",RenderingServer.get_video_adapter_name())
 for side in [0,1]:
  for quality in [0,1,3]:
   MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",quality)
   var model=Match.new();check(model.start(catalog.cards,[deck,deck],[6,6],97,side),"start")
   model.sandbox_edit({"operation":"player","side":side,"hp":60,"max_hp":100})
   for i in 23:
    check(model.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":i,"code":1901}),"spawn Dragonfly")
    var uid:int=model.players[side].creatures[i].uid
    check(model.sandbox_edit({"operation":"edit_card","uid":uid,"poison":1 if i%3==0 else 0,"frozen":1 if i%3==1 else 0}),"status control")
   for code in [1510,1207,1215]:check(model.sandbox_edit({"operation":"spawn","side":side,"zone":"permanent","code":code}),"permanent control")
   var view=Battle.new();view.configure(catalog,model,side,true);add_child(view)
   await get_tree().process_frame;await view.wait_for_presentations()
   frame_ms.clear();tick=0;particles=0;heard.clear();board=view
   check(model.end_turn(side,0),"real end turn")
   var events:Array=model.events.filter(func(e):return str(e.get("presentation_id","")).begins_with(str(model.revision)+":"))
   view.refresh();await get_tree().process_frame;await view.wait_for_presentations()
   board=null;frame_ms.sort()
   check(particles==0 if quality==0 else particles>0,"particle quality")
   check(heard.has("elements_private/2475"),"natural death cue")
   check(heard.has("elements_private/2413"),"natural thaw cue")
   print("CHAIN_AV|side=",side,"|quality=",quality,"|events=",events.size(),"|particles=",particles,"|sounds=",heard,"|frames=",frame_ms.size(),"|p95_ms=",frame_ms[int(frame_ms.size()*.95)] if not frame_ms.is_empty() else 0)
   var f=FileAccess.open(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/chain-%d-%d.json"%[side,quality],FileAccess.WRITE);f.store_string(JSON.stringify(events,"\t"));f.close()
   view.queue_free();await get_tree().process_frame
 print("CHAIN AV: ",failures," failures")
 AudioMgr.request_quit(0 if failures==0 else 1)
