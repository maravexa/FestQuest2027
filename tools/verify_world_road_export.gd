extends Node3D

const Lab := preload("res://ff27/scripts/roads/road_lab_map.gd")
const Store := preload("res://ff27/scripts/world_packs/world_pack_store.gd")
const PACK := "export_proof"
var _checked := 0
var _failures := 0


func _ready() -> void:
	var isolated := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Release proof requires its own empty user-data root.")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	if not _check(not OS.has_feature("editor"), "Actual Linux release binary has no editor feature"):
		_finish()
		return
	add_child(MapContext.new())
	var host := Node3D.new()
	host.name = "MapContainer"
	add_child(host)
	var outgoing := Node3D.new()
	host.add_child(outgoing)
	var router := MapRouter.new()
	router.map_container_path = NodePath("../MapContainer")
	add_child(router)
	_check(router._scene_path_for(Lab.ID).is_empty(), "Without an explicitly enabled pack, the route is unavailable")
	var pack_path := Store.DIR.path_join(PACK).path_join(Store.MANIFEST)
	var pack := {
		"schema": 1, "pack_id": PACK, "map_id": str(Lab.ID), "base_sha256": Lab.base_sha256(),
		"operations": [
			{"table":"nodes","id":"export_west","op":"add","value":{"position":[-330,.08,-110],"grade":0}},
			{"table":"nodes","id":"export_center","op":"add","value":{"position":[-275,.08,-110],"grade":0}},
			{"table":"nodes","id":"export_east","op":"add","value":{"position":[-214,.08,-110],"grade":0}},
			{"table":"nodes","id":"export_branch","op":"add","value":{"position":[-275,.08,-155],"grade":0}},
			{"table":"segments","id":"export_west_road","op":"add","value":{"from":"export_west","to":"export_center","profile":"gravel"}},
			{"table":"segments","id":"export_east_road","op":"add","value":{"from":"export_center","to":"export_east","profile":"gravel"}},
			{"table":"segments","id":"export_branch_road","op":"add","value":{"from":"export_center","to":"export_branch","profile":"gravel"}},
			{"table":"parking","id":"export_apron","op":"add","value":{
				"segment":"export_east_road","polygon":[[-265,.08,-106.85],[-243,.08,-106.85],[-243,.08,-82],[-265,.08,-82]],
				"access":[-253,.08,-106.85]}}
		],
	}
	_write(pack_path, pack)
	_check(router._scene_path_for(Lab.ID).is_empty(), "Installing a valid pack is not permission to activate it")
	_write(Store.DIR.path_join("enabled.json"), {"schema":1, "maps":{str(Lab.ID):[PACK]}})
	var stale := pack.duplicate(true)
	stale.base_sha256 = "old map revision".sha256_text()
	_write(pack_path, stale)
	var stale_entered := await router.load_map_under_veil(Lab.ID)
	_check(not stale_entered and host.get_child_count() == 1 and host.get_child(0) == outgoing
		and not router.last_world_pack_error.is_empty(),
		"An enabled stale pack cannot replace the outgoing world; it reports why")
	_write(pack_path, pack)
	if not _check(router._scene_path_for(Lab.ID) == Lab.PATH, "Valid enabled release pack opens the actual MapRouter route"):
		_finish()
		return
	var arrived := await router.load_map_under_veil(Lab.ID)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var lab: Node3D = MapContext.instance.active_map
	if not _check(arrived and is_instance_valid(lab) and lab.get_script() == Lab and not lab._road_revision.is_empty(),
			"Exported app mounts the production Road Lab scene and compiled revision"):
		_finish()
		return
	_check(not lab.has_road_graph_authoring() and not lab.allow_game_save(),
		"The released map never exposes editor capabilities or player save writes")
	_check(_road_hit(Vector3(-297,.08,-110)) and _road_hit(Vector3(-256,.08,-110))
		and _road_hit(Vector3(-232,.08,-110)) and _road_hit(Vector3(-275,.08,-135))
		and _road_hit(Vector3(-253,.08,-96)),
		"Real physics sees the road on both sides of its seam, the T branch and parking apron")
	_write(Store.DIR.path_join("enabled.json"), {"schema":1, "maps":{str(Lab.ID):[]}})
	_check(router._scene_path_for(Lab.ID).is_empty() and _road_hit(Vector3(-256,.08,-110)),
		"Disabling blocks future entry without yanking collision from under an active visit")
	_finish()


func _road_hit(point: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * .5, point - Vector3.UP * .25, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.collider.is_in_group("authored_road_surface") and absf(hit.position.y-point.y)<.004


func _write(path: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "Temporary manifest write failed")
		return
	file.store_buffer(JSON.stringify(data).to_utf8_buffer())
	file.flush()
	if file.get_error() != OK:
		_check(false, "Temporary manifest flush failed")
	file.close()


func _check(condition: bool, label: String) -> bool:
	_checked += 1
	if condition:
		print("FQ EXPORT PASS: " + label)
	else:
		_failures += 1
		push_error("FQ EXPORT FAIL: " + label)
	return condition


func _finish() -> void:
	print("FQ EXPORT: %d/%d passed" % [_checked - _failures, _checked])
	get_tree().quit(int(_failures > 0))
