extends Node
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
 checks += 1
 if not ok:
  failures += 1
  push_error(label)
func _ready() -> void:
 if not Guard.require_isolated("Placement audio"):
  AudioMgr.request_quit(2)
  return
 run.call_deferred()
func run() -> void:
 check(AV.private_enabled(), "private source enabled by test environment")
 for row: Dictionary in AV.Placements.ROWS:
  var stream := AV.placement_stream(row) as AudioStreamWAV
  check(stream != null, "placement exists %s" % row.offset)
  if stream == null: continue
  var definition: Dictionary = AV.Placements.DEFINITIONS[str(row.sound_id)]
  var rate: float = [5512.5,11025.0,22050.0,44100.0][(int(definition.flags)>>2)&3]
  var begin := int(row.in_sample) if row.in_sample != null else 0
  var end := int(row.out_sample) if row.out_sample != null else int(round(float(definition.samples)*44100.0/rate))
  var loops := int(row.loop_count) if row.loop_count != null else 1
  var frames := int(round((float(end-begin)/44100.0+1.0/rate)*float(AudioServer.get_mix_rate())))
  check(stream.data.size() == frames*loops*4,"inclusive duration %s" % row.offset)
  check(str(stream.get_meta("original_sha256")) == AV.HASHES.SHA256[str(row.sound_id)],"source identity %s" % row.offset)
  var nonzero := false
  for i in range(0, stream.data.size(), 4):
   if abs(stream.data.decode_s16(i)) > 2:
    nonzero = true
    break
  check(nonzero,"audible PCM %s" % row.offset)
  if not OS.get_environment("PARITY_PCM_DIR").is_empty():
   stream.save_to_wav(OS.get_environment("PARITY_PCM_DIR")+"/%s.wav"%row.offset)
   print("SAVED_PCM|",row.offset)
  print("PLACEMENT_PCM|",row.offset,"|",stream.data.size(),"|",nonzero)
  AV._placement_streams.clear()
  await get_tree().process_frame
 print("PLACEMENT AUDIO: %d checks; %d failures" % [checks,failures])
 AudioMgr.request_quit(0 if failures == 0 else 1)
