## Disposable authoring and read-only World Pack test world.
## The flat terrain is intentional. Rochester's elevation and dependencies
## still belong to the surveyed production adapter, not this editor world.
extends OverworldMap

const ID := &"fq_road_lab"
const PATH := "res://ff27/scenes/maps/map_fq_road_lab.tscn"
const AREA := Rect2(-360.0,-190.0,520.0,300.0)
const GROUND_Y := 0.0
const ROAD_Y := .08
const Session := preload("res://ff27/scripts/roads/road_authoring_session.gd")
const Store := preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const ChunkView := preload("res://ff27/scripts/roads/world_road_chunk_view.gd")
const PackRuntime := preload("res://ff27/scripts/world_packs/world_pack_runtime.gd")
const RideSurface := preload("res://ff27/scripts/rochester/rochester_ride_surface.gd")
const Vehicle := preload("res://ff27/scripts/rochester/rochester_vehicle.gd")

var _runtime: RefCounted
var _core_store: RefCounted
var _core_error := ""
var _pack_error := ""
var _ride: CharacterBody3D
var _road_revision := ""
var _entry_prepared := {}


static func base_sha256() -> String:
	return "festquest-road-lab|local-meters|ground0|bounds:-360,-190,520,300|v1".sha256_text()


## Called by MapRouter before replacing the outgoing map. A player export
## can only enter with a validated, nonempty pack snapshot in lab bounds.
func prepare_world_for_entry() -> bool:
	var result:=_stage_source()
	if not result.get("ok",false) or result.get("pack_ids",[]).is_empty() \
			or result.snapshot.chunks.is_empty() or not _within_lab(result.snapshot):
		_pack_error=_issue(result)
		return false
	_entry_prepared=result
	return true


func _stage_source() -> Dictionary:
	var seed: Dictionary=Session.blank(str(ID))
	if _core_store==null:
		_core_store=Store.new(str(ID),base_sha256(),ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else "")
	if _runtime==null:
		_runtime=PackRuntime.new()
	var saved: Dictionary=_core_store.load_core()
	if not saved.ok:
		_core_error=saved.message
		return {"ok":false,"errors":[{"message":_core_error}]}
	if saved.found:
		seed=saved.graph
	return _runtime.prepare(str(ID),base_sha256(),seed)


func _ready() -> void:
	_make_ground()
	if not _entry_prepared.is_empty():
		_mount_world(_entry_prepared)
		_entry_prepared={}
	else:
		var candidate:=_stage_source()
		if not candidate.ok or not _mount_world(candidate):
			_pack_error=_issue(candidate)
			var saved: Dictionary=_core_store.load_core()
			var seed: Dictionary=saved.graph if saved.ok and saved.found else Session.blank(str(ID))
			var fallback: Dictionary=_runtime.prepare(str(ID),base_sha256(),seed,true)
			if not fallback.ok or not _mount_world(fallback):
				_core_error=_issue(fallback)
				var blank: Dictionary=_runtime.prepare(str(ID),base_sha256(),Session.blank(str(ID)),true)
				_mount_world(blank)
	_make_ride()


func _mount_world(candidate: Dictionary) -> bool:
	if not candidate.get("ok",false) or not _within_lab(candidate.snapshot):
		return false
	var stage:=Node3D.new()
	stage.name="CookedRoads"
	for item: Dictionary in candidate.snapshot.chunks.values():
		var body: Dictionary=item.body
		var chunk:=ChunkView.create(body)
		var contact:=chunk.get_node_or_null("AuthoredRoadCollision")
		if contact!=null:
			contact.add_to_group(RideSurface.ROAD,true)
		stage.add_child(chunk)
	if not _runtime.publish(candidate.revision):
		stage.free()
		return false
	_road_revision=candidate.revision
	add_child(stage)
	return true


static func _within_lab(snapshot: Dictionary) -> bool:
	# Fail before the outgoing world is removed. Keep room for the ground and
	# an on-foot escape even if a third-party module targets arbitrary coordinates.
	for item: Dictionary in snapshot.chunks.values():
		for channel: String in ["pavement","parking"]:
			for record: Dictionary in item.body[channel].values():
				for triangle: Array in record.triangles_mm:
					for v: Array in triangle:
						if not AREA.grow(-.1).has_point(Vector2(v[0],v[2])*.001) or v[1]<0 or v[1]>25_000:
							return false
	return true


func has_road_graph_authoring() -> bool:
	return OS.has_feature("editor") and DevTools.is_dev_tools_enabled()


func road_graph_authoring_source() -> Dictionary:
	return {"map_id":str(ID),"base_sha256":base_sha256(),"graph":Session.blank(str(ID)),
		"label":"Road Lab","profile_id":"painted_pavement","editable_network":true,"bounds":AREA.grow(-.2),
		"height":ROAD_Y,"errors":_core_error if not _core_error.is_empty() else _pack_error}


func allow_game_save() -> bool:
	return false


func ready_for_motion(p: Vector3) -> bool:
	return p.is_finite() and AREA.has_point(Vector2(p.x,p.z))


func elevation_at(_x: float, _z: float) -> float:
	return GROUND_Y


func prepare_for_map_exit() -> void:
	if is_instance_valid(_ride) and is_instance_valid(_ride.driver):
		_ride.release_driver(false)


func is_driving() -> bool:
	return is_instance_valid(_ride) and is_instance_valid(_ride.driver)


func _unhandled_input(event: InputEvent) -> void:
	if GameplayInputGuard.blocked(self) or not is_instance_valid(_ride) \
			or MapContext.instance==null or not is_instance_valid(MapContext.instance.player):
		return
	if is_driving() and event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		_ride.adjust_drive_zoom(-1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact"):
		if is_driving():
			_ride.try_exit(true)
			get_viewport().set_input_as_handled()
		elif _ride.try_enter(MapContext.instance.player,true):
			get_viewport().set_input_as_handled()


func _make_ground() -> void:
	var box:=BoxMesh.new()
	box.size=Vector3(AREA.size.x,.40,AREA.size.y)
	var land:=MeshInstance3D.new()
	land.mesh=box
	land.position=Vector3(AREA.get_center().x,GROUND_Y-.20,AREA.get_center().y)
	var material:=StandardMaterial3D.new()
	material.albedo_color=Color("#657052")
	material.roughness=1.0
	land.material_override=material
	add_child(land)
	var body:=StaticBody3D.new()
	body.position=land.position
	body.add_to_group(RideSurface.GROUND,true)
	add_child(body)
	var physical:=BoxShape3D.new()
	physical.size=box.size
	var collider:=CollisionShape3D.new()
	collider.shape=physical
	body.add_child(collider)


func _make_ride() -> void:
	_ride=Vehicle.new()
	_ride.world_map=self
	_ride.name="Sedan"
	_ride.position=Vector3(-310,0.42,-76)
	_ride.rotation.y=-PI*.5
	add_child(_ride)


static func _issue(result: Dictionary) -> String:
	var errors: Array=result.get("errors",[])
	return str(errors[0].get("message","Invalid road data.")) if not errors.is_empty() else "Road data falls outside the Lab or did not activate."
