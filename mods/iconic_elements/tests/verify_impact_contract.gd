extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
class View:
 extends "res://mods/iconic_elements/scripts/battle_view.gd"
 var audit:Array=[]
 func _present_unit_snapshot(event:Dictionary)->void:
  if int(event.get("unit_after",{}).get("code",0)) in [1206,3206] and not _unit_controls.has(int(event.get("target_uid",-1))):
   var arrows=[]
   for a in _ability_tracers._arrows:arrows.append({"age":a.age,"travel":a.travel_time,"arrived":a.get("arrival_emitted"),"instant":a.request.instant_impact if a.get("request")!=null else false})
   audit.append({"event":event,"frame":Engine.get_process_frames(),"arrows":arrows})
  super._present_unit_snapshot(event)
 func _present_replacement(event:Dictionary)->void:
  var arrows=[]
  for a in _ability_tracers._arrows:arrows.append({"age":a.age,"travel":a.travel_time,"arrived":a.get("arrival_emitted"),"instant":a.request.instant_impact if a.get("request")!=null else false})
  audit.append({"event":event,"frame":Engine.get_process_frames(),"arrows":arrows})
  super._present_replacement(event)
func _ready():
 if not Guard.require_isolated("impact audit"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards());var deck=[];deck.resize(40);deck.fill("etg_v_1600")
 var result=[];var failures=0
 for side in [0,1]:
  var defender=1-side;var m=Match.new();m.start(c.cards,[deck,deck],[6,6],97,defender)
  m.sandbox_edit({"operation":"spawn","side":defender,"zone":"creature","slot":0,"code":1612})
  var phoenix=int(m.players[defender].creatures[0].uid)
  m.sandbox_edit({"operation":"spawn","side":defender,"zone":"hand","code":1309})
  m.sandbox_edit({"operation":"quanta","side":defender,"element":3,"value":20})
  var pull=m.play(defender,m.players[defender].hand.size()-1,defender,phoenix)
  m.end_turn(defender,0)
  m.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":0,"code":1901})
  m.sandbox_edit({"operation":"edit_card","uid":int(m.players[side].creatures[0].uid),"attack":10})
  var v=View.new();v.configure(c,m,side,true);add_child(v)
  await get_tree().process_frame
  var start=Time.get_ticks_msec()
  while v.is_presenting_actions() and Time.get_ticks_msec()-start<6000:await get_tree().process_frame
  v.audit.clear();m.end_turn(side,0);v.refresh()
  start=Time.get_ticks_msec()
  while v.is_presenting_actions() and Time.get_ticks_msec()-start<6000:await get_tree().process_frame
  if v.audit.is_empty():failures+=1;push_error("natural replacement observed")
  for record in v.audit:
   for arrow in record.arrows:
    if arrow.instant or float(arrow.travel)<=0 or float(arrow.age)<=0:failures+=1;push_error("automatic lethal impact follows visible travel")
  result.append({"side":side,"pull":pull,"replacements":v.audit,"settled":not v.is_presenting_actions()})
  v.queue_free();await get_tree().process_frame
 for side in [0,1]:
  var found=false
  for seed_value in range(1,17):
   var m=Match.new();m.start(c.cards,[deck,deck],[6,6],seed_value,side)
   m.sandbox_edit({"operation":"spawn","side":1-side,"zone":"shield","code":1205})
   m.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":0,"code":1901})
   m.sandbox_edit({"operation":"edit_card","uid":int(m.players[side].creatures[0].uid),"hp":1,"max_hp":1})
   var v=View.new();v.configure(c,m,side,true);add_child(v);await get_tree().process_frame
   m.end_turn(side,0);v.refresh();var start=Time.get_ticks_msec()
   while v.is_presenting_actions() and Time.get_ticks_msec()-start<6000:await get_tree().process_frame
   if not v.audit.is_empty():
    found=true
    for record in v.audit:
     if record.arrows.is_empty() or not record.event.has("unit_after"):failures+=1;push_error("Skeleton owns immutable replacement and tracer")
     for arrow in record.arrows:
      if arrow.instant or float(arrow.age)<=0:failures+=1;push_error("Skeleton appears after traveling impact")
    result.append({"side":side,"skull_seed":seed_value,"replacements":v.audit})
   v.queue_free();await get_tree().process_frame
   if found:break
  if not found:failures+=1;push_error("bounded natural Skull Shield replacement observed")
 var f=FileAccess.open(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/impact.json",FileAccess.WRITE);f.store_string(JSON.stringify(result,"  "));f.close()
 print("IMPACT CONTRACT: ",failures," failures|",result);AudioMgr.request_quit(0 if failures==0 else 1)
