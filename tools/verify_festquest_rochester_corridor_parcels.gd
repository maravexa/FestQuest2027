## Real game boot with the production GIS, shared corridor source and actual
## road section, junction, terrain, and lot data. No private imported parcels.
extends "res://tools/verify_festquest_rochester.gd"

const Lots = preload("res://ff27/scripts/rochester/rochester_corridor_parcels.gd")
const DATA := "res://ff27/data/rochester/rochester-south-broad-pilot.json"


func _exercise() -> void:
	var tree := get_tree()
	var began := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-began>60_000:
			_check("reached Rochester after game menu",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var sha := FileAccess.get_sha256(map.GIS_PATH)
	var args := [manifest,sha,map._roads,map._sample_production_sections,map._network_junctions.by_tile,map.LANDMARKS,map._grade.sample]
	var cooked := Lots.compile.callv(args) as Dictionary
	print("FQ_CORRIDOR_PARCELS accepted=",cooked.accepted.size()," protected=",cooked.protected_pieces,
		" denied=", cooked.blocked.size()," diagnoses=",cooked.blocked.values())
	_check("same approved corridor manifests source frontage and road clearances, with enough actual lots for a block",
		cooked.accepted.size()>=5 and cooked.accepted.size()<=Lots.LOT_CAP and cooked.protected_pieces>=100)
	var west: Array = cooked.accepted.filter(func(site: Dictionary) -> bool: return site.lot[5]==Lots.RIVERFRONT_ZONE)
	var east: Array = cooked.accepted.filter(func(site: Dictionary) -> bool: return site.lot[5]==Lots.MIDTOWN_ZONE)
	_check("riverfront massing stays lower in an independently authored design zone; taller frontage belongs to the Midtown transition",
		west.size()>0 and east.size()>0 and west.all(func(site: Dictionary): return site.lot[4]!=&"glass_office" and site.lot[2].y<=17.0)
		and east.any(func(site: Dictionary): return site.lot[2].y>19.0))
	var stale: Dictionary = manifest.duplicate(true)
	stale.geometry_epoch = Lots.EPOCH+1
	args[0]=stale
	var rejected := Lots.compile.callv(args) as Dictionary
	args[0]=manifest
	args[1]="0".repeat(64)
	var wrong_map := Lots.compile.callv(args) as Dictionary
	args[1]=sha
	_check("mismatched import hash or geometry epoch fail closed",rejected.accepted.is_empty() and wrong_map.accepted.is_empty())
	var duplicate := Lots.compile.callv(args) as Dictionary
	_check("recompiling after streaming keeps stable lot identities and exact location",duplicate.by_tile==cooked.by_tile)
	var pilot: RefCounted = map._building_pilot
	var native := 0
	var all_faces := true
	var overrides_walls := true
	var overlaps := 0
	for item: Dictionary in cooked.accepted:
		var lot: Array = item.lot
		var center: Vector2 = lot[1]
		var facing := Basis(Vector3.UP,float(lot[3]))*Vector3.FORWARD
		var to_street := _xz(center.direction_to(item.road))
		all_faces = all_faces and facing.dot(to_street)>0.88
		overrides_walls = overrides_walls and not item.bounds.intersects(Lots.RAMP_CONTROL,true) 			and not item.bounds.intersects(Lots.RIVER_RESERVE,true)
		if pilot.lots_in(item.tile).any(func(in_place: Array) -> bool: return in_place[0]==lot[0]):
			native+=1
		for other: Dictionary in cooked.accepted:
			if other.lot[0]!=lot[0] and not Geometry2D.intersect_polygons(item.footprint,other.footprint).is_empty():
				overlaps+=1
	_check("occupied entrances face their exact closest cooked frontage; lots never overlap each other or structures",all_faces and overrides_walls and overlaps==0)
	_check("the actual building runtime installs the same frontage placements, not evidence-only polygons",native>=5)
	for row: Dictionary in cooked.accepted:
		print("FQ_LOT ",row.lot[0]," ", row.lot[1]," ",row.lot[4]," faces ",row.road)
	if native==0 or cooked.accepted.is_empty():
		tree.quit(1)
		return
	var target: Dictionary = cooked.accepted[0]
	var center: Vector2 = target.lot[1]
	player.set_physics_process(false)
	player.global_position = Vector3(center.x,map.elevation_at(center.x,center.y)+3.0,center.y)
	for i in range(300):
		await tree.process_frame
		if map._loaded.has(target.tile) and map._queue.is_empty() and not is_instance_valid(map._stream_stage):
			break
	await tree.physics_frame
	await tree.physics_frame
	var hit := map.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(center.x,map.elevation_at(center.x,center.y)+75.0,center.y),
		Vector3(center.x,map.elevation_at(center.x,center.y)-5.0,center.y),1))
	_check("terrain, road deck and pedestrian collision are present and no actual road or walk triangles overlap queued parcels",
		_projection_clear(map,cooked.accepted))
	_check("the production lot is rendered and solid with the same tile owner",
		not hit.is_empty() and hit.collider.is_in_group("rochester_building_surface")
		and map._loaded[target.tile].has_node("RochesterBuildingShells"))
	var behind: Vector2 = center + target.road.direction_to(center)*(float(target.lot[2].z)*0.5+4.0)
	_check("the exact authored block envelope reserves its rear service strip, not every empty plot",
		pilot.reserved_for_generated(center,Vector2(0.3,0.3))
		and pilot.reserved_for_generated(behind,Vector2(0.3,0.3))
		and not pilot.reserved_for_generated(Vector2(590.0,-385.0),Vector2(0.3,0.3)))
	_check("the ramp control excludes anonymous buildings without creating highway access parcels",
		pilot.reserved_for_generated(Lots.RAMP_CONTROL.get_center(),Vector2.ONE)
		and pilot.reserved_for_generated(Lots.RAMP_CROSSING_CONTROL.get_center(),Vector2.ONE))
	tree.quit(0 if _fail==0 else 1)


func _xz(dir: Vector2) -> Vector3:
	return Vector3(dir.x,0.0,dir.y)


func _projection_clear(map: Node3D, accepted: Array) -> bool:
	var checked := 0
	var face_count := 0
	for item: Dictionary in accepted:
		var tile: Node3D = map._loaded.get(item.tile)
		if not is_instance_valid(tile):
			continue
		var footprint: PackedVector2Array = item.footprint
		for offset: Vector2i in [Vector2i.ZERO,Vector2i.UP,Vector2i.DOWN,Vector2i.LEFT,Vector2i.RIGHT]:
			var other: Node3D = map._loaded.get(item.tile+offset)
			if not is_instance_valid(other):
				continue
			for named: String in ["RochesterRoadCollider","RochesterNetworkSidewalkCollider","RochesterNetworkCurbCollider"]:
				var body := other.get_node_or_null(named)
				if body == null:
					continue
				var shape := body.get_child(0) as CollisionShape3D
				if not shape.shape is ConcavePolygonShape3D:
					continue
				var faces: PackedVector3Array = shape.shape.get_faces()
				for i in range(0,faces.size(),3):
					var a: Vector3 = shape.to_global(faces[i])
					var b: Vector3 = shape.to_global(faces[i+1])
					var c: Vector3 = shape.to_global(faces[i+2])
					var p := Vector2(a.x,a.z)
					var q := Vector2(b.x,b.z)
					var r := Vector2(c.x,c.z)
					var mn := p.min(q).min(r)
					var mx := p.max(q).max(r)
					if absf((q-p).cross(r-p))<0.0001 or not Rect2(mn,mx-mn).intersects(item.bounds,true):
						continue
					face_count+=1
					if not Geometry2D.intersect_polygons(footprint,PackedVector2Array([p,q,r])).is_empty():
						return false
				checked += 1
	print("FQ_CORRIDOR_ACTUAL_COLLIDERS lot/body pairs ",checked,"; near-body projected triangles ",face_count)
	return checked>5
