## Authored, zone-informed massing. No municipal GIS geometry or actual buildings.
## Each static hull and its render batches have the same streamed tile owner.
extends RefCounted

const Enterable = preload("res://ff27/scripts/rochester/rochester_enterable_buildings.gd")
const Frontage = preload("res://ff27/scripts/rochester/rochester_frontage_kit.gd")
const Masonry = preload("res://ff27/scripts/rochester/rochester_masonry.gdshader")
const WindowLights = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")
const TILE := 256.0
# > 2.1 m pilot sidewalk + 0.65 m fascia beyond the actual road half width.
const WALK_AND_BUFFER_M := 4.0
const FACADE_PAD_M := 0.22
const JUNCTION_PAD_M := 4.0
const CENTER_CITY := Rect2(-225.0, -393.0, 244.0, 205.0)
const PARK_AVENUE := Rect2(2060.0, 298.0, 213.0, 205.0)
const PARK_INFILL_CAP := 16
const PARK_INFILL_ROUTES := ["Park Avenue","Oxford Street"]
const STAGING := [
	[Vector2(-109.7, -273.3), 14.0], # West Main pedestrian/start apron
	[Vector2(-53.0, -140.0), 12.0],  # legacy playtest parking
]
# Game limits for these three inspected zones, not the legal zoning code.
# An authored preference must be in its district palette. Unspecified style
# comes from the stable lot ID so unload/reload never rolls a different facade.
const ZONE_PALETTES := {
	&"CCD-M": [&"brick_office", &"stone_civic", &"glass_office"],
	&"R-2": [&"house"],
	&"park_residential_infill": [&"house"],
	&"C-1": [&"storefront"],
	&"M-1": [&"industrial"],
	&"south_broad_riverfront": [&"brick_office",&"stone_civic",&"storefront"],
	&"south_broad_midtown": [&"brick_office",&"stone_civic",&"glass_office",&"storefront"],
}
const STYLE := {
	&"brick_office": {"band": Color("#c49873"), "wall": Color("#9d6550"), "glass": Color("#4f6873"), "story": 3.3, "bay": 3.3},
	&"stone_civic": {"band": Color("#d0ccb6"), "wall": Color("#aaa292"), "glass": Color("#536972"), "story": 4.4, "bay": 4.1},
	&"glass_office": {"band": Color("#a7afb0"), "wall": Color("#657486"), "glass": Color("#315465"), "story": 3.5, "bay": 3.1},
	&"storefront": {"band": Color("#dcb097"), "wall": Color("#9e6559"), "glass": Color("#38585b"), "story": 3.25, "bay": 2.65},
	&"industrial": {"band": Color("#827d70"), "wall": Color("#999484"), "glass": Color("#52606a"), "story": 5.2, "bay": 4.9},
	&"house": {"band": Color("#d7d1bc"), "wall": Color("#b7a989"), "glass": Color("#52696c"), "story": 2.75, "bay": 2.75},
}
# Stable ID, center (meters X east, Z south), footprint plus height, yaw,
# art template, reference zoning at/around the block. Dimensions and design are
# independent game authorship, not surveyed footprints or building heights.
const LOTS := [
	[&"west_main_brick_west", Vector2(-176, -279), Vector3(22, 19, 14), 0.28, &"brick_office", &"CCD-M"],
	[&"west_main_civic_north", Vector2(-128, -309), Vector3(28, 18, 26), 0.29, &"stone_civic", &"CCD-M"],
	[&"west_main_brick_north", Vector2(-80, -323), Vector3(17, 22, 24), 0.29, &"brick_office", &"CCD-M"],
	[&"west_main_corner_east", Vector2(-61, -319), Vector3(11, 15, 15), 0.28, &"brick_office", &"CCD-M"],
	[&"west_main_office_east", Vector2(-58, -351), Vector3(30, 28, 28), 0.29, &"glass_office", &"CCD-M"],
	[&"west_main_stone_east", Vector2(-48, -273), Vector3(25, 19, 18), 0.28, &"stone_civic", &"CCD-M"],
	[&"west_main_office_south", Vector2(-51, -240), Vector3(18, 24, 23), 0.28, &"glass_office", &"CCD-M"],
	[&"west_main_brick_south", Vector2(-105, -222), Vector3(28, 18, 24), 0.28, &"brick_office", &"CCD-M"],
	[&"west_main_stone_south", Vector2(-153, -220), Vector3(22, 22, 25), 0.28, &"stone_civic", &"CCD-M"],
	[&"west_main_office_west", Vector2(-204, -284), Vector3(19, 26, 19), 0.28, &"glass_office", &"CCD-M"],
	[&"park_house_1", Vector2(2098, 350), Vector3(9, 7, 14), -0.33, &"", &"R-2"],
	[&"park_house_2", Vector2(2114, 353), Vector3(10, 7, 15), -0.33, &"", &"R-2"],
	[&"park_house_3", Vector2(2130, 358), Vector3(9, 7, 14), -0.33, &"", &"R-2"],
	[&"park_house_4", Vector2(2101, 410), Vector3(10, 8, 16), -0.33, &"", &"R-2"],
	[&"park_house_5", Vector2(2084, 405), Vector3(9, 7, 16), -0.33, &"", &"R-2"],
	[&"park_house_6", Vector2(2087, 451), Vector3(10, 7, 14), -0.35, &"", &"R-2"],
	[&"park_house_7", Vector2(2205, 381), Vector3(10, 7, 14), -0.35, &"", &"R-2"],
	[&"park_house_8", Vector2(2220, 387), Vector3(10, 8, 15), -0.35, &"", &"R-2"],
	[&"park_shops_1", Vector2(2206, 465), Vector3(17, 10, 14), -0.35, &"", &"C-1"],
	[&"park_shops_2", Vector2(2209, 485), Vector3(14, 9, 12), -0.35, &"", &"C-1"],
]

var _by_tile: Dictionary = {}
var _skipped: Dictionary = {}
var _ground: Callable
var _entrance_sides: Dictionary = {}
var _corridor_reserved: Dictionary = {}
var _corridor_control: Array = []
var _box := BoxMesh.new()
var _gable := PrismMesh.new()
var _material := StandardMaterial3D.new()
var _shell_material := ShaderMaterial.new()
var _frontage := Frontage.new()


func prepare(roads: Dictionary, junction: PackedVector3Array, landmarks: Array,
		ground: Callable) -> void:
	_by_tile.clear()
	_skipped.clear()
	_entrance_sides.clear()
	_corridor_reserved.clear()
	_corridor_control.clear()
	_ground = ground
	_material.vertex_color_use_as_albedo = true
	_material.roughness = 0.93
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shell_material.shader = Masonry
	var road_junction := PackedVector2Array()
	for p in junction:
		road_junction.append(Vector2(p.x, p.z))
	var accepted: Array[PackedVector2Array] = []
	for source: Array in LOTS:
		var lot := source.duplicate()
		lot[4] = style_for_zone(lot[5], lot[0], lot[4])
		if lot[4] == &"":
			_skipped[lot[0]] = &"unknown zone or unsuitable template"
			continue
		var p: Vector2 = lot[1]
		var size: Vector3 = lot[2]
		var footprint := corners(p, Vector2(size.x, size.z) + Vector2.ONE * FACADE_PAD_M * 2.0, lot[3])
		var tile := _tile(p)
		# A single owner publishes both rendering and physics. This first bounded
		# kit skips tile-straddling candidates rather than streaming half a lot.
		var reason := _conflict(footprint, roads, road_junction, landmarks, accepted)
		if not Rect2(Vector2(tile) * TILE, Vector2.ONE * TILE).encloses(_bounds(footprint)):
			reason = &"tile boundary"
		if reason != &"":
			_skipped[lot[0]] = reason
			continue
		accepted.append(footprint)
		_entrance_sides[lot[0]] = _street_facing_side(p, float(lot[3]), roads)
		if not _by_tile.has(tile):
			_by_tile[tile] = []
		_by_tile[tile].append(lot)

	_fill_park_frontage(roads,road_junction,landmarks,accepted)


func add_corridor_lots(compiled: Dictionary) -> void:
	_corridor_control = compiled.get("reserve_rects",[]).duplicate()
	for tile: Vector2i in compiled.get("by_tile",{}):
		for lot: Array in compiled.by_tile[tile]:
			if style_for_zone(lot[5],lot[0],lot[4]) == &"" or _entrance_sides.has(lot[0]):
				continue
			if not _by_tile.has(tile):
				_by_tile[tile] = []
			_by_tile[tile].append(lot)
			_entrance_sides[lot[0]] = 0
	for accepted: Dictionary in compiled.get("accepted",[]):
		var poly: PackedVector2Array = accepted.reservation
		var bounds := _bounds(poly)
		var first := _tile(bounds.position)
		var last := _tile(bounds.end)
		for x in range(first.x,last.x+1):
			for y in range(first.y,last.y+1):
				var key := Vector2i(x,y)
				if not _corridor_reserved.has(key):
					_corridor_reserved[key] = []
				_corridor_reserved[key].append([bounds,poly])


func reserved_for_generated(center: Vector2, extent: Vector2) -> bool:
	var key := _tile(center)
	var bounds := Rect2(center-extent,extent*2.0)
	var rect := PackedVector2Array([bounds.position,Vector2(bounds.end.x,bounds.position.y),
		bounds.end,Vector2(bounds.position.x,bounds.end.y)])
	for occupied: Array in _corridor_reserved.get(key,[]):
		if bounds.intersects(occupied[0],true) and not Geometry2D.intersect_polygons(rect,occupied[1]).is_empty():
			return true
	for reserved: Rect2 in _corridor_control:
		if bounds.intersects(reserved,true):
			return true
	return false


func _fill_park_frontage(roads: Dictionary, junction: PackedVector2Array, landmarks: Array,
		accepted: Array[PackedVector2Array]) -> void:
	# Only the small authored neighborhood. Use the road's bearing and a
	# recognizable setback rhythm, not fake city parcels/zoning coordinates.
	var tile0 := _tile(PARK_AVENUE.position)
	var tile1 := _tile(PARK_AVENUE.end)
	var accepted_count := 0
	for x in range(tile0.x,tile1.x+1):
		for z in range(tile0.y,tile1.y+1):
			var rows: Array = roads.get("%d,%d" % [x,z],[])
			for row: Array in rows:
				if row[7] not in PARK_INFILL_ROUTES or absf(row[4])>0.15 or absf(row[5])>0.15:
					continue
				var a := Vector2(row[0],row[1])
				var b := Vector2(row[2],row[3])
				var distance := a.distance_to(b)
				if distance < 15.0:
					continue
				var along := a.direction_to(b)
				var lateral := Vector2(-along.y,along.x)
				var stations := floori(distance/15.0)
				for station in stations:
					var shoulder := a.lerp(b,(float(station)+0.5)/stations)
					for side: float in [-1.0,1.0]:
						var identity := StringName("park_infill_%s_%d_%d_%s" % [str(row[9]),
							roundi(shoulder.x*10.0),roundi(shoulder.y*10.0),"a" if side<0.0 else "b"])
						var seed := str(identity).hash()
						var size := Vector3(7.7+float(posmod(seed,17))*0.20,5.55+float(posmod(seed,15))*0.12,
							9.8+float(posmod(seed,16))*0.31)
						var gap := float(row[6])+WALK_AND_BUFFER_M+size.z*0.5+2.0+float(posmod(seed,7))*0.36
						var center := shoulder+lateral*side*gap
						var yaw := -along.angle() + (PI if side < 0.0 else 0.0)
						var tile := _tile(center)
						var footprint := corners(center,Vector2(size.x,size.z)+Vector2.ONE*FACADE_PAD_M*2.0,yaw)
						var bounds := _bounds(footprint)
						var private_yard := corners(center,Vector2(size.x+2.8,size.z+1.3),yaw)
						if not PARK_AVENUE.encloses(bounds) or not Rect2(Vector2(tile)*TILE,Vector2.ONE*TILE).encloses(bounds):
							continue
						if _conflict(footprint,roads,junction,landmarks,accepted) != &"":
							continue
						if accepted.any(func(prior: PackedVector2Array) -> bool: return not Geometry2D.intersect_polygons(private_yard,prior).is_empty()):
							continue
						accepted.append(footprint)
						_entrance_sides[identity] = 0 # Its local -Z already faces the accepted road edge.
						if not _by_tile.has(tile):
							_by_tile[tile] = []
						_by_tile[tile].append([identity,center,size,yaw,&"house",&"park_residential_infill"])
						accepted_count += 1
						if accepted_count >= PARK_INFILL_CAP:
							return


static func style_for_zone(zone: StringName, stable_id: StringName, preferred: StringName) -> StringName:
	if not ZONE_PALETTES.has(zone):
		return &""
	var allowed: Array = ZONE_PALETTES[zone]
	if preferred != &"":
		return preferred if preferred in allowed else &""
	return allowed[posmod(hash(str(stable_id)), allowed.size())]


func lots_in(tile: Vector2i) -> Array:
	return _by_tile.get(tile, [])


func skipped_lots() -> Dictionary:
	return _skipped.duplicate()


static func reserved_for_pilot(p: Vector2, extent: Vector2) -> bool:
	var bounds := Rect2(p - extent, extent * 2.0)
	return CENTER_CITY.intersects(bounds, true) or PARK_AVENUE.intersects(bounds, true)


static func reserved_for_landmark(p: Vector2, extent: Vector2, landmarks: Array) -> bool:
	var bounds := Rect2(p - extent, extent * 2.0)
	for row: Array in landmarks:
		var h := Vector2(row[1].x, row[1].z) * 0.5 + Vector2.ONE * 3.0
		if bounds.intersects(Rect2(row[0] - h, h * 2.0), true):
			return true
	return false


static func corners(center: Vector2, size: Vector2, yaw: float) -> PackedVector2Array:
	var h := size * 0.5
	var points := PackedVector2Array()
	for v: Vector2 in [Vector2(-h.x, -h.y), Vector2(h.x, -h.y), h, Vector2(-h.x, h.y)]:
		points.append(center + v.rotated(-yaw))
	return points


static func _tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


static func _bounds(poly: PackedVector2Array) -> Rect2:
	var result := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		result = result.expand(p)
	return result


static func _distance_squared(poly: PackedVector2Array, p: Vector2) -> float:
	if Geometry2D.is_point_in_polygon(p, poly):
		return 0.0
	var closest := INF
	for i in poly.size():
		var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
		closest = minf(closest, p.distance_squared_to(q))
	return closest


static func overlaps_capsule(poly: PackedVector2Array, a: Vector2, b: Vector2, radius: float) -> bool:
	if not _bounds(poly).intersects(Rect2(a.min(b), (a-b).abs()).grow(radius), true):
		return false
	var limit := radius * radius
	if _distance_squared(poly, a) <= limit or _distance_squared(poly, b) <= limit:
		return true
	for i in poly.size():
		var p := poly[i]
		if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, a, b)) <= limit:
			return true
		if Geometry2D.segment_intersects_segment(p, poly[(i + 1) % poly.size()], a, b) != null:
			return true
	return false


func _conflict(poly: PackedVector2Array, roads: Dictionary, junction: PackedVector2Array,
		landmarks: Array, accepted: Array[PackedVector2Array]) -> StringName:
	var bounds := _bounds(poly)
	if not CENTER_CITY.encloses(bounds) and not PARK_AVENUE.encloses(bounds):
		return &"outside pilot"
	for stage: Array in STAGING:
		if _distance_squared(poly, stage[0]) <= float(stage[1]) ** 2:
			return &"staging"
	if reserved_for_landmark(bounds.get_center(), bounds.size * 0.5, landmarks):
		return &"landmark reservation"
	if junction.size() >= 3:
		if not Geometry2D.intersect_polygons(poly, junction).is_empty():
			return &"junction"
		for i in junction.size():
			if overlaps_capsule(poly, junction[i], junction[(i + 1) % junction.size()], JUNCTION_PAD_M):
				return &"junction approach"
	# The footprint can cross tile borders; include the neighbor whose road
	# contributes a sidewalk, overpass, cul-de-sac, or fascia into this tile.
	var padded := bounds.grow(16.0)
	var start := _tile(padded.position)
	var end := _tile(padded.end)
	for x in range(start.x, end.x + 1):
		for z in range(start.y, end.y + 1):
			for row: Array in roads.get("%d,%d" % [x, z], []):
				var a := Vector2(float(row[0]), float(row[1]))
				var b := Vector2(float(row[2]), float(row[3]))
				if overlaps_capsule(poly, a, b, float(row[6]) + WALK_AND_BUFFER_M):
					return &"road and sidewalk"
	for prior in accepted:
		if not Geometry2D.intersect_polygons(poly, prior).is_empty():
			return &"other lot"
	return &""


func _street_facing_side(p: Vector2, yaw: float, roads: Dictionary) -> int:
	var tile := _tile(p)
	var nearest := p
	var best := 80.0**2
	for x in range(-1,2):
		for z in range(-1,2):
			for row: Array in roads.get("%d,%d" % [tile.x+x,tile.y+z], []):
				if absf(float(row[4])) > 0.15 or absf(float(row[5])) > 0.15:
					continue
				var a := Vector2(float(row[0]), float(row[1]))
				var b := Vector2(float(row[2]), float(row[3]))
				var at := Geometry2D.get_closest_point_to_segment(p, a, b)
				if at.distance_squared_to(p) < best:
					best = at.distance_squared_to(p)
					nearest = at
	var toward := Vector3(nearest.x-p.x,0,nearest.y-p.y).normalized()
	var facing := 0
	var score := -2.0
	for side in 4:
		var alignment := (Basis(Vector3.UP,yaw+side*PI*0.5)*Vector3.FORWARD).dot(toward)
		if alignment > score:
			score = alignment
			facing = side
	return facing


func blocks_building_access(poly:PackedVector2Array,own:Vector2)->bool:
	var bounds:=_bounds(poly)
	var start:=_tile(bounds.position-Vector2.ONE*16.0)
	var finish:=_tile(bounds.end+Vector2.ONE*16.0)
	for x in range(start.x,finish.x+1):
		for z in range(start.y,finish.y+1):
			for lot:Array in lots_in(Vector2i(x,z)):
				if lot[1]==own:
					continue
				var size:Vector3=lot[2]
				var footprint:=corners(lot[1],Vector2(size.x,size.z)+Vector2.ONE*0.28,lot[3])
				if bounds.intersects(_bounds(footprint),true) and not Geometry2D.intersect_polygons(poly,footprint).is_empty():
					return true
	return false


func mount_tile(root: Node3D, tile: Vector2i, roads: Dictionary={}, ground: Callable=Callable(), blocked: Callable=Callable(),slice: Callable=Callable(),sidewalk: Callable=Callable(),roadside:Callable=Callable()) -> void:
	var items := lots_in(tile)
	if items.is_empty():
		return
	var shells: Array = []
	var kit := {"panes":[],"reveals":[],"trim":[],"boxy":[],"roofs":[],"lit":[],"signs":[]}
	var bodies := StaticBody3D.new()
	bodies.name = "RochesterBuildingCollider"
	bodies.collision_layer = 1
	bodies.collision_mask = 0
	bodies.add_to_group("rochester_building_surface")
	root.add_child(bodies)
	var origin := Vector2(tile) * TILE
	for lot: Array in items:
		if slice.is_valid():
			await slice.call()
			if not is_instance_valid(root):
				return
		var center: Vector2 = lot[1]
		var size: Vector3 = lot[2]
		var yaw: float = lot[3]
		if ground.is_valid():
			var real_site:=Enterable.plan(lot[0],center,size,yaw,lot[4],roads,ground,blocked,sidewalk,roadside)
			if not real_site.is_empty():
				Enterable.enqueue(root,real_site)
				continue
		var palette: Dictionary = STYLE[lot[4]]
		var samples := corners(center, Vector2(size.x, size.z), yaw)
		var grade := float(_ground.call(center))
		var bottom := grade
		for p in samples:
			var h := float(_ground.call(p))
			bottom = minf(bottom, h)
			grade = maxf(grade, h)
		bottom -= 0.85
		var pos := Vector3(center.x - origin.x, grade, center.y - origin.y)
		var yaw_basis := Basis(Vector3.UP, yaw)
		var hull := Vector3(size.x, grade + size.y - bottom, size.z)
		var hull_center := Vector3(pos.x, bottom + hull.y * 0.5, pos.z)
		var shape := BoxShape3D.new()
		shape.size = hull
		var proxy := CollisionShape3D.new()
		proxy.name = str(lot[0])
		proxy.shape = shape
		proxy.transform = Transform3D(yaw_basis, hull_center)
		bodies.add_child(proxy)
		var shell_tint := Frontage.wall_color(palette, lot[4], lot[0])
		var family_code: int = Frontage.FINISHES[lot[4]]
		shells.append([Transform3D(yaw_basis.scaled_local(hull),hull_center),shell_tint,Color(float(family_code)*0.25,0,0,1)])
		Frontage.build(kit,pos,yaw_basis,size,palette,lot[4],lot[0],int(_entrance_sides[lot[0]]))
	if shells.is_empty():
		bodies.free()
	_make_batch(root,"RochesterBuildingShells",_box,shells,true,_shell_material)
	_make_batch(root,"RochesterBuildingFacades",_box,kit.panes,false)
	_make_batch(root,"RochesterBuildingReveals",_frontage.surround_mesh(),kit.reveals,false,null,Frontage.DETAILS_VISIBLE_M)
	_make_batch(root,"RochesterBuildingTrim",_box,kit.trim,false)
	_make_batch(root,"RochesterBuildingFittings",_box,kit.boxy,false,null,Frontage.DETAILS_VISIBLE_M)
	_make_batch(root,"RochesterBuildingRooflines",_gable,kit.roofs,true)
	WindowLights.mount(root,kit.lit)
	for sign: Array in kit.signs:
		var label := Label3D.new()
		label.text = sign[2]
		label.font_size = 62
		label.outline_size = 0
		label.pixel_size = 0.005
		label.modulate = Color("#f0e5d2")
		label.visibility_range_end = 50.0
		label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		label.transform = Transform3D(sign[1]*Basis(Vector3.UP,PI),sign[0])
		label.add_to_group("rochester_frontage_sign")
		root.add_child(label)
	root.set_meta("building_kit_counts", {"shells":shells.size(),"panes":kit.panes.size(),"reveals":kit.reveals.size(),
		"fits":kit.boxy.size(),"trim":kit.trim.size(),"roofs":kit.roofs.size(),
		"evening_panes":kit.lit.size(),"signs":kit.signs.size()})


func _make_batch(root: Node3D, label: String, mesh: Mesh, items: Array, casts: bool, material: Material = null, near := 0.0) -> void:
	if items.is_empty():
		return
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = material == _shell_material
	batch.mesh = mesh
	batch.instance_count = items.size()
	for i in items.size():
		batch.set_instance_transform(i, items[i][0])
		batch.set_instance_color(i, items[i][1])
		if batch.use_custom_data:
			batch.set_instance_custom_data(i,items[i][2])
	var instance := MultiMeshInstance3D.new()
	instance.name = label
	instance.multimesh = batch
	instance.material_override = material if material != null else _material
	instance.visibility_range_end = near
	instance.visibility_range_end_margin = 12.0 if near > 0.0 else 0.0
	root.add_child(instance)
	if casts:
		instance.add_to_group(ProfilerGroups.BUILDINGS)
		VideoSettings.apply_object_shadows_to(instance)
	else:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
