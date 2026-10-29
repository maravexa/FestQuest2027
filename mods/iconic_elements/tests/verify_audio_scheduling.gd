extends Node
const AV=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var observed:Array=[]
var failures:=0
func _ready():
 if not Guard.require_isolated("Audio schedule"):AudioMgr.request_quit(2);return
 run.call_deferred()
func started(_id,stream,_voice):observed.append({"offset":int(stream.get_meta("original_placement",0)),"ms":Time.get_ticks_usec()/1000.0})
func run():
 AudioMgr.sfx_started.connect(started)
 var groups:Dictionary={}
 for row:Dictionary in AV.Placements.ROWS:
  if str(row.label).is_empty():continue
  var key:=str(row.scope)+":"+str(row.label)
  if not groups.has(key):groups[key]=[]
  groups[key].append(row)
 var count:=0
 for key:String in groups:
  var rows:Array=groups[key]
  for row:Dictionary in rows:AV.placement_stream(row)
  observed.clear()
  var start:=Time.get_ticks_usec()/1000.0
  await AV.play_timeline(str(rows[0].scope),str(rows[0].label),9821)
  if observed.size()!=rows.size():failures+=1;push_error("Timeline omitted placement "+key)
  for i in mini(observed.size(),rows.size()):
   var expected:=float(int(rows[i].frame)-int(rows[0].frame))*1000.0/21.0
   var actual:float=observed[i].ms-start
   if observed[i].offset!=int(rows[i].offset) or abs(actual-expected)>1000.0/21.0:
    failures+=1;push_error("Cue schedule outside one original frame "+key)
   print("CUE_SCHEDULE|",rows[i].offset,"|expected_ms=",expected,"|actual_ms=",actual)
   count+=1
  AV.cancel_owner(9821)
  await get_tree().process_frame
 print("AUDIO SCHEDULING: ",count," placements in ",groups.size()," timeline groups; ",failures," failures")
 AudioMgr.request_quit(0 if failures==0 else 1)
