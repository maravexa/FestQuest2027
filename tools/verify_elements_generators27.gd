extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
class View:
 extends "res://mods/iconic_elements/scripts/battle_view.gd"
 var wipes: Array = []
 func _spawn_quanta_wipe(parent: Control, point: Vector2, width: float, element: int, duration: float) -> void:
  wipes.append({"element":element,"width":width})
  super._spawn_quanta_wipe(parent,point,width,element,duration)
var failures := 0
func check(ok: bool, label: String) -> void:
 print("PASS: " if ok else "FAIL: ",label)
 if not ok: failures += 1
func _ready() -> void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Generators27"): get_tree().quit(2);return
 run.call_deferred()
func settle(v):
 var start := Time.get_ticks_msec()
 while v.is_presenting_actions() and Time.get_ticks_msec()-start < 15000: await get_tree().process_frame
 check(not v.is_presenting_actions(),"generator presentation settles")
func run():
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards())
 var deck=[];deck.resize(40);deck.fill("etg_v_1600")
 MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",3)
 MiniGameSettings.set_video(&"tcg",&"animation_speed",2)
 for side in [0,1]:
  var m=Match.new();check(m.start(c.cards,[deck,deck],[7,8],19,side),"start")
  for code in [1002,1650,1750]:check(m.sandbox_edit({"operation":"spawn","side":side,"zone":"permanent","code":code}),"spawn generator")
  var v=View.new();v.configure(c,m,side,true);add_child(v)
  await get_tree().process_frame;await settle(v)
  for phase in [0,1]:
   if phase > 0: await get_tree().create_timer(v._quanta_replay_seconds(preload("res://mods/iconic_elements/scripts/presentation_timing.gd").duration(1.0)) + 0.1).timeout
   v.wipes.clear()
   var event_cursor: int = m.events.size()
   check(m.end_turn(side,0),"actual end turn")
   var gains: Array=[]
   for e in m.events.slice(event_cursor):
    if e.get("type","")=="quanta" and int(e.get("amount",0))>0 and int(e.get("uid",-1))>2:gains.append(e)
   v.refresh();await settle(v)
   check(not gains.is_empty(),"actual positive generator events")
   check(v.wipes.size()>=3,"visible quantum pillar and both pendulum wipes phase "+str(phase))
   for e in gains:check(v.wipes.any(func(w):return w.element==int(e.element)),"awarded element has wipe")
   if phase==0:
    check(m.end_turn(1-side,0),"opponent intervening turn")
    v.refresh();await settle(v)
  v.queue_free();await get_tree().process_frame
 print("GENERATORS27 failures=",failures)
 get_tree().quit(1 if failures else 0)
