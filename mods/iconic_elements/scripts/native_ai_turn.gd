extends RefCounted
## One Elements AI action per frame, with shared presentation cadence and cancellation gates.
const Timing=preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
static func run(tree:SceneTree,state:RefCounted,view:WeakRef,current:Callable,blocked:Callable)->Dictionary:
 for index in 256:
  var started:int=Time.get_ticks_msec()
  while true:
   await tree.process_frame
   if not current.is_valid() or not current.call():return {"current":false,"error":""}
   if blocked.call():return {"current":true,"error":"","blocked":true}
   var battle:Control=view.get_ref()
   if battle.is_match_paused() or battle.is_presenting_actions():started=Time.get_ticks_msec();continue
   if float(Time.get_ticks_msec()-started)>=(Timing.handoff_delay() if index==0 else Timing.step_delay())*1000.0:break
  if state.turn!=1 or state.winner>=0:break
  if not state.ai_step(1):
   if not state.end_turn(1,0 if state.players[1].hand.size()>=8 else -1):return {"current":true,"error":state.error}
   view.get_ref().refresh();break
  view.get_ref().refresh()
  if blocked.call():return {"current":true,"error":"","blocked":true}
  if state.turn!=1 or state.winner>=0:break
  if index==255:
   if not state.end_turn(1,0 if state.players[1].hand.size()>=8 else -1):return {"current":true,"error":state.error}
   view.get_ref().refresh()
 return {"current":true,"error":"","blocked":false}
