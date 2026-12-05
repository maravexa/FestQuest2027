extends Node3D

const RoadsPanel := preload("res://ff27/scripts/roads/road_graph_document_panel.gd")
const Lab := preload("res://ff27/scripts/roads/road_lab_map.gd")
const Store := preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const PackStore := preload("res://ff27/scripts/world_packs/world_pack_store.gd")

var _pass := 0
var _fail := 0


class FixtureDriver extends CharacterBody3D:
	var enabled := true

	func set_input_enabled(on: bool) -> void:
		enabled=on

	func is_input_enabled() -> bool:
		return enabled


class DisposableStore extends Store:
	func _core_path() -> String:
		return "user://road_lab_proof/" + _map_id + SUFFIX


func _ready() -> void:
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	add_child(MapContext.new())
	var host:=Node3D.new()
	host.name="MapContainer"
	add_child(host)
	var router:=MapRouter.new()
	router.map_container_path=NodePath("../MapContainer")
	add_child(router)
	var store:=DisposableStore.new(str(Lab.ID),Lab.base_sha256())
	get_tree().node_added.connect(func(node: Node) -> void:
		if node.get_script()==Lab:
			node._core_store=store)
	DevTools.set_dev_tools_enabled(false)
	_check(router._scene_path_for(Lab.ID).is_empty(),"Non-Dev routing cannot open this test world")
	DevTools.set_dev_tools_enabled(true)
	router.load_map(Lab.ID)
	var lab: Node3D=MapContext.instance.active_map
	if not _check(is_instance_valid(lab) and lab.map_id==Lab.ID and lab.has_road_graph_authoring()
			and lab.get_node("CookedRoads").get_child_count()==0,"Real MapRouter opens a blank collidable Road Lab"):
		_finish()
		return
	_check(not FF27SaveManager.save_game("road_lab_must_not_save") and not FF27SaveManager.has_save("road_lab_must_not_save"),
		"Disposable world cannot write player saves")
	var panel:=RoadsPanel.new()
	panel.custom_minimum_size=Vector2(620,540)
	panel.position=(get_viewport().get_visible_rect().size-Vector2(620,540))*.5
	add_child(panel)
	panel.open_source(lab.road_graph_authoring_source())
	panel._store=store
	panel._reload()
	await get_tree().process_frame
	await get_tree().process_frame
	for p: Vector2 in [Vector2(-330,-76),Vector2(-245,-76),Vector2(-203,-70),Vector2(-160,-70),Vector2(-98,-76),Vector2(48,-76)]:
		_pick(panel,p)
	_press(panel,"Apply")
	_check(panel._graph.segments.size()==1,"Six actual preview clicks make a curved road: "+panel._status.text)
	panel._mode.select(1)
	_pick(panel,Vector2(-131,-72.8))
	_pick(panel,Vector2(-125,-140))
	_press(panel,"Apply")
	_check(panel._graph.segments.size()==3,"Snap T button splits the old centreline and creates the joined branch: "+panel._status.text)
	panel._mode.select(2)
	_pick(panel,Vector2(-25,-72.55))
	_press(panel,"Apply")
	_check(panel._graph.parking.size()==1,"Parking click adds the approved curb apron: "+panel._status.text)
	if _fail>0:
		_finish()
		return
	_press(panel,"Undo")
	_check(panel._graph.parking.is_empty(),"Undo button removes the apron")
	_press(panel,"Redo")
	_check(panel._graph.parking.size()==1,"Redo button restores the apron")
	_press(panel,"Save Roads to Core")
	var saved: Dictionary=store.load_core()
	_check(saved.ok and saved.found and lab.get_node("CookedRoads").get_child_count()==0,
		"Core Save persists the draft but never changes a live drive")
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if OS.get_environment("FQ_LAB_CAPTURE")=="1" and DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(root+"/road-lab-editor.png")
	panel.hide()

	# User-installed pack goes through the actual Lab runtime and cold map
	# reload; its addition is fully map-owned and never merged into Core.
	var pack:="lab_extension"
	var pack_doc:={"schema":1,"pack_id":pack,"map_id":str(Lab.ID),"base_sha256":Lab.base_sha256(),"operations":[
		{"table":"nodes","id":pack+"_start","op":"add","value":{"position":[80,.08,13],"grade":0}},
		{"table":"nodes","id":pack+"_end","op":"add","value":{"position":[122,.08,13],"grade":0}},
		{"table":"segments","id":pack+"_road","op":"add","value":{"from":pack+"_start","to":pack+"_end","profile":"gravel"}}
	]}
	_write(PackStore.DIR.path_join(pack).path_join(PackStore.MANIFEST),pack_doc)
	_write(PackStore.DIR.path_join("enabled.json"),{"schema":1,"maps":{str(Lab.ID):[pack]}})
	router.load_map(Lab.ID)
	await get_tree().physics_frame
	await get_tree().physics_frame
	lab=MapContext.instance.active_map
	var extension:=Vector3(103,.08,13)
	var entry:=Vector3(-25,.08,-68.5)
	_check(_road_hit(extension) and _road_hit(entry) and _road_hit(Vector3(-256,.08,-75.45)),
		"Reload adopts real mod surface plus independent Core road/seam/parking collision: "+lab._pack_error)
	var touched_revision: String=lab._road_revision
	_write(PackStore.DIR.path_join("enabled.json"),{"schema":1,"maps":{str(Lab.ID):[]}})
	router.load_map(Lab.ID)
	await get_tree().physics_frame
	await get_tree().physics_frame
	lab=MapContext.instance.active_map
	_check(not _road_hit(extension) and _road_hit(entry) and touched_revision!=lab._road_revision and
		store.load_core().revision==saved.revision,"Disabling pack removes its real artwork/collision without changing Core")
	await _drive(lab)
	if OS.get_environment("FQ_LAB_CAPTURE")=="1" and DisplayServer.get_name()!="headless":
		await _capture_laboratory()
	var template_path := "res://plugin_api/templates/world_packs/road_lab_sample/world_pack.json"
	var sample: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(template_path))
	_write(PackStore.DIR.path_join("road_lab_sample").path_join(PackStore.MANIFEST),sample)
	_write(PackStore.DIR.path_join("enabled.json"),{"schema":1,"maps":{str(Lab.ID):["road_lab_sample"]}})
	DevTools.set_dev_tools_enabled(false)
	var previous:=lab.get_instance_id()
	router.load_map(Lab.ID)
	await get_tree().physics_frame
	await get_tree().physics_frame
	lab=MapContext.instance.active_map
	if _check(lab.get_instance_id()!=previous and not lab.has_road_graph_authoring()
			and _road_hit(Vector3(-256,.08,-75.45)) and _road_hit(entry),
			"Distributed sample mounts real T and parking via the read-only route with DEV TOOLS off"):
		await _drive(lab)
	_finish()


func _pick(panel: VBoxContainer, point: Vector2) -> void:
	var scale: float=panel._preview._fit(panel._source.bounds)
	var origin: Vector2=panel._preview._origin(panel._source.bounds,scale)
	var event:=InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_LEFT
	event.pressed=true
	event.position=origin+point*scale
	panel._preview.gui_input.emit(event)


func _press(node: Node, title: String) -> void:
	for child: Node in node.find_children("*","Button",true,false):
		if child.text==title:
			child.pressed.emit()
			return
	_check(false,"Button exists: "+title)


func _road_hit(point: Vector3) -> bool:
	var ray:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.35,point-Vector3.UP*.35,1)
	var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.collider.is_in_group("authored_road_surface") and absf(hit.position.y-point.y)<.004


func _drive(lab: Node3D) -> void:
	var ride: CharacterBody3D=lab.get_node("Sedan")
	var driver:=FixtureDriver.new()
	driver.collision_layer=0
	driver.collision_mask=1
	add_child(driver)
	driver.global_position=ride.global_position+Vector3(0,1,-2)
	if not _check(ride.try_enter(driver),"Mount the real production sedan in the Road Lab"):
		return
	var samples:=0
	var iterations:=0
	Engine.time_scale=2.5
	Input.action_press("move_forward",.30)
	while ride.global_position.x < -248 and iterations<680:
		await get_tree().physics_frame
		samples+=int(ride.is_on_floor())
		iterations+=1
	Input.action_release("move_forward")
	Engine.time_scale=1.0
	_check(ride.global_position.x>=-248 and samples>=iterations*.88 and absf(ride.global_position.z+76)<1.2,
		"Production sedan drives across x=-256 tile seam at %.2f, grounded %d/%d frames" %
		[ride.global_position.x,samples,iterations])
	ride.release_driver(false)


func _capture_laboratory() -> void:
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-58,-42,0)
	sun.light_energy=1.1
	sun.shadow_enabled=true
	add_child(sun)
	var aerial:=Camera3D.new()
	aerial.position=Vector3(-177,145,78)
	aerial.fov=62
	add_child(aerial)
	aerial.look_at(Vector3(-146,.1,-79))
	aerial.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(
		OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/road-lab-aerial.png")


static func _write(path: String, doc: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file:=FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(doc))
	file.close()


func _check(value: bool, label: String) -> bool:
	if value:
		_pass+=1
		print("FQ_LAB PASS ",label)
	else:
		_fail+=1
		push_error("FQ_LAB FAIL "+label)
	return value


func _finish() -> void:
	print("FQ_LAB SUMMARY %s passed %s failed" % [_pass,_fail])
	get_tree().quit(int(_fail>0))
