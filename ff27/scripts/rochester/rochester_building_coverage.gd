## Footprint-backed metro coverage: bounded assets, deterministic transforms,
## one collision body per tile and one batched render mesh per silhouette.
## Authored landmark and frontage placement remains authoritative.
extends RefCounted

const FenceKit := preload("res://ff27/scripts/rochester/rochester_residential_fences.gd")
const Enterable := preload("res://ff27/scripts/rochester/rochester_enterable_buildings.gd")
const Pilot := preload("res://ff27/scripts/rochester/rochester_building_pilot.gd")
const Frontage := preload("res://ff27/scripts/rochester/rochester_frontage_kit.gd")
const Speed := preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const Massing := preload("res://ff27/scripts/rochester/rochester_massing.gd")
const PACK := "res://ff27/data/rochester/rochester-building-coverage.json.gz"
const TILE := 256
const MAX_PER_TILE := 60
const MAX_PACK_BYTES := 6_500_000
const ROAD_MARGIN := 4.65
const MAX_GRADE_SPREAD := 5.2
const PROTECT_HULL := 0.26
const FIRST := Vector2i(-36,-52)
const LIMIT := Vector2i(36,24)
const HOUSE_PALETTE := [
	Color("#c1b7a8"),Color("#a7aeb2"),Color("#b7aa8b"),Color("#b7aca4"),
	Color("#a7b5a6"),Color("#9e8e79"),Color("#9f7f75"),Color("#9da2a8")]
const INDUSTRIAL_PALETTE := [
	Color("#928a81"),Color("#967f70"),Color("#898e87"),Color("#837a72")]

var _data: Dictionary = {}
var _road_index: Dictionary = {}
var _roads: Dictionary = {}
var _blocked_footprints:Dictionary = {}
var _local_road_cache:Dictionary={}
const ACCESS_GRID:=32.0
const ROAD_CANDIDATE_REACH:=85.0
var _meshes: Array[ArrayMesh] = []
var _fences := FenceKit.new()
var _door_art:=Frontage.new()
var _door_box:=BoxMesh.new()
var _door_material:=StandardMaterial3D.new()


func prepare(active_roads: Dictionary, warm_templates: bool = true) -> bool:
	_data.clear()
	_road_index.clear()
	_blocked_footprints.clear()
	_local_road_cache.clear()
	_roads=active_roads
	if not FileAccess.file_exists(PACK):
		return false
	var packed := FileAccess.get_file_as_bytes(PACK)
	var raw := packed.decompress_dynamic(MAX_PACK_BYTES,FileAccess.COMPRESSION_GZIP)
	var document: Variant = JSON.parse_string(raw.get_string_from_utf8())
	var origin: Array = document.get("origin",[]) if document is Dictionary else []
	if not document is Dictionary or int(document.get("format",0))!=1 or int(document.get("epsg",0))!=26918 \
			or origin.size()!=2 or int(origin[0])!=287550 or int(origin[1])!=4781100 \
			or int(document.get("tile_limit",0))!=MAX_PER_TILE or not document.get("tiles") is Dictionary:
		push_warning("Rochester: footprint pack invalid; use legacy city filler.")
		return false
	_data = document
	# Index the loaded road network again so edited lanes/decks clear too.
	for bucket: Array in active_roads.values():
		for row: Array in bucket:
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			var r := float(row[6])+ROAD_MARGIN
			var rect := Rect2(a.min(b),(b-a).abs()).grow(r)
			var from := _tile(rect.position)
			var through := _tile(rect.end)
			var entry := [a,b,r,rect,row]
			for x in range(from.x,through.x+1):
				for z in range(from.y,through.y+1):
					var key := Vector2i(x,z)
					var rows: Array = _road_index.get_or_add(key,[])
					rows.append(entry)
	if warm_templates:
		prepare_render_templates()
	return true


func prepare_render_templates() -> void:
	if _meshes.is_empty() and not _data.is_empty():
		for i in 4:
			_meshes.append(Massing.coverage_template(i))


func report() -> Dictionary:
	return _data.get("report",{})


func owns(tile: Vector2i) -> bool:
	return not _data.is_empty() and tile.x>=FIRST.x and tile.x<LIMIT.x and tile.y>=FIRST.y and tile.y<LIMIT.y


func rows_in(tile: Vector2i) -> Array:
	if not owns(tile):
		return []
	return _data.tiles.get("%d,%d" % [tile.x,tile.y],[])


func mount_tile(root: Node3D, tile: Vector2i, ground: Callable, frontage: Callable,
		landmarks_and_staging: Callable, water: Callable, access_blocker:Callable=Callable(),slice:Callable=Callable(),sidewalk:Callable=Callable(),roadside:Callable=Callable()) -> bool:
	if not owns(tile):
		return false
	var rows := rows_in(tile)
	# Empty source tiles are meaningful: no random blocks on parks or water.
	if rows.is_empty():
		return true
	var origin := Vector2(tile)*TILE
	var by_style := [[],[],[],[]]
	var forms: Array[Transform3D] = []
	var building_rows := []
	var no_safe_access:=0
	var live_house_entries:=0
	var decoration:={"panes":[],"reveals":[],"trim":[],"boxy":[],"signs":[]}
	var body := StaticBody3D.new()
	body.name = "RochesterLegacyBuildingCollider"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("rochester_legacy_building_surface")
	root.add_child(body)
	for i in mini(rows.size(),MAX_PER_TILE):
		if slice.is_valid() and i%2==0:
			await slice.call()
			if not is_instance_valid(root):
				return false
		var row: Array = rows[i]
		if row.size()!=8:
			continue
		var center := Vector2(float(row[0]),float(row[1]))
		var size := Vector2(float(row[2]),float(row[3]))
		var yaw := float(row[4])
		var height := float(row[5])
		var style := int(row[6])
		var seed_ := int(row[7])
		if not center.is_finite() or not size.is_finite() or not is_finite(yaw) or _tile(center)!=tile:
			continue
		if size.x<3.7 or size.y<3.7 or size.x>85.0 or size.y>65.0 or height<4.0 or height>46.0 or style<0 or style>3:
			continue
		var expanded := Pilot.corners(center,size+Vector2.ONE*PROTECT_HULL*2.0,yaw)
		var b := Rect2(expanded[0],Vector2.ZERO)
		for point: Vector2 in expanded:
			b=b.expand(point)
		if frontage.is_valid() and bool(frontage.call(center,b.size*0.5)):
			continue
		if landmarks_and_staging.is_valid() and bool(landmarks_and_staging.call(center,b.size*0.5)):
			continue
		if water.is_valid() and bool(water.call(expanded)):
			continue
		if _blocked_by_live_road(expanded,b):
			continue
		var plateau := float(ground.call(center))
		var low := plateau
		var high := plateau
		for corner: Vector2 in expanded:
			var y := float(ground.call(corner))
			low=minf(low,y)
			high=maxf(high,y)
		if not is_finite(low) or not is_finite(high) or high-low>MAX_GRADE_SPREAD:
			continue
		if access_blocker.is_valid() and style in [0,1,3]:
			var category: StringName = [&"house",&"storefront",&"", &"industrial"][style]
			var id:=StringName("footprint_%d_%d_%d"%[tile.x,tile.y,seed_])
			var enterable:=Enterable.plan(id,center,Vector3(size.x,height,size.y),yaw,category,_roads,ground,access_blocker,sidewalk,roadside,_local_roads(center))
			if not enterable.is_empty():
				Enterable.enqueue(root,enterable)
				live_house_entries+=int(style==0)
				continue
		if style==0:
			_add_closed_door(decoration,center,size,yaw,ground,tile,origin,seed_)
			no_safe_access+=1
		low-=0.30
		var dims := Vector3(size.x,height+high-low,size.y)
		var basis := Basis(Vector3.UP,yaw)
		var position := Vector3(center.x-origin.x,low+dims.y*0.5,center.y-origin.y)
		var hull := Transform3D(basis.scaled_local(dims),position)
		forms.append(hull)
		building_rows.append(row)
		by_style[style].append([hull,seed_])
		var box := BoxShape3D.new()
		box.size=dims
		var proxy := CollisionShape3D.new()
		proxy.shape=box
		proxy.transform=Transform3D(basis,position)
		body.add_child(proxy)
	_mount_closed_doors(root,decoration)
	root.set_meta(&"rochester_house_access_counts",{"interactive":live_house_entries,"closed_facades":no_safe_access})
	if forms.is_empty():
		root.remove_child(body)
		body.free()
		return true
	var first := true
	for i in by_style.size():
		if by_style[i].is_empty():
			continue
		var model := _batch(root,i,by_style[i])
		if first:
			# Preserve historical inspection contracts without GPU readback.
			model.name="RochesterLegacyCityBlocks"
			model.set_meta("authored_blocks",forms)
			model.set_meta("footprint_rows",building_rows)
			model.set_meta("evidence","Microsoft Global ML Building Footprints 2026-11-12")
			first=false
	return true


func _add_closed_door(decoration:Dictionary,center:Vector2,size:Vector2,yaw:float,ground:Callable,
		tile:Vector2i,origin:Vector2,seed_:int)->void:
	var best:=50.0*50.0
	var target:=Vector2.INF
	for edge:Array in _road_index.get(tile,[]):
		var row:Array=edge[4]
		if Speed.road_class(row) not in ["local","collector","arterial"] or str(row[7]) in ["","Walkway","Parking Lot"] \
				or maxf(float(row[4]),float(row[5]))>0.11:
			continue
		var point:=Geometry2D.get_closest_point_to_segment(center,edge[0],edge[1])
		if point.distance_squared_to(center)<best:
			best=point.distance_squared_to(center)
			target=point
	var side:=0
	var facing:=center.direction_to(target) if target.is_finite() else Vector2(0,-1).rotated(-yaw)
	var best_face:=-INF
	for i in 4:
		var normal:=Vector2(0,-1).rotated(-yaw-i*PI*0.5)
		var match_:=normal.dot(facing)
		if match_>best_face:
			best_face=match_
			side=i
	var face_yaw:=yaw+side*PI*0.5
	var depth:=size.y if side%2==0 else size.x
	var width:=size.x if side%2==0 else size.y
	var threshold:=center+Vector2(0,-1).rotated(-face_yaw)*(depth*0.5+0.08)
	var y:=float(ground.call(threshold))
	if not is_finite(y):
		y=float(ground.call(center))
	Frontage.closed_house_door(decoration,Vector3(center.x-origin.x,y+0.03,center.y-origin.y),
		Basis(Vector3.UP,face_yaw),depth,width,StringName("facade_%d"%seed_))


func _mount_closed_doors(root:Node3D,decoration:Dictionary)->void:
	if decoration.panes.is_empty():
		return
	_door_material.vertex_color_use_as_albedo=true
	_door_material.roughness=0.81
	for group:Array in [["RochesterClosedHouseDoors",_door_box,decoration.panes+decoration.trim+decoration.boxy],
			["RochesterClosedHouseFrames",_door_art.surround_mesh(),decoration.reveals]]:
		var multi:=MultiMesh.new()
		multi.transform_format=MultiMesh.TRANSFORM_3D
		multi.use_colors=true
		multi.mesh=group[1]
		var rows:Array=group[2]
		multi.instance_count=rows.size()
		for i in rows.size():
			multi.set_instance_transform(i,rows[i][0])
			multi.set_instance_color(i,rows[i][1])
		var render:=MultiMeshInstance3D.new()
		render.name=group[0]
		render.multimesh=multi
		render.material_override=_door_material
		render.visibility_range_end=150.0
		render.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(render)


func mount_residential_fences(root:Node3D,tile:Vector2i,ground:Callable,water:Callable,slice:Callable)->void:
	if _fences.records(tile).is_empty():
		return
	var routes:=[]
	for plan_:Dictionary in root.get_meta(&"rochester_building_plans",[]):
		for entry:Dictionary in plan_.entries:
			routes.append(entry.strip)
			if entry.has("driveway"):
				routes.append(entry.driveway.strip)
	var reserved:=func(strip:PackedVector2Array)->bool:
		if bool(water.call(strip)) or blocks_building_access(strip,Vector2.INF,[]):
			return true
		var bounds:=Pilot._bounds(strip)
		for occupied:PackedVector2Array in routes:
			if bounds.intersects(Pilot._bounds(occupied),true) and not Geometry2D.intersect_polygons(strip,occupied).is_empty():
				return true
		return false
	await _fences.mount_tile(root,tile,ground,reserved,slice)


func _local_roads(center:Vector2)->Array:
	var bin:=Vector2i((center/ACCESS_GRID).floor())
	if _local_road_cache.has(bin):
		return _local_road_cache[bin]
	if _local_road_cache.size()>=384:
		_local_road_cache.erase(_local_road_cache.keys()[0])
	var area:=Rect2(Vector2(bin)*ACCESS_GRID,Vector2.ONE*ACCESS_GRID).grow(ROAD_CANDIDATE_REACH)
	var start:=_tile(area.position)
	var end:=_tile(area.end)
	var use:Dictionary={}
	for x in range(start.x,end.x+1):
		for z in range(start.y,end.y+1):
			for edge:Array in _road_index.get(Vector2i(x,z),[]):
				if edge[3].intersects(area,true):
					use[edge[4]]=true
	var rows:Array=use.keys()
	_local_road_cache[bin]=rows
	return rows


func _block_polygons(tile:Vector2i)->Array:
	if _blocked_footprints.has(tile):
		return _blocked_footprints[tile]
	if _blocked_footprints.size()>=128:
		_blocked_footprints.erase(_blocked_footprints.keys()[0])
	var result:=[]
	for row:Array in rows_in(tile):
		var center:=Vector2(row[0],row[1])
		var footprint:=Pilot.corners(center,Vector2(row[2]+0.20,row[3]+0.20),row[4])
		result.append([center,Pilot._bounds(footprint),footprint])
	_blocked_footprints[tile]=result
	return result


func blocks_building_access(poly:PackedVector2Array,own:Vector2,connection:Array)->bool:
	var b:=Pilot._bounds(poly)
	var nearby:=b.grow(45.0)
	var start:=_tile(nearby.position)
	var end:=_tile(nearby.end)
	for x in range(start.x,end.x+1):
		for z in range(start.y,end.y+1):
			var tile:=Vector2i(x,z)
			for footprint:Array in _block_polygons(tile):
				if not Vector2(footprint[0]).is_equal_approx(own) and b.intersects(footprint[1],true) \
						and not Geometry2D.intersect_polygons(poly,footprint[2]).is_empty():
					return true
			for road:Array in _road_index.get(tile,[]):
				# Terminate on the permitted sidewalk, stay out of all pavements.
				# Every non-connecting road retains a wider verge bubble.
				var extra:=0.06 if road[4]==connection else 0.36
				if b.intersects(road[3],true) and Pilot.overlaps_capsule(poly,road[0],road[1],float(road[4][6])+extra):
					return true
	return false


func _blocked_by_live_road(poly: PackedVector2Array,b: Rect2) -> bool:
	var start := _tile(b.position)
	var finish := _tile(b.end)
	for x in range(start.x,finish.x+1):
		for z in range(start.y,finish.y+1):
			for r: Array in _road_index.get(Vector2i(x,z),[]):
				if b.intersects(r[3],true) and Pilot.overlaps_capsule(poly,r[0],r[1],r[2]):
					return true
	return false


static func _tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/TILE),floori(p.y/TILE))


func _batch(root: Node3D, style: int, forms: Array) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.use_colors=true
	batch.use_custom_data=true
	batch.mesh=_meshes[style]
	batch.instance_count=forms.size()
	var palette: Array = HOUSE_PALETTE if style==0 else (INDUSTRIAL_PALETTE if style==3 else Massing.MATERIAL_ROWS[style])
	for i in forms.size():
		var form: Transform3D=forms[i][0]
		var dim := form.basis.get_scale()
		var ratio: Vector3 = dim/Massing.COVERAGE_DIMENSIONS[style]
		var seed_: int=forms[i][1]
		batch.set_instance_transform(i,Transform3D(form.basis.orthonormalized().scaled_local(ratio),form.origin))
		batch.set_instance_color(i,palette[seed_%palette.size()])
		batch.set_instance_custom_data(i,Color(float(seed_%251)/250.0,0,0,1))
	var node := MultiMeshInstance3D.new()
	node.name="RochesterFootprintBatch%d" % style
	node.multimesh=batch
	node.material_override=Massing.coverage_material()
	# Existing window shader drops high-frequency detail and distant emission;
	# the low-poly hull stays visible near the edge of the live tile ring.
	node.visibility_range_end=1050.0
	node.visibility_range_end_margin=30.0
	node.add_to_group(ProfilerGroups.BUILDINGS)
	VideoSettings.apply_object_shadows_to(node)
	root.add_child(node)
	return node
