extends Node
const AV=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var heard:Array=[]
var records:Array=[]
var failures:=0
var active_board:Control
var peak_particles:=0
var expected_tint:=Color.WHITE
var wrong_tint:=false
var saw_bolt:=false
var saw_impact:=false
var peak_arrows:=0
var frame_times:Array=[]
var last_tick:=0
func _process(_delta):
 var now:=Time.get_ticks_usec()
 if is_instance_valid(active_board):
  if last_tick>0:frame_times.append(float(now-last_tick)/1000.0)
  var overlay=active_board._ability_tracers
  if overlay!=null:
   peak_particles=maxi(peak_particles,overlay._particle_effects.size())
   peak_arrows=maxi(peak_arrows,overlay._arrows.size())
   for effect in overlay._particle_effects:
    if not is_instance_valid(effect):continue
    if effect._companion!=null and effect._companion.get("style")==4:
     saw_bolt=true
     if not effect._companion.color.is_equal_approx(expected_tint):wrong_tint=true
    if effect._companion!=null and effect._companion.get("style")==5:saw_impact=true
 last_tick=now
func started(id,stream,_voice):
 heard.append({"id":str(id),"placement":stream.get_meta("original_placement",0),"ms":Time.get_ticks_msec()})
func _ready():
 if not Guard.require_isolated("Natural AV"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 AudioMgr.sfx_started.connect(started)
 MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",3)
 var catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var deck:Array=[];deck.resize(40);deck.fill("etg_v_1600")
 var cards:Array=[]
 var selected:=OS.get_environment("PARITY_SEAT")
 var scenario:=OS.get_environment("PARITY_STORM_CASE")
 var activations:=OS.get_environment("PARITY_ACTIVATIONS")=="1"
 var selected_codes:=OS.get_environment("PARITY_CODES").split(",")
 if selected_codes[0].is_empty():selected_codes=["1905","3905","2202","4202"]
 for c:Dictionary in catalog.cards.values():
  if int(c.get("code",0))>0 and int(c.code)<5000 and ((str(c.get("kind",""))=="spell" and not activations) or (activations and str(c.get("kind",""))!="spell" and c.get("skills",[]).any(func(group):return str(group.get("event",""))=="cast"))):cards.append(c)
 cards.sort_custom(func(a,b):return int(a.code)<int(b.code))
 for side in [0,1]:
  if not selected.is_empty() and side!=int(selected):continue
  for card:Dictionary in cards:
   var key=preload("res://mods/iconic_elements/scripts/ability_presentation.gd").keys_for(card)[1]
   card["ability_presentation"]={key:{"sound_effect_id":"elements_private/38","projectile_style":"lightning_bolt","impact_particle_id":"common_element_impact"}}
   if selected_codes.size()>0 and not selected_codes[0].is_empty() and not str(card.code) in selected_codes:continue
   var model=Match.new()
   if not model.start(catalog.cards,[deck,deck],[6,6],97,side):failures+=1;continue
   for seat in [0,1]:
    for setup in [{"zone":"creature","code":1101},{"zone":"creature","code":1101,"slot":1},{"zone":"creature","code":1101,"slot":2},{"zone":"permanent","code":1600},{"zone":"shield","code":1812},{"zone":"weapon","code":1607}]:
     if scenario=="empty" and setup.zone=="creature":continue
     if not model.sandbox_edit({"operation":"spawn","side":seat,"zone":setup.zone,"slot":setup.get("slot",0),"code":setup.code}):failures+=1;push_error("Rejected fixture setup")
    for element in range(1,13):model.sandbox_edit({"operation":"quanta","side":seat,"element":element,"value":75})
   for seat in [0,1]:
    model.sandbox_edit({"operation":"player","side":seat,"hp":60,"max_hp":100})
    for unit:Dictionary in model.players[seat].creatures:model.sandbox_edit({"operation":"edit_card","uid":int(unit.uid),"attack":1,"hp":20,"max_hp":20})
   if int(card.code)==2010:
    for seat in [0,1]:model.sandbox_edit({"operation":"edit_card","uid":int(model.players[seat].creatures[0].uid),"hp":1,"max_hp":1,"attack":0})
   model.sandbox_edit({"operation":"spawn","side":side,"zone":"hand","code":int(card.code)})
   var index:int=model.players[side].hand_cards.size()-1
   var source_uid:int=model.players[side].hand_cards[index].uid
   if activations:
    if not model.play(side,index):failures+=1;continue
    model.sandbox_edit({"operation":"edit_card","uid":source_uid,"casts":1})
    if int(card.code)==2010:model.sandbox_edit({"operation":"edit_card","uid":source_uid,"hp":5,"max_hp":5,"attack":5})
   var source:Dictionary=model.find_unit(side,source_uid)
   var target_side:=-1;var target_uid:=-1
   var legal:bool=bool(source.get("can_activate",false)) and not bool(source.get("requires_target",false)) if activations else model.legal_play(side,index)
   if not legal:
    for seat in [1-side,side]:
     var candidates:Array=[seat+1]
     for zone in ["creatures","pillars"]:
      for item:Dictionary in model.players[seat].get(zone,[]):candidates.append(int(item.uid))
     for zone in ["shield","weapon"]:
      var item:Dictionary=model.players[seat].get(zone,{})
      if not item.is_empty():candidates.append(int(item.uid))
     for uid:int in candidates:
      if (model.can_target(side,source_uid,seat,uid) if activations else model.legal_play(side,index,seat,uid)):legal=true;target_side=seat;target_uid=uid;break
     if legal:break
   if not legal:
    records.append({"code":card.code,"seat":side,"status":"no_legal_target_in_fixture"});continue
   var board=Battle.new();board.configure(catalog,model,side,true);add_child(board)
   await get_tree().process_frame;await board.wait_for_presentations()
   expected_tint=preload("res://mods/iconic_elements/scripts/card_adapter.gd").element_text_color(int(card.element));wrong_tint=false
   heard.clear();peak_particles=0;peak_arrows=0;saw_bolt=false;saw_impact=false;frame_times.clear();active_board=board;last_tick=0
   for row:Dictionary in AV.Placements.ROWS:
    if int(row.offset) in [767627,767654,6147071]:AV.placement_stream(row)
   var cast_start:=Time.get_ticks_msec()
   var prior_event_count:int=model.events.size()
   var ok:bool=model.activate(side,source_uid,target_side,target_uid) if activations else model.play(side,index,target_side,target_uid)
   if not ok:failures+=1
   var events:Array=model.events.slice(prior_event_count)
   board.refresh();await get_tree().process_frame
   if scenario=="cancel":
    var owner:int=board.get_instance_id()
    board.queue_free();active_board=null
    await get_tree().process_frame
    var at_exit:=heard.size()
    await get_tree().create_timer(0.65).timeout
    if heard.size()!=at_exit:failures+=1;push_error("Board exit emitted a delayed storm cue")
    print("STORM CANCEL|",card.code,"|seat=",side,"|at_exit=",at_exit)
    continue
   await board.wait_for_presentations()
   await get_tree().create_timer(0.7).timeout # Capture authored tails beyond causal completion.
   if heard.size()!=1 or heard[0].id!="elements_private/38":failures+=1;push_error("Custom multi-target action must emit one chosen cue")
   if wrong_tint:failures+=1;push_error("Bolt must use event element rather than neutral palette accent")
   if not saw_bolt or not saw_impact:failures+=1;push_error("Natural electrical cast must reach bolt and radial impact renderers")
   var frames:=frame_times.duplicate();frames.sort()
   var row:Dictionary={"code":card.code,"name":card.name,"seat":side,"status":"played" if ok else "failed","activation":activations,"events":events,"heard":heard.duplicate(true),"saw_bolt":saw_bolt,"saw_impact":saw_impact,"peak_particles":peak_particles,"peak_arrows":peak_arrows,"frames":frames.size(),"p95_ms":frames[int(frames.size()*.95)] if not frames.is_empty() else 0,"max_ms":frames[-1] if not frames.is_empty() else 0}
   records.append(row)
   var checkpoint=FileAccess.open(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/particle-actions26.json",FileAccess.WRITE);checkpoint.store_string(JSON.stringify(records,"\t"));checkpoint.close()
   print("NATURAL_AV|",card.code,"|seat=",side,"|sounds=",heard.size(),"|particles=",peak_particles,"|arrows=",peak_arrows)
   active_board=null;board.queue_free();await get_tree().process_frame
 var file=FileAccess.open(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/particle-actions26.json",FileAccess.WRITE);file.store_string(JSON.stringify(records,"\t"));file.close()
 print("PARTICLE ACTIONS26: ",records.size()," scenarios; ",failures," failures")
 AudioMgr.request_quit(0 if failures==0 else 1)
