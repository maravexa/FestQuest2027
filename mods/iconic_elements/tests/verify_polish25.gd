extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Timing=preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
class View:
 extends "res://mods/iconic_elements/scripts/battle_view.gd"
 var wipes:Array=[]
 func _spawn_quanta_wipe(parent:Control,point:Vector2,width:float,element:int,duration:float)->void:
  wipes.append({"us":Time.get_ticks_usec(),"element":element,"duration":duration})
  super._spawn_quanta_wipe(parent,point,width,element,duration)
var failures:=0
var checks:=0
var rows:Array=[]
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _ready():
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Polish25"):AudioMgr.request_quit(2);return
 run.call_deferred()
func settle(v):
 var start=Time.get_ticks_msec()
 while v.is_presenting_actions() and Time.get_ticks_msec()-start<15000:await get_tree().process_frame
 check(not v.is_presenting_actions(),"causal presentation remains bounded")
func run():
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards());var deck=[];deck.resize(40);deck.fill("etg_v_1600")
 for side in [0,1]:
  for speed in [0,1,2]:
   MiniGameSettings.set_video(&"tcg",&"animation_speed",speed)
   MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",3)
   var m=Match.new();check(m.start(c.cards,[deck,deck],[6,6],97,side),"native start")
   for slot in [0,1]:check(m.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":slot,"code":1503}),"Rustler fixture")
   m.sandbox_edit({"operation":"quanta","side":side,"element":8,"value":75})
   m.sandbox_edit({"operation":"quanta","side":side,"element":5,"value":0})
   var uid=int(m.players[side].creatures[0].uid);var other=int(m.players[side].creatures[1].uid)
   for rustler in m.players[side].creatures:check(m.sandbox_edit({"operation":"edit_card","uid":int(rustler.uid),"casts":1}),"ready Rustler fixture")
   var v=View.new();v.configure(c,m,side,true);add_child(v);await get_tree().process_frame;await settle(v)
   var heard=[];var listener=func(id,_s,_voice):heard.append(str(id))
   AudioMgr.sfx_started.connect(listener)
   var start=Time.get_ticks_usec()
   for i in 8:check(m.activate(side,uid),"natural rapid Rustler activation")
   v.refresh();await get_tree().process_frame;await settle(v)
   check(int(m.players[side].quanta[5])==16,"all eight actions change quanta immediately")
   check(int(v._visible_players[side].quanta[5])==16,"display catches every causal quanta value")
   var first=v.wipes.size()
   check(first==1,"rapid same-source burst admits one wipe")
   check(m.activate(side,other),"separate generator activation")
   v.refresh();await get_tree().process_frame;await settle(v)
   check(v.wipes.size()==2,"separate source remains visible")
   var gate=v._quanta_replay_seconds(Timing.duration(1.0))
   await get_tree().create_timer(gate+0.08).timeout
   check(v.wipes.size()==2,"no deferred replay backlog")
   check(m.activate(side,uid),"activation after prior fade")
   v.refresh();await get_tree().process_frame;await settle(v)
   check(v.wipes.size()==3,"readmit after mostly-finished cycle")
   check(heard.size()>=10,"audio actions were not throttled")
   check(v._admit_quanta_replay("replacement:old",Timing.duration()),"old identity")
   check(v._admit_quanta_replay("replacement:new",Timing.duration()),"replacement identity independent")
   MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",0)
   await get_tree().process_frame
   check(v._quanta_replay_until.is_empty(),"quality change clears replay state")
   check(m.activate(side,uid),"effects-disabled activation")
   v.refresh();await get_tree().process_frame;await settle(v)
   check(v._quanta_wipes.is_empty() and int(m.players[side].quanta[5])==22,"effects disabled preserves resources")
   rows.append({"side":side,"speed":speed,"gate_seconds":gate,"burst_wipes":first,"audio_count":heard.size(),"ms":(Time.get_ticks_usec()-start)/1000.0})
   AudioMgr.sfx_started.disconnect(listener)
   v.queue_free();await get_tree().process_frame
 var tile=preload("res://mods/iconic_elements/scripts/card_view.gd").new()
 var card:Dictionary=c.cards.etg_v_1503.duplicate(true);card.merge({"frozen":3,"dive":4},true)
 tile.configure(card);tile.targetable=true;tile.target_color=Color.RED;tile.position=Vector2(100,140);tile.size=Vector2(200,200);add_child(tile);await get_tree().process_frame
 check(not tile._status_pips.has("frozen") and tile._state_overlays.frozen.visible,"freeze overlay only")
 check(tile._state_overlays.frozen._label.text=="3","freeze count preserved")
 check(tile._status_pips.dive._orb.texture==Adapter.pip_texture(9) and tile._status_pips.dive._count_label.text.is_empty(),"Dive uses airborne orb only")
 var normal=tile.get_theme_stylebox("normal");var hover=tile.get_theme_stylebox("hover")
 check(normal.border_width_left==5 and normal.shadow_size==5 and hover.shadow_size==5,"target and hover have thicker border and slight glow")
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/status-glow.png")
 tile.queue_free()
 FileAccess.open(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/polish25.json",FileAccess.WRITE).store_string(JSON.stringify({"checks":checks,"failures":failures,"rows":rows}))
 print("POLISH25 ",checks," checks ",failures," failures ",rows);AudioMgr.request_quit(0 if failures==0 else 1)
