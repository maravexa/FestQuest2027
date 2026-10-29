extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const View=preload("res://mods/iconic_elements/scripts/battle_view.gd")
var failures:=0
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func _ready():
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Tracers27"):get_tree().quit(2);return
 run.call_deferred()
func run():
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards())
 var deck=[];deck.resize(40);deck.fill("etg_v_1600")
 MiniGameSettings.set_video(&"tcg",&"animation_speed",2)
 for side in [0,1]:
  for code in [1703,2203,2206]:
   var m=Match.new();check(m.start(c.cards,[deck,deck],[6,6],19,side),"start")
   m.sandbox_edit({"operation":"spawn","side":1-side,"zone":"creature","slot":0,"code":1503})
   for element in range(1,13):m.sandbox_edit({"operation":"quanta","side":side,"element":element,"value":75})
   m.sandbox_edit({"operation":"spawn","side":side,"zone":"hand","code":code})
   var index:int=m.players[side].hand_cards.size()-1
   var source:int=m.players[side].hand_cards[index].uid
   if code==2206:
    check(m.play(side,index),"play Lobotomizer")
    m.sandbox_edit({"operation":"edit_card","uid":source,"casts":1})
   var target:int=m.players[1-side].creatures[0].uid
   var v=View.new();v.configure(c,m,side,true);add_child(v)
   await get_tree().process_frame;await v.wait_for_presentations()
   var traces:Array=[]
   v._ability_tracers.flash_arrow_added.connect(func(_f,_t,_d,_e,kind,tracer,_impact,_sound):traces.append({"kind":kind,"tracer":tracer}))
   check(m.activate(side,source,1-side,target) if code==2206 else m.play(side,index,1-side,target),"natural ability action "+str(code))
   v.refresh();await get_tree().process_frame;await v.wait_for_presentations()
   check(traces.any(func(t):return t.kind==Constants.AttackType.RANGED and t.tracer==&""),"natural effect uses ranged darts "+str(code))
   if code==2206:
    check(v._unit_controls.has(target),"lobotomized retained target")
    check(v._unit_controls[target]._ability.text.is_empty(),"actual Lobotomizer removes name and cost")
   v.queue_free();await get_tree().process_frame
 print("TRACERS27 failures=",failures)
 get_tree().quit(1 if failures else 0)
