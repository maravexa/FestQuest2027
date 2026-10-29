extends Node
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var heard: Array[String] = []
var voices: Array[AudioStreamPlayer] = []
var failures := 0
func check(ok: bool, label: String):
 if not ok:
  failures += 1
  push_error(label)
func started(id: StringName, _stream: AudioStream, voice: AudioStreamPlayer):
 heard.append(str(id)); voices.append(voice)
func _ready():
 if not Guard.require_isolated("Audio lifecycle"):
  AudioMgr.request_quit(2); return
 run.call_deferred()
func event(target: int, group: String, key: String = "reverse time") -> Dictionary:
 return {"type":"ability_target","ability_name":key,"target_kind":"creature","target_uid":target,"source_uid":99,"presentation_id":group,"audio_owner":8181}
func run():
 AudioMgr.sfx_started.connect(started)
 # Decode before measuring scheduling; this also separates preparation cost.
 for id in ["200","2397","34"]:
  AV.placement_stream(AV.placement_for(id,"hatch" if id != "34" else "hit0"))
 for gap in [0.0,0.02,1.0/21.0,0.05,0.1]:
  heard.clear()
  var e := {"type":"attack_target","damage":1,"target_uid":1,"source_uid":10,"audio_owner":8181,"presentation_id":"first:%s"%gap}
  AV.play_event_sequence(e,{})
  if gap > 0: await get_tree().create_timer(gap).timeout
  e.source_uid=11; e.presentation_id="second:%s"%gap
  AV.play_event_sequence(e,{})
  check(heard.count("elements_private/34")==2,"independent hit voices survive gap %s"%gap)
  AV.cancel_owner(8181)
 heard.clear()
 AV.play_event_sequence(event(42,"parallel:a"),{})
 AV.play_event_sequence(event(43,"parallel:b"),{})
 await get_tree().create_timer(0.8).timeout
 check(heard.count("elements_private/200")==2 and heard.count("elements_private/2397")==2,"independent hatch timelines overlap")
 AV.cancel_owner(8181); heard.clear()
 AV.play_event_sequence(event(42,"replace:a"),{})
 AV.play_event_sequence(event(42,"replace:b","adrenaline"),{})
 await get_tree().create_timer(0.8).timeout
 check(not heard.has("elements_private/2397"),"same target replacement cancels pending hatch cue")
 heard.clear()
 AV.play_event_sequence(event(42,"cancel:a"),{})
 AV.cancel_owner(8181)
 await get_tree().create_timer(0.8).timeout
 check(not heard.has("elements_private/2397"),"owner exit cancels pending cue")
 check(voices.all(func(v):return not is_instance_valid(v) or not v.playing),"cancelled owner has no playing voices")
 heard.clear();voices.clear()
 for i in 32:
  AV.play_event_sequence(event(100+i,"full-board:%d"%i,"parallel"),{})
 check(heard.size()==32,"full-board simultaneous original cues all start")
 var unique:Dictionary={}
 for voice in voices:
  if is_instance_valid(voice) and voice.playing:unique[voice.get_instance_id()]=true
 check(unique.size()==32,"full-board voices are independent, without twelve-voice stealing")
 AV.cancel_owner(8181)
 check(AudioMgr._private_sfx_voices.is_empty(),"owner exit releases dynamic private voices")
 # Shared root lightning restarts; independent target fire clips overlap.
 for row:Dictionary in AV.Placements.ROWS:
  if int(row.offset) in [767627,767654,6147071]:AV.placement_stream(row)
 heard.clear()
 AV.play_event_sequence(event(42,"storm-first:1","thunderstorm"),{})
 await get_tree().create_timer(0.03).timeout
 AV.play_event_sequence(event(43,"storm-second:1","thunderstorm"),{})
 await get_tree().create_timer(0.25).timeout
 check(heard.count("elements_private/33")==3,"shared lightning restart cancels prior pending second cue")
 AV.cancel_owner(8181);heard.clear()
 AV.play_event_sequence(event(42,"rain-first:1","rain of fire"),{})
 AV.play_event_sequence(event(43,"rain-first:2","rain of fire"),{})
 await get_tree().create_timer(0.6).timeout
 check(heard.count("elements_private/2412")==2,"independent target fire clips overlap")
 AV.cancel_owner(8181);heard.clear()
 AV.play_event_sequence(event(42,"rain-replaced:1","rain of fire"),{})
 AV.play_event_sequence(event(42,"rain-replaced-next:1","adrenaline"),{})
 await get_tree().create_timer(0.6).timeout
 check(not heard.has("elements_private/2412"),"replacement cancels pending target fire")
 AV.cancel_owner(8181);heard.clear()
 AV.play_event_sequence(event(42,"rain-cancelled:1","rain of fire"),{})
 AV.cancel_owner(8181)
 await get_tree().create_timer(0.6).timeout
 check(heard.is_empty(),"owner cancellation suppresses delayed fire")
 print("AUDIO LIFETIMES: %d failures"%failures)
 AudioMgr.request_quit(0 if failures==0 else 1)
