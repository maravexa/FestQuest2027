extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
class Battle:
 extends "res://mods/iconic_elements/scripts/battle_view.gd"
 var buff_frames:Array=[]
 var state_frames:Array=[]
 func _present_semantic_av(event:Dictionary)->void:
  if str(event.get("semantic",""))=="dive":buff_frames.append({"uid":int(event.target_uid),"frame":Engine.get_process_frames()})
  super._present_semantic_av(event)
 func _apply_presented_unit_state(side:int,uid:int,keys:Array=[],snapshot:Dictionary={})->void:
  super._apply_presented_unit_state(side,uid,keys,snapshot)
  if snapshot.get("attack",0)==2:state_frames.append({"uid":uid,"frame":Engine.get_process_frames()})
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const AV=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
var failures:=0
func check(ok:bool,label:String):
 if not ok: failures+=1;push_error(label)
var rows:Array=[]
var catalog
func _ready():
 if not Guard.require_isolated("audit"):AudioMgr.request_quit(2);return
 run.call_deferred()
func settle(v):
 var start=Time.get_ticks_msec()
 while v.is_presenting_actions() and Time.get_ticks_msec()-start<6000:await get_tree().process_frame
 return not v.is_presenting_actions()
func run():
 catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var deck:Array=[];deck.resize(40);deck.fill("etg_v_1600")
 for side in [0,1]:
  for scenario in ["shield","skyblitz"]:
   var m=Match.new();m.start(catalog.cards,[deck,deck],[6,6],97,side)
   if scenario=="shield":m.sandbox_edit({"operation":"spawn","side":side,"zone":"shield","code":1036})
   else:
    for i in 2:m.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":i,"code":1901})
   var code=1404 if scenario=="shield" else 1913
   m.sandbox_edit({"operation":"spawn","side":side,"zone":"hand","code":code})
   for e in range(1,13):m.sandbox_edit({"operation":"quanta","side":side,"element":e,"value":75})
   var v=Battle.new();v.configure(catalog,m,side,true);add_child(v)
   await get_tree().process_frame;await settle(v)
   var before=m.players[side].duplicate(true)
   var hand=m.players[side].hand;var index=hand.size()-1
   var ok=m.play(side,index)
   var events=m.events.filter(func(e):return int(e.get("id",0))>v._last_event_id)
   v.refresh()
   var row={"side":side,"scenario":scenario,"played":ok,"error":m.error,"events":events,"before":before,"authoritative":m.players[side].duplicate(true),"immediate_visible":v._visible_players[side].duplicate(true),"samples":[]}
   if DisplayServer.get_name()!="headless":
    await RenderingServer.frame_post_draw
    get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/contract-%s-%d.png"%[scenario,side])
   var start=Time.get_ticks_msec()
   for i in 10:
    await get_tree().create_timer(0.08).timeout
    row.samples.append({"ms":Time.get_ticks_msec()-start,"presenting":v.is_presenting_actions(),"visible":v._visible_players[side].duplicate(true)})
   row.settled=await settle(v)
   row.final_visible=v._visible_players[side].duplicate(true)
   # Deliberately held cosmetic tail: test X dispatch, not a natural stall reproduction.
   var tail=Node2D.new();v.add_child(tail);v._ability_tracers._particle_effects.append(tail)
   row.injected_tail_blocks=v.is_presenting_actions()
   v._combat_log._exit_btn.pressed.emit()
   row.pause_opens_with_tail=is_instance_valid(v._pause_overlay)
   v._ability_tracers._particle_effects.erase(tail);tail.queue_free()
   check(ok,"natural action accepted")
   if scenario=="shield":check(int(row.immediate_visible.shield.uid)==int(row.authoritative.shield.uid),"occupied shield updates at play commitment")
   else:
    for i in 2:check(int(row.samples[0].visible.creatures[i].attack)==int(row.authoritative.creatures[i].attack),"Sky Blitz stats update with first buff frame")
   if scenario=="skyblitz":
    check(v.buff_frames.size()==2,"both buff targets dispatch")
    for buff in v.buff_frames:check(v.state_frames.any(func(state):return state.uid==buff.uid and state.frame==buff.frame),"buff and stat updates share a rendered frame")
   check(row.settled,"causal work settles")
   check(not row.injected_tail_blocks,"cosmetic tails do not block AI")
   check(row.pause_opens_with_tail,"escape opens during held cosmetic tail")
   rows.append(row)
   v.queue_free();await get_tree().process_frame
 var panel=preload("res://icons_tcg/ui/jukebox_panel.gd").new()
 DevTools.set_dev_tools_enabled(false);panel._build_entries()
 check(panel._entries.filter(func(e):return e.has("elements_clip")).is_empty(),"private clips hidden without developer tools")
 DevTools.set_dev_tools_enabled(true);panel._build_entries()
 var entries=panel._entries.filter(func(e):return e.has("elements_clip"))
 check(entries.size()==33,"all private definitions discoverable")
 for entry in entries:check(AV.jukebox_stream(str(entry.elements_clip))!=null,"private clip auditions")
 DevTools.set_dev_tools_enabled(false)
 check(AV.jukebox_stream("2412")==null,"private audition checks current permission")
 panel.free()
 check(AV.original_ids({"type":"ability_target","ability_name":"Deflagration"},catalog.cards.etg_v_1606)==["2412"],"Deflagration fireball mapping")
 check(AV.original_ids({"type":"ability_target","ability_name":"destroy"},{"code":1000}).is_empty(),"unrelated destroy remains unchanged")
 print("PRESENTATION CONTRACT: ",failures," failures")
 AudioMgr.request_quit(0 if failures==0 else 1)
