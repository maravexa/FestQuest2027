extends Node3D
## Contract exercise for the real ambient controller and a private native crowd preview.

const View := preload("res://ff27/scripts/rochester/rochester_character_view.gd")
const Pedestrians := preload("res://ff27/scripts/rochester/rochester_ambient_pedestrians.gd")
var _failed := 0
var _ambient: Node3D
var _eye := Vector3.ZERO


func _ready() -> void:
	var profile := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/"):
		get_tree().quit(2)
		return
	call_deferred("_exercise",profile)


func _exercise(profile: String) -> void:
	var chosen := PlayerCharacter.get_selected_id()
	var cosmetics := PlayerCharacter.get_selected_cosmetics()
	var equipment := EquipmentMgr.serialize()
	_ambient = Pedestrians.new()
	add_child(_ambient)
	_ambient.configure(null)
	_add_footpaths(0.0, "South")
	_add_footpaths(510.0, "North")
	var begin := Time.get_ticks_usec()
	for i in range(100):
		_ambient.tick(0.04,Vector3.ZERO)
	var warm_ms := float(Time.get_ticks_usec()-begin)/1000.0
	var stats: Dictionary = _ambient.render_stats()
	_check("18 clothed street actors after bounded mounting",stats.active == 18)
	_check("all four seeded styles and at most four templates",stats.templates == 4)
	_check("no pedestrian collision shapes or physics bodies",_ambient.find_children("*","CollisionObject3D",true,false).is_empty()
		and _ambient.find_children("*","CollisionShape3D",true,false).is_empty())
	var views: Array[Node3D] = []
	var signatures: Dictionary = {}
	for actor: Dictionary in _ambient._actors.values():
		var view: Node3D = actor.view
		if not is_instance_valid(view):
			continue
		views.append(view)
		var style: int = view.get_meta(&"street_style")
		signatures[style] = true
		_check("view has Creator bone and garment",not view.find_children("*","Skeleton3D",true,false).is_empty()
			and not view.find_children("CharOutfit_*","MeshInstance3D",true,false).is_empty())
	_check("seeded outfits vary without touching the player's wardrobe",signatures.size() == 4 and PlayerCharacter.get_selected_id()==chosen
		and PlayerCharacter.get_selected_cosmetics()==cosmetics and EquipmentMgr.serialize()==equipment)
	if not views.is_empty():
		var view := views[0]
		var animation: AnimationPlayer = view.get_node("StreetAnimation")
		view.update_gait(true,0.16,0.0)
		var pose01 := animation.current_animation_position
		view.update_gait(true,0.51,0.0)
		_check("walk clip advances on the existing skeleton",animation.current_animation==&"walk"
			and not is_equal_approx(pose01,animation.current_animation_position))
		view.update_gait(false,0.20,0.0)
		_check("waiting pedestrian selects real idle clip",animation.current_animation==&"idle")
	var driver := View.driver_mesh()
	_check("driver is a bounded, pre-baked MakeHuman mesh, not a skeleton per car",driver!=null and driver.get_surface_count()==1
		and driver.get_meta(&"creator_asset") == &"makehuman"
		and (driver.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() <= 6600*3)
	if driver!=null:
		_check("driver extent normalized at seating pelvis",driver.get_aabb().size.y>0.40 and driver.get_aabb().end.y>0.4)
	var stable_stats: Dictionary = _ambient.render_stats()
	var samples: Array[float]=[]
	for i in range(500):
		begin=Time.get_ticks_usec()
		_ambient.tick(1.0/60.0,Vector3.ZERO)
		samples.append(float(Time.get_ticks_usec()-begin)/1000.0)
	samples.sort()
	print("FQ_STREET_COST warm_100ms=",warm_ms," p50_tick_ms=",samples[250]," p95_tick_ms=",samples[475]," stats=",stable_stats)
	_check("steady-state pooled population remains at cap without construction",_ambient.render_stats()==stable_stats)
	for i in range(150):
		_ambient.tick(0.04,Vector3(510,0,0))
	_check("moving between streamed neighborhoods reuses at most 18 live/parked views",_ambient.render_stats().active==18
		and _ambient.render_stats().created<=18 and _ambient.render_stats().templates==4)
	for i in range(120):
		_ambient.tick(0.04,Vector3.ZERO)
	_check("same neighborhood/path recovers the same seeded appearance",_ambient.render_stats().active==18
		and _ambient._actors.values().all(func(actor:Dictionary)->bool: return actor.style==actor.view.get_meta(&"street_style")))
	if OS.has_environment("FQ_STREET_CAPTURE") and DisplayServer.get_name() != "headless" and _failed==0:
		_ambient.hide()
		await _capture(profile)
	get_tree().quit(0 if _failed == 0 else 1)


func _add_footpaths(x: float, label: String) -> void:
	var tile := Node3D.new()
	tile.name = label
	tile.position.x = x
	add_child(tile)
	var paths: Array = []
	for i in range(24):
		var longitudinal := float(i%12)*2.5-13.0
		var lane_x := x + (-6.0 if i<12 else 6.0)
		var a := Vector3(lane_x,0,longitudinal)
		paths.append(PackedVector3Array([a,a+Vector3(0,0,5.0)]))
	_ambient.register_walks(tile,paths)


func _capture(profile: String) -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#8fadc5")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#e5eafa")
	environment.environment.ambient_light_energy = 0.56
	add_child(environment)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48,35,0)
	key.light_energy = 1.2
	add_child(key)
	var ground := MeshInstance3D.new()
	var pavement := PlaneMesh.new()
	pavement.size = Vector2(38,24)
	ground.mesh = pavement
	var paving := StandardMaterial3D.new()
	paving.albedo_color=Color("#767b80")
	ground.material_override=paving
	add_child(ground)
	var camera := Camera3D.new()
	add_child(camera)
	camera.position=Vector3(4.6,2.55,-7.9)
	camera.look_at(Vector3(0,0.98,0))
	camera.fov=53
	camera.make_current()
	var crowd: Array[Node3D]=[]
	for i in range(4):
		var model := View.new()
		add_child(model)
		model.position=Vector3((float(i)-1.5)*1.95,0,float(i%2)*-0.15)
		model.rotation.y=-0.22+float(i)*0.14
		model.build_from_creator(i)
		crowd.append(model)
	for frame in range(40):
		for i in crowd.size():
			crowd[i].update_gait(i%2==0,1.0/60.0,35.0)
		await RenderingServer.frame_post_draw
	_check("native wide view captured four styled Creator actors",get_viewport().get_texture().get_image()
		.save_png(profile+"/street-wide.png")==OK)
	camera.position=Vector3(-0.95,1.55,-3.9)
	camera.look_at(Vector3(-1.0,1.14,0))
	camera.fov=52
	for frame in range(28):
		for i in crowd.size():
			crowd[i].update_gait(i%2==0,1.0/60.0,12.0)
		await RenderingServer.frame_post_draw
	_check("native closer walk/idle view captured",get_viewport().get_texture().get_image()
		.save_png(profile+"/street-close.png")==OK)


func _check(label: String, ok: bool) -> void:
	if not ok:
		_failed+=1
	print("FQ_STREET ", "PASS " if ok else "FAIL ",label)
