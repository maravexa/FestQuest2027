extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
class View:
 extends "res://mods/iconic_elements/scripts/battle_view.gd"
 var numbers:Array=[]
 var completions:=0
 func _presentation_completed()->void:
  completions+=1
  super._presentation_completed()
 func _show_numeric_text(at:Vector2,value:String,color:Color,duration:float)->void:
  numbers.append({"value":value,"color":color})
  super._show_numeric_text(at,value,color,duration)
var failures:=0
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func settle(v):
 var start=Time.get_ticks_msec()
 while v.is_presenting_actions() and Time.get_ticks_msec()-start<10000:await get_tree().process_frame
 check(not v.is_presenting_actions(),"presentation bounded")
func _ready():
 if not Guard.require_isolated("Feedback contract"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards());var deck=[];deck.resize(40);deck.fill("etg_v_1600")
 for side in [0,1]:
  var m=Match.new();m.start(c.cards,[deck,deck],[6,6],97,1-side)
  for code in [1510,1207,1215]:m.sandbox_edit({"operation":"spawn","side":side,"zone":"permanent","code":code})
  var uids=m.players[side].pillars.map(func(p):return int(p.uid))
  m.sandbox_edit({"operation":"spawn","side":1-side,"zone":"hand","code":1606})
  m.sandbox_edit({"operation":"quanta","side":1-side,"element":6,"value":75})
  var v=View.new();v.configure(c,m,side,true);add_child(v);await get_tree().process_frame;await settle(v)
  var positions={}
  for uid in uids:positions[uid]=v._unit_controls[uid].global_position
  var heard=[]
  var listener=func(id,_stream,_voice):heard.append(str(id))
  AudioMgr.sfx_started.connect(listener)
  check(m.play(1-side,m.players[1-side].hand.size()-1,side,uids[1]),"natural permanent destroy")
  v.refresh();await get_tree().process_frame;await settle(v);await get_tree().create_timer(0.3).timeout
  for uid in [uids[0],uids[2]]:check(v._unit_controls[uid].global_position.is_equal_approx(positions[uid]),"surviving permanent never slides")
  check(heard.count("elements_private/2412")==1,"Deflagration plays one original fireball cue")
  AudioMgr.sfx_started.disconnect(listener)
  m.sandbox_edit({"operation":"spawn","side":side,"zone":"permanent","code":1600});v.refresh();await get_tree().process_frame
  for uid in [uids[0],uids[2]]:check(v._unit_controls[uid].global_position.is_equal_approx(positions[uid]),"new placement preserves occupied slots")
  var settled_completions=v.completions
  for i in 25:v._drain_combat_events()
  check(v.completions==settled_completions,"empty drain callbacks never rebind a settled board")
  v._beat_in_flight=true;var revision=m.revision;v._progress_ms=Time.get_ticks_msec()-16000
  await get_tree().process_frame
  check(not v._beat_in_flight and m.revision==revision,"watchdog reconciles display without replaying rules")
  v._combat_log._exit_btn.pressed.emit();check(is_instance_valid(v._pause_overlay),"escape after recovery")
  v.queue_free();await get_tree().process_frame
  for hp in [90,99,100]:
   m=Match.new();m.start(c.cards,[deck,deck],[6,6],97,side)
   m.sandbox_edit({"operation":"player","side":side,"hp":hp,"max_hp":100})
   for i in 3:m.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":i,"code":1901})
   for i in 2:m.sandbox_edit({"operation":"spawn","side":side,"zone":"permanent","code":1510})
   MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",0 if hp==99 else 3)
   v=View.new();v.configure(c,m,side,true);add_child(v);await get_tree().process_frame;await settle(v)
   m.end_turn(side,0);v.refresh();await get_tree().process_frame;await settle(v)
   check(v._bond_shown.size()==(2 if hp==90 else 1 if hp==99 else 0),"Bond totals use actual capped healing per source")
   check(int(m.players[side].hp)==mini(100,hp+6),"Bond heals only once")
   var count=v._bond_shown.size();v.refresh();await get_tree().process_frame
   check(v._bond_shown.size()==count,"refresh does not duplicate Bond notifications")
   v.queue_free();await get_tree().process_frame
 for code in [1211,2205,1036]:
  var card=c.cards["etg_v_%d"%code].duplicate(true);card.presentation_equipment=true;card.charges=3
  var tile=preload("res://mods/iconic_elements/scripts/card_view.gd").new();tile.configure(card);add_child(tile)
  check(tile._stats.text.begins_with("[color=white]3x | [/color]"),"white shield stack prefix")
  check(tile._stats.text.contains("∞") if code!=1036 else tile._stats.text.contains("#82cfff"),"block shield value and infinity")
  check(not tile._ability.visible and tile._stack_count.text.is_empty(),"shield square hides duplicate caption and stack")
  tile.position=Vector2(200,200);tile.size=Vector2(220,220)
  if DisplayServer.get_name()!="headless":
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/shield-%d.png"%code)
  tile.queue_free()
 var support=preload("res://mods/iconic_elements/scripts/support_presenter.gd").new();add_child(support)
 var frame=Control.new();support.add_child(frame);support._build_flash_presentation(frame,c.cards.etg_v_1408)
 check(not "burrowed" in frame.get_child(0).data.flags and "burrowed" in c.cards.etg_v_1408.flags,"Graboid flash only strips burrow overlay")
 support.queue_free()
 print("FEEDBACK CONTRACT: ",failures," failures");AudioMgr.request_quit(0 if failures==0 else 1)
