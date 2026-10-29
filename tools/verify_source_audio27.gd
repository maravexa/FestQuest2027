extends Node
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Bundle = preload("res://mods/iconic_elements/scripts/private_audio_bundle.gd")
var failures := 0
var checks := 0
func check(ok: bool, message: String) -> void:
 checks += 1
 if not ok: failures += 1;push_error(message)
func _ready() -> void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("SourceAudio27"):get_tree().quit(2);return
 check(OS.get_environment("ICONIC_PRIVATE_AUDIO").is_empty(),"no private environment switch")
 check(OS.get_environment("ICONIC_PRIVATE_AUDIO_DIR").is_empty(),"no external path")
 check(Bundle.source_enabled() and AV.private_enabled(),"ordinary editor project automatically resolves private source")
 check(not Bundle.enabled(),"no manual import/enable preference")
 for id: String in AV.HASHES.SHA256:
  var stream = AV.original_stream(id)
  check(stream != null and stream.get_length()>0,"load/decode "+id)
  if stream != null:
   var h=HashingContext.new();h.start(HashingContext.HASH_SHA256);h.update(stream.data)
   check(h.finish().hex_encode()==AV.HASHES.SHA256[id],"identity "+id)
 check(not Bundle.reference_pcm("2475").is_empty(),"reference PCM available without external bundle")
 DevTools.set_dev_tools_enabled(false)
 check(AV.jukebox_entries().is_empty(),"developer jukebox gate")
 DevTools.set_dev_tools_enabled(true)
 var entries=AV.jukebox_entries()
 check(entries.size()==33,"all 33 definitions including music")
 for id: String in AV.CLIP_LABELS:
  check(entries.any(func(e):return str(e.id)=="elements_private/"+id and e.title==AV.clip_title(id)),"shared label and numeric identity "+id)
 for id: String in ["2479","2496","2520"]:check(AV.clip_title(id).contains("tentative"),"uncertainty label "+id)
 check(AV.original_ids({"type":"ability_target","ability_name":"Reverse Time"})==["2441"],"Reverse Time requested clock")
 check(AV.original_ids({"type":"ability_target","ability_name":"Precognition"})==["2441"],"Precognition original hasten preserved")
 check(str(AV.placement_for("2441","rewind").label)=="hasten","clock keeps actual placement trim metadata")
 print("SOURCE AUDIO27: ",checks," checks; ",failures," failures")
 get_tree().quit(1 if failures else 0)
