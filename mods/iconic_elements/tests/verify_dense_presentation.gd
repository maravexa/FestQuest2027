extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
class ObservedBattle:
 extends "res://mods/iconic_elements/scripts/battle_view.gd"
 var observation_failures:=0
 var samples:Array=[]
 var sound_requests:Array=[]
 func _tick_presented_player_hp(event:Dictionary)->void:
  super._tick_presented_player_hp(event)
  if str(event.get("target_kind",""))=="player":
   var side:=int(event.get("target_side",-1))
   if side in [0,1]:
    var value:=int(_presented_player_hp[side])
    samples.append({"type":"player_hp","us":Time.get_ticks_usec(),"id":event.get("presentation_id"),"value":value,"expected":int(event.hp_after)})
    if value!=int(event.hp_after):observation_failures+=1
 func _tick_presented_unit_hp(event:Dictionary)->void:
  super._tick_presented_unit_hp(event)
  if str(event.get("target_kind",""))!="player":
   var uid:=int(event.get("target_uid",-1))
   if uid>=0 and event.has("hp_after"):
    var value:=int(_presented_unit_hp.get(uid,-999))
    samples.append({"type":"unit_hp","us":Time.get_ticks_usec(),"uid":uid,"value":value,"expected":int(event.hp_after)})
    if value!=int(event.hp_after):observation_failures+=1
 func _show_quanta_change(event:Dictionary)->void:
  super._show_quanta_change(event)
  var side:=int(event.get("side",-1));var element:=int(event.get("element",0))
  if side in [0,1] and element in range(1,13) and event.has("quanta_after"):
   var value:=int(_visible_players[side].quanta.get(element,0))
   samples.append({"type":"quanta","us":Time.get_ticks_usec(),"side":side,"element":element,"value":value,"expected":int(event.quanta_after)})
   if value!=int(event.quanta_after):observation_failures+=1
 func _present_replacement(event:Dictionary)->void:
  var prior_hp:=_presented_player_hp.duplicate(true)
  var prior_quanta:Array=[]
  for side in [0,1]:prior_quanta.append(_visible_players[side].quanta.duplicate(true))
  super._present_replacement(event)
  if prior_hp!=_presented_player_hp:observation_failures+=1
  for side in [0,1]:
   if prior_quanta[side]!=_visible_players[side].quanta:observation_failures+=1
  var uid:=int(event.target_uid)
  if _unit_controls.has(int(event.source_uid)):observation_failures+=1
  if not _unit_controls.has(uid) or not _unit_controls[uid].visible:observation_failures+=1
  samples.append({"type":"replacement","us":Time.get_ticks_usec(),"uid":uid,"unrelated_state_preserved":observation_failures==0})
 func _play_event_sound(event:Dictionary,fallback:StringName)->void:
  if str(event.get("type",""))=="attack_target" and int(event.get("damage",0))>0:
   sound_requests.append({"us":Time.get_ticks_usec(),"event":event.duplicate(true)})
  super._play_event_sound(event,fallback)

var failures:=0
var board:Control
var frame_ms:Array=[]
var tick:=0
var particles:=0
var heard:Array=[]
var voices:Array=[]
var beats:Array=[]
const AV=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Timing=preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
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
 MiniGameSettings.set_video(&"tcg",&"animation_speed",int(OS.get_environment("PARITY_SPEED")))
 var catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var deck:Array=[];deck.resize(40);deck.fill("etg_v_1600")
 AudioMgr.sfx_started.connect(func(id,stream,_voice):
  heard.append(str(id))
  if is_instance_valid(board):voices.append({"id":str(id),"us":Time.get_ticks_usec(),"placement":stream.get_meta("original_placement",0)}))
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
   check(model.sandbox_edit({"operation":"spawn","side":side,"zone":"weapon","code":1607}),"weapon handoff control")
   check(model.sandbox_edit({"operation":"edit_card","uid":int(model.players[side].weapon.uid),"attack":1}),"controlled weapon damage")
   var view=ObservedBattle.new();view.configure(catalog,model,side,true);add_child(view)
   await get_tree().process_frame;await view.wait_for_presentations()
   frame_ms.clear();tick=0;particles=0;heard.clear();voices.clear();beats.clear();board=view
   view.samples.clear();view.sound_requests.clear()
   view._timeline.beat_started.connect(func(group):beats.append({"us":Time.get_ticks_usec(),"events":group.duplicate(true)}))
   check(model.end_turn(side,0),"real end turn")
   var events:Array=model.events.filter(func(e):return str(e.get("presentation_id","")).begins_with(str(model.revision)+":"))
   view.refresh();await get_tree().process_frame;await view.wait_for_presentations()
   board=null;frame_ms.sort()
   check(view.observation_failures==0,"all intermediate health/quanta and replacement invariants")
   var phases:Array=[]
   for beat:Dictionary in beats:
    for e:Dictionary in beat.events:
     if not bool(e.get("blocks_input",false)) or str(e.get("source_kind","")) not in ["creature","weapon"]:continue
     if str(e.type) not in ["attack_target","quanta"] and str(e.get("semantic",""))!="status_changed":continue
     if not phases.is_empty() and str(e.type)!="attack_target" and int(e.source_uid)==int(phases[-1].event.source_uid):continue
     phases.append({"us":beat.us,"event":e})
   var max_cadence_error:=0.0
   for i in range(1,phases.size()):
    var previous:Dictionary=phases[i-1];var next:Dictionary=phases[i]
    var frames:=3
    if str(next.event.source_kind)=="weapon":frames=(11 if int(previous.event.source_slot)==22 else 14)+9
    elif int(next.event.source_uid)==int(previous.event.source_uid):frames=2
    var expected:=Timing.duration(float(frames)/21.0)*1000.0
    var observed:=float(next.us-previous.us)/1000.0
    max_cadence_error=maxf(max_cadence_error,absf(observed-expected))
   check(phases.size()>=20 and max_cadence_error<=48.0,"dense rendered cadence within one original frame")
   var used:Dictionary={};var max_audio_error:=0.0
   for request:Dictionary in view.sound_requests:
    var key:="hit%d"%(int(floor(sqrt(float(int(request.event.damage)+1))))-1)
    var offsets:Array=[]
    for placement:Dictionary in AV.Placements.ROWS:
     if str(placement.scope)=="41" and str(placement.label)==key:offsets.append(int(placement.offset))
    var best:=-1;var distance:=INF
    for i in voices.size():
     if used.has(i) or int(voices[i].placement) not in offsets:continue
     var delta:=absf(float(voices[i].us-request.us)/1000.0)
     if delta<distance:best=i;distance=delta
    check(best>=0 and distance<=48.0,"actual attack sound matches original placement at arrival")
    if best>=0:used[best]=true;max_audio_error=maxf(max_audio_error,distance)
   var p95:=float(frame_ms[int(frame_ms.size()*.95)]) if not frame_ms.is_empty() else INF
   check(p95<=33.334,"dense rendered p95 meets desktop budget")
   print("DENSE_TIMING|side=",side,"|quality=",quality,"|phases=",phases.size(),"|cadence_error_ms=",max_cadence_error,"|audio_error_ms=",max_audio_error,"|state_failures=",view.observation_failures,"|p95_ms=",p95)
   var timing=FileAccess.open(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/dense-%d-%d.json"%[side,quality],FileAccess.WRITE)
   timing.store_string(JSON.stringify({"beats":beats,"voices":voices,"sound_requests":view.sound_requests,"states":view.samples,"frame_ms":frame_ms},"\t"));timing.close()
   check(particles==0 if quality==0 else particles>0,"particle quality")
   check(heard.has("elements_private/2475"),"natural death cue")
   check(heard.has("elements_private/2413"),"natural thaw cue")
   print("CHAIN_AV|side=",side,"|quality=",quality,"|events=",events.size(),"|particles=",particles,"|sounds=",heard,"|frames=",frame_ms.size(),"|p95_ms=",frame_ms[int(frame_ms.size()*.95)] if not frame_ms.is_empty() else 0)
   var f=FileAccess.open(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/chain-%d-%d.json"%[side,quality],FileAccess.WRITE);f.store_string(JSON.stringify(events,"\t"));f.close()
   view.queue_free();await get_tree().process_frame
 print("DENSE PRESENTATION: ",failures," failures")
 AudioMgr.request_quit(0 if failures==0 else 1)
