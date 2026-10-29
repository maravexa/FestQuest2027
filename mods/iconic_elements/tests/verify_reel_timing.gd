extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func _ready():
 if not Guard.require_isolated("Reel timing"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 for mode in ["manual","all","default","retry"]:
  var machine:=SlotMachineController.new()
  machine.spin_count_override=1
  if mode!="default":machine.spin_timing_profile={"manual":[25,38,64,79],"all":[19,26,46,57]}
  var card:=CardDefinition.new()
  card.card_name="Fixture"
  var paid := [0]
  var attempts := [0]
  machine.custom_spin_provider=func()->Dictionary:
   attempts[0]+=1
   if mode=="retry" and attempts[0]==1:return {}
   paid[0]+=1
   return {"faces":[card,card,card],"card":card}
  add_child(machine)
  machine.configure([card],0)
  await get_tree().process_frame
  await get_tree().process_frame
  var locks:Array[int]=[]
  var start:=Time.get_ticks_msec()
  machine.reel_settled.connect(func(_i:int):locks.append(Time.get_ticks_msec()-start))
  if mode=="manual":await machine.spin_once()
  else:
   machine.spin_all()
   if machine.is_spinning():await machine.finished
  if mode=="retry":
   check(paid[0]==0 and machine.has_spins_remaining(),"rejected receipt keeps one retry without payment")
   start=Time.get_ticks_msec()
   machine.spin_all()
   if machine.is_spinning():await machine.finished
  var ready:=Time.get_ticks_msec()-start
  var expected:Array = [25,38,64,79] if mode=="manual" else ([21,42,63,84] if mode=="default" else [19,26,46,60])
  check(locks.size()==3,"all locks observed "+mode)
  for i in mini(3,locks.size()):check(abs(float(locks[i])-float(expected[i])*1000.0/21.0)<1000.0/21.0,"lock within original frame %s/%d: %d"%[mode,i,locks[i]])
  check(abs(float(ready)-float(expected[3])*1000.0/21.0)<1000.0/21.0,"ready within original frame "+mode)
  check(paid[0]==1,"receipt committed once "+mode)
  machine.spin_all();check(paid[0]==1,"exhausted cannot repay "+mode)
  print("REEL_TIMING|",mode,"|locks=",locks,"|ready=",ready,"|paid=",paid[0])
  machine.queue_free();await get_tree().process_frame
 print("REEL TIMING: %d failures"%failures)
 AudioMgr.request_quit(0 if failures==0 else 1)
