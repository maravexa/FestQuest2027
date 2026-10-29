extends Node
const Library=preload("res://shared/util/particle_preset_library.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
func _ready():
 if not Guard.require_isolated("Export particles"):
  AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var overlay := AttackArrowsOverlay.new()
 overlay.set_particle_quality_game(&"iconic_elements")
 add_child(overlay)
 var entries := Library.effective_entries(&"iconic_elements")
 if entries.size()!=59:failures+=1
 for quality in [0,1,3]:
  MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",quality)
  var emitted := 0
  for entry: Dictionary in entries:
   overlay.play_particle_at(Vector2(400,300),StringName(entry.preset.preset_id),Constants.ElementType.NONE)
   await get_tree().process_frame
   var active := false
   for effect in overlay._particle_effects:
    var particles=effect.get("_particles")
    if is_instance_valid(particles) and particles.emitting and particles.amount>0 and particles.is_visible_in_tree():active=true
    # Some presets deliberately render a procedural shape instead of particles.
    if int(entry.preset.visual_mode)!=0 and effect.is_visible_in_tree():active=true
   if active:emitted+=1
   if (quality==0 and active) or (quality>0 and not active):
    failures+=1;push_error("Emitter mismatch %s quality %d"%[entry.preset.preset_id,quality])
   if active and str(entry.preset.preset_id)=="iconic_elements_air_gust" and DisplayServer.get_name()!="headless":
    await get_tree().create_timer(0.1).timeout
    await RenderingServer.frame_post_draw
    get_viewport().get_texture().get_image().save_png(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/particles-%d.png"%quality)
   for effect in overlay._particle_effects.duplicate():effect.queue_free()
   await get_tree().process_frame
  print("PARTICLE_QUALITY|",quality,"|resolved=",entries.size(),"|active=",emitted)
 print("EXPORT PARTICLES: %d failures"%failures)
 AudioMgr.request_quit(0 if failures==0 else 1)
