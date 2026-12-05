## Production boot for authored pilot lots, surface collision and tile ownership.
extends "res://tools/verify_festquest_rochester.gd"

const Buildings = preload("res://ff27/scripts/rochester/rochester_building_pilot.gd")
const Frontage = preload("res://ff27/scripts/rochester/rochester_frontage_kit.gd")
const Travel = preload("res://ff27/scripts/rochester/rochester_dev_travel.gd")
const WestMain = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const PARK_CORNER := Vector2(2150.62, 392.96)


func _exercise() -> void:
	var tree := get_tree()
	var began := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec() - began > 85_000:
			_check("actual Main Menu opens Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	var pilot: RefCounted = map._building_pilot
	var downtown := _lots(map, Buildings.CENTER_CITY)
	var park := _lots(map, Buildings.PARK_AVENUE)
	_check("bounded pilot contains both districts (%d West Main / %d Park × Oxford; filtered %s)" %
		[downtown.size(), park.size(), str(pilot.skipped_lots())], downtown.size() >= 7 and park.size() >= 7)
	var families: Dictionary = {}
	for row: Array in downtown + park:
		if row[5] != &"park_residential_infill":
			families[row[4]] = row[5]
	_check("same city contains five authored templates, including residential and neighborhood retail",
		families.size() == 5 and families.get(&"house") == &"R-2" and families.get(&"storefront") == &"C-1")
	_check("generated styles are zoning constrained, deterministic and fail closed on unknown zones",
		Buildings.style_for_zone(&"R-2",&"park_house_2",&"") == &"house"
		and Buildings.style_for_zone(&"C-1",&"park_shops_1",&"") == &"storefront"
		and Buildings.style_for_zone(&"R-2",&"park_house_2",&"glass_office") == &""
		and Buildings.style_for_zone(&"unknown",&"site",&"") == &""
		and Buildings.style_for_zone(&"M-1",&"yard",&"") == &"industrial"
		and Buildings.style_for_zone(&"M-1",&"yard",&"house") == &"")
	_check("all six finish families are deterministic, bounded to the lot and support an actual recessed window frame",
		_check_kit())
	var infill := park.filter(func(lot: Array) -> bool: return lot[5]==&"park_residential_infill")
	_check("Park/Oxford receives at least one row of approved road-facing housing, never wholesale fabricated zoning",
		infill.size() >= 6 and infill.size() <= Buildings.PARK_INFILL_CAP)
	_check("pilot safety checks crossing inside a footprint, road-end setback and rotated clear area", _capsule_edges())
	var clearance := 100.0
	var overlaps := false
	for row: Array in downtown + park:
		var p: Vector2 = row[1]
		var v: Vector3 = row[2]
		var bounds := Buildings.corners(p, Vector2(v.x, v.z) + Vector2.ONE * Buildings.FACADE_PAD_M * 2, row[3])
		for local_key: Vector2i in [map._tile_for(p)]:
			for x in range(-1, 2):
				for z in range(-1, 2):
					for road: Array in map._roads.get(map._key(local_key + Vector2i(x, z)), []):
						var a := Vector2(road[0], road[1])
						var b := Vector2(road[2], road[3])
						overlaps = overlaps or Buildings.overlaps_capsule(bounds, a, b, float(road[6]) + Buildings.WALK_AND_BUFFER_M)
		for stage: Array in Buildings.STAGING:
			clearance = minf(clearance, sqrt(Buildings._distance_squared(bounds, stage[0])) - float(stage[1]))
	_check("whole oriented lot extents stay out of neighbor-tile road+walk buffers and spawn reserve (min spare %.1f m)" %
		clearance, not overlaps and clearance >= 0.0)
	_check("separate existing landmarks remain, reserving space from local massing",
		map.has_node("Gannett Building") and map.has_node("Innovation Square")
		and Buildings.reserved_for_landmark(Vector2(36.77, -117.64), Vector2(2, 2), map.LANDMARKS))
	await tree.physics_frame
	await tree.physics_frame
	var downtown_cell: Node3D = map._loaded.get(WestMain.TILE)
	var west_shell := downtown_cell.get_node_or_null("RochesterBuildingShells") as MultiMeshInstance3D
	var west_details := downtown_cell.get_node_or_null("RochesterBuildingFacades") as MultiMeshInstance3D
	_check("arrival cell uses bounded shells + detail batches, not per-window nodes",
		west_shell != null and west_details != null and west_details.multimesh.instance_count > 40 and
		west_details.multimesh.instance_count < 1300 and west_details.get_child_count() == 0)
	var snapshots: Dictionary = downtown_cell.get_meta("building_kit_counts", {}).duplicate()
	var original_ids:=_collider_ids(downtown_cell)
	_check("West Main has street-facing placards and detached panes, relief, metal trim and always-present occupied panes",
		_kit_coverage(downtown_cell, true))
	_check("downtown collision geometry matches render volume and rejects inside-building teleport",
		_check_tile_hulls(map, downtown_cell) and _rejects_landing(map, player, downtown_cell))
	_check("actual sidewalk and four road approaches are free of obstructing building shapes",
		_check_junction_clear(map, downtown_cell))
	_check("legacy placeholder blocks do not leak into the two authored neighborhoods",
		_legacy_clear(map))
	_check("generic city shells also have streamed, road-clear solid collision", _legacy_collision(map))
	VideoSettings.set_value(&"object_shadows", true)
	VideoSettings.apply_object_shadows_to_tree(tree)
	_check("Object Shadows enables only the structural pilot casters, independently of roadway and facade",
		west_shell != null and west_shell.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		and west_details != null and west_details.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and downtown_cell.get_node("RochesterRoadDeck").cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Move the real map focus. Natural residency removes all bodies/draw batches
	# at the old site and reinstantiates both at the destination.
	var old_cell: WeakRef = weakref(downtown_cell)
	var from := player.global_position
	await _relocate(map, player, PARK_CORNER)
	var east_cell: Node3D = map._loaded.get(map._tile_for(PARK_CORNER))
	_check("real residency unloads downtown and streams in Park/Oxford before motion is allowed",
		old_cell.get_ref() == null and is_instance_valid(east_cell)
		and map.ready_for_motion(Vector3(PARK_CORNER.x, 0, PARK_CORNER.y)))
	if not is_instance_valid(east_cell):
		tree.quit(1)
		return
	var east_roof := east_cell.get_node_or_null("RochesterEnterableGables") as MultiMeshInstance3D
	var east_shell := east_cell.get_node_or_null("RochesterEnterableShells") as MultiMeshInstance3D
	_check("residential gables and new streamed shells inherit selected Object Shadows",
		east_roof != null and east_roof.multimesh.instance_count >= 4
		and east_roof.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		and east_shell != null and east_shell.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	_check("Park/Oxford has distinctive house families, physical lit casings, and layered gables",
		_enterable_coverage(east_cell))
	_check("Park/Oxford visual shells have matching layer-1 collision and Open Mall street remains clear",
		_check_tile_hulls(map, east_cell) and not _building_ray(map, PARK_CORNER))
	VideoSettings.set_value(&"object_shadows", false)
	VideoSettings.apply_object_shadows_to_tree(tree)
	_check("Object Shadows can also turn structural casters off without removing collisions",
		east_shell != null and east_shell.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and _check_tile_hulls(map, east_cell))
	await _relocate(map, player, Vector2(from.x, from.z))
	var returned: Node3D = map._loaded.get(WestMain.TILE)
	_check("returning recreates the same stable building IDs in one owner, with no duplicate physics",
		is_instance_valid(returned) and _check_tile_hulls(map, returned)
		and _collider_ids(returned)==original_ids and _unique_loaded_owners(map,tree)
		and snapshots == returned.get_meta("building_kit_counts", {}))
	tree.quit(0 if _fail == 0 else 1)


func _collider_ids(cell:Node3D)->Array:
	var result:=[]
	var named_colliders:=cell.get_node_or_null("RochesterBuildingCollider")
	if named_colliders:
		for shape in named_colliders.get_children():
			result.append(str(shape.name))
	for site:Dictionary in cell.get_meta(&"rochester_building_plans",[]):
		result.append(str(site.id))
	result.sort()
	return result


func _unique_loaded_owners(map:Node3D,tree:SceneTree)->bool:
	# Tile count can vary with asynchronous prefetch. Detect actual duplicate
	# owners/IDs rather than assuming at most three building tiles are resident.
	var owners:={}
	var ids:={}
	var nodes:=tree.get_nodes_in_group("rochester_building_surface")+tree.get_nodes_in_group("rochester_enterable_building_surface")
	for node:Node in nodes:
		if node.is_in_group("rochester_skyline_surface"):
			continue
		var tile:=node.get_parent() as Node3D
		var key:Vector2i=map._tile_for(Vector2(tile.position.x,tile.position.z))
		if map._loaded.get(key)!=tile or (owners.has(key) and owners[key]!=tile):
			print("FQ_BUILDINGS duplicate or unpublished tile owner: ",node.get_path())
			return false
		if owners.has(key):
			continue
		owners[key]=tile
		for id:String in _collider_ids(tile):
			if ids.has(id):
				print("FQ_BUILDINGS duplicate lot id: ",id)
				return false
			ids[id]=true
	return not ids.is_empty()


func _empty_kit() -> Dictionary:
	return {"panes":[],"reveals":[],"trim":[],"boxy":[],"roofs":[],"lit":[],"signs":[]}


func _check_kit() -> bool:
	var form := Vector3(16.5,12.4,15.0)
	var padding := Buildings.FACADE_PAD_M
	for style: StringName in Buildings.STYLE:
		var a := _empty_kit()
		var b := _empty_kit()
		for kit in [a,b]:
			Frontage.build(kit,Vector3.ZERO,Basis.IDENTITY,form,Buildings.STYLE[style],
				style,&"test_style",1)
		if a != b or a.panes.size() != a.reveals.size() or a.panes.is_empty() or a.panes.size() > 4*8*8:
			return false
		for group in [a.panes,a.reveals,a.trim,a.boxy,a.roofs]:
			for item: Array in group:
				var t: Transform3D = item[0]
				for x: float in [-0.5,0.5]:
					for z: float in [-0.5,0.5]:
						var point := t*Vector3(x,0,z)
						if absf(point.x)>form.x*0.5+padding or absf(point.z)>form.z*0.5+padding:
							return false
	var relief: ArrayMesh = Frontage.new().surround_mesh()
	var bounds := relief.get_aabb()
	return relief.get_surface_count() == 1 and bounds.size.z > 0.95


func _kit_coverage(cell: Node3D, named: bool) -> bool:
	if cell == null:
		return false
	var counts: Dictionary = cell.get_meta("building_kit_counts", {})
	var shell := cell.get_node_or_null("RochesterBuildingShells") as MultiMeshInstance3D
	var reveal := cell.get_node_or_null("RochesterBuildingReveals") as MultiMeshInstance3D
	var fittings := cell.get_node_or_null("RochesterBuildingFittings") as MultiMeshInstance3D
	var windows := cell.get_node_or_null("EveningWindowLights") as MultiMeshInstance3D
	print("FQ_BUILDINGS tile=", cell.name, " streams=", counts)
	return counts.get("panes",0)>18 and counts.panes == counts.reveals and counts.trim > counts.shells \
		and (counts.signs > 0 if named else counts.roofs > 0) and counts.signs <= counts.shells \
		and shell != null and shell.multimesh.use_custom_data and shell.material_override is ShaderMaterial \
		and reveal != null and fittings != null and reveal.visibility_range_end == Frontage.DETAILS_VISIBLE_M \
		and fittings.visibility_range_end == Frontage.DETAILS_VISIBLE_M and windows != null \
		and windows.multimesh.instance_count == counts.evening_panes


func _lots(map: Node3D, rect: Rect2) -> Array:
	var out: Array = []
	var from: Vector2i = map._tile_for(rect.position)
	var to: Vector2i = map._tile_for(rect.end)
	for x in range(from.x, to.x + 1):
		for z in range(from.y, to.y + 1):
			for row: Array in map._building_pilot.lots_in(Vector2i(x, z)):
				if rect.has_point(row[1]):
					out.append(row)
	return out


func _capsule_edges() -> bool:
	var poly := Buildings.corners(Vector2.ZERO, Vector2(8, 10), 0.23)
	return Buildings.overlaps_capsule(poly, Vector2(-15, 0), Vector2(15, 0), 0.1) \
		and Buildings.overlaps_capsule(poly, Vector2(8, 0), Vector2(14, 0), 4.1) \
		and not Buildings.overlaps_capsule(poly, Vector2(11, -20), Vector2(11, 20), 5.0)


func _enterable_coverage(cell:Node3D)->bool:
	var plans:Array=cell.get_meta(&"rochester_building_plans",[])
	var styles:={}
	for site:Dictionary in plans:
		styles[site.family]=true
	return plans.size()>=4 and styles.size()>=3 and cell.has_node("RochesterEnterableWindows") and \
		cell.has_node("RochesterEnterableCasings") and cell.has_node("RochesterEnterableWindowLights") and \
		cell.has_node("RochesterEnterableGables") and cell.has_node("RochesterEntryPaths")


func _check_tile_hulls(map: Node3D, cell: Node3D) -> bool:
	if cell == null:
		return false
	var bodies := cell.get_node_or_null("RochesterBuildingCollider") as StaticBody3D
	var shells := cell.get_node_or_null("RochesterBuildingShells") as MultiMeshInstance3D
	var plans:Array=cell.get_meta(&"rochester_building_plans",[])
	var tiled:=cell.get_node_or_null("RochesterEnterableBuildingCollider")
	if bodies==null or shells==null:
		if plans.is_empty() or not tiled:
			return false
	elif bodies.get_child_count()!=shells.multimesh.instance_count:
		return false
	var nearby: Array = map._building_pilot.lots_in(map._tile_for(Vector2(cell.position.x,cell.position.z)))
	var by_id: Dictionary = {}
	for row:Array in nearby:
		by_id[row[0]]=row
	for i in (bodies.get_child_count() if bodies else 0):
		var shape := bodies.get_child(i) as CollisionShape3D
		var lot: Array = by_id.get(StringName(shape.name),[])
		if lot.is_empty():
			return false
		var local_xz := Vector2(shape.position.x + cell.position.x, shape.position.z + cell.position.z)
		if not shape.shape is BoxShape3D or str(shape.name) != str(lot[0]) or not local_xz.is_equal_approx(lot[1]):
			return false
		if DisplayServer.get_name().to_lower() != "headless":
			var local := shells.multimesh.get_instance_transform(i)
			if not shape.position.is_equal_approx(local.origin) or not local.basis.get_scale().is_equal_approx(shape.shape.size):
				return false
		var from: Vector3 = shape.global_position + Vector3.UP * (shape.shape.size.y * 0.5 + 0.5)
		var to := from - Vector3.UP
		var query := PhysicsRayQueryParameters3D.create(from, to, 1)
		var hit := map.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.collider != bodies:
			return false
	for site:Dictionary in plans:
		var center:=Vector3(site.center.x,site.floor,site.center.y)
		var roof:=PhysicsRayQueryParameters3D.create(center+Vector3.UP*(site.size.y+2.0),center+Vector3.UP,1)
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(roof)
		if hit.is_empty() or hit.collider!=tiled or map.dev_landing_visual_clear(site.center,0.25):
			return false
	return true


func _rejects_landing(map: Node3D, player: CharacterBody3D, cell: Node3D) -> bool:
	var body := cell.get_node_or_null("RochesterBuildingCollider")
	if body == null or body.get_child_count() == 0:
		return false
	var center: Vector3 = body.get_child(0).global_position
	return Travel.resolve(map, player, Vector2(center.x, center.z), false) == Vector3.INF


func _building_ray(map: Node3D, p: Vector2) -> bool:
	var high: float = map.elevation_at(p.x, p.y) + 40.0
	var from := Vector3(p.x, high, p.y)
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 43.0, 1)
	var hit := map.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and (hit.collider.is_in_group("rochester_building_surface") or hit.collider.is_in_group("rochester_enterable_building_surface"))


func _check_junction_clear(map: Node3D, cell: Node3D) -> bool:
	if cell == null or not cell.has_node("RochesterSidewalk"):
		return false
	for key: int in map._west_main_patch.cuts:
		var ends: Dictionary = map._west_main_patch.cuts[key]
		var p: Vector2 = ends.point
		var along := WestMain.CENTER.direction_to(p)
		var across := Vector2(-along.y, along.x)
		for t in [0.0, 4.0, 8.0]:
			for width in [-6.2, -4.3, 0.0, 4.3, 6.2]:
				if _building_ray(map, p + along * t + across * width):
					return false
	return true


func _legacy_clear(map: Node3D) -> bool:
	for cell: Node3D in map._loaded.values():
		var mi := cell.get_node_or_null("RochesterLegacyCityBlocks") as GeometryInstance3D
		if mi == null:
			continue
		for form: Transform3D in mi.get_meta("authored_blocks", []):
			var p := mi.to_global(form.origin)
			var size := form.basis.get_scale()
			if Buildings.reserved_for_pilot(Vector2(p.x, p.z), Vector2(size.x, size.z) * 0.5):
				return false
	return true


func _legacy_collision(map: Node3D) -> bool:
	var checked := 0
	var checked_roads := 0
	var covered_tiles := 0
	for tile: Vector2i in map._loaded:
		var cell: Node3D = map._loaded[tile]
		var mi := cell.get_node_or_null("RochesterLegacyCityBlocks") as GeometryInstance3D
		if mi == null:
			continue
		if mi is MeshInstance3D and (mi.mesh == null or mi.mesh.get_surface_count() != 1):
			return false
		covered_tiles += 1
		var body := cell.get_node_or_null("RochesterLegacyBuildingCollider") as StaticBody3D
		var authored: Array = mi.get_meta("authored_blocks", [])
		if body == null or authored.size() != body.get_child_count() or authored.size() > (60 if mi is MultiMeshInstance3D else 36):
			return false
		for i in authored.size():
			var form: Transform3D = authored[i]
			var shape := body.get_child(i) as CollisionShape3D
			var size := form.basis.get_scale()
			if not shape.position.is_equal_approx(form.origin) or not shape.shape.size.is_equal_approx(size) \
					or not shape.basis.is_equal_approx(form.basis.orthonormalized()):
				return false
			var p := mi.to_global(form.origin)
			var poly := Buildings.corners(Vector2(p.x,p.z),Vector2(size.x,size.z),atan2(-form.basis.x.z,form.basis.x.x))
			for x in range(-1,2):
				for z in range(-1,2):
					for row: Array in map._roads.get(map._key(tile+Vector2i(x,z)), []):
						var a := Vector2(row[0],row[1])
						var b := Vector2(row[2],row[3])
						if Buildings.overlaps_capsule(poly,a,b,float(row[6])+Buildings.WALK_AND_BUFFER_M):
							return false
						checked_roads += 1
			if i % 6 == 0:
				var roof := p + Vector3.UP*(size.y*0.5)
				var ray := PhysicsRayQueryParameters3D.create(roof+Vector3.UP,roof-Vector3.UP,1)
				var hit := map.get_world_3d().direct_space_state.intersect_ray(ray)
				if hit.get("collider") != body:
					return false
				checked += 1
	print("FQ_LEGACY_COLLISION sample tiles=", covered_tiles, " roof hits=", checked, " road/footprint checks=", checked_roads)
	return checked >= 5 and checked_roads >= 100


func _relocate(map: Node3D, player: CharacterBody3D, dest: Vector2) -> void:
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(dest.x, map.elevation_at(dest.x, dest.y) + 1.8, dest.y)
	player.reset_physics_interpolation()
	# Streaming is budgeted per frame: never infer publication from a fixed
	# number of frames. Wait for the actual destination collider/tile.
	var deadline:=Time.get_ticks_msec()+90000
	while not map.ready_for_motion(player.global_position) and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
	# Give the tree a deletion cycle for evicted source bodies.
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	player.set_physics_process(true)
