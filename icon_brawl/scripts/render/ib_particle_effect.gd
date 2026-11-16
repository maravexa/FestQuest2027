extends Node2D
## Existing 2D particle presets projected over the side-on world. Decoration only.
var world_pos: Vector3
var camera: Camera3D
var container: SubViewportContainer
var emitter: CPUParticles2D
var authored_amount := 0
func configure(preset: Resource, pos: Vector3, view: Camera3D, surface: SubViewportContainer) -> void:
 world_pos=pos;camera=view;container=surface
 var companion: Node2D=preset.make_companion(80.0)
 if companion!=null:add_child(companion)
 else:
  emitter=CPUParticles2D.new();preset.apply_to(emitter,80.0)
  emitter.one_shot=true;authored_amount=emitter.amount
  ParticleQuality.apply_to(emitter,&"brawl");add_child(emitter)
 ParticleQuality.track(self,&"brawl")
 MiniGameSettings.video_changed.connect(_quality_changed)
 var timer:=Timer.new();timer.one_shot=true;timer.wait_time=clampf(float(preset.lifetime)+0.2,0.2,3.0)
 add_child(timer);timer.timeout.connect(queue_free);timer.start()
func _quality_changed(game: StringName, key: StringName) -> void:
 if game==&"brawl" and key in [&"", &"particle_quality"] and is_instance_valid(emitter):
  emitter.amount=maxi(1,ParticleQuality.scaled_amount(authored_amount,&"brawl"))
func _process(_delta: float) -> void:
 if not is_instance_valid(camera) or not is_instance_valid(container):queue_free();return
 visible=not camera.is_position_behind(world_pos)
 var vp_size:=Vector2(camera.get_viewport().size)
 if vp_size.x<=0 or vp_size.y<=0:visible=false;return
 var origin:=camera.unproject_position(world_pos)
 global_position=container.global_position+origin*container.size/vp_size
 var right:=camera.unproject_position(world_pos+Vector3.RIGHT)
 var pixel_per_unit:=((right-origin)*container.size/vp_size).length()
 scale=Vector2.ONE*clampf(pixel_per_unit/60.0,0.25,3.0)
