## Authored, zone-informed massing. No municipal GIS geometry or actual buildings.
## Each static hull and its render batches have the same streamed tile owner.
extends RefCounted

const WindowLights = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")
const TILE := 256.0
const ENTRANCE = preload("res://ff27/assets/rochester_architecture/urban_entrance.glb")
# > 2.1 m pilot sidewalk + 0.65 m fascia beyond the actual road half width.
const WALK_AND_BUFFER_M := 4.0
const FACADE_PAD_M := 0.22
const JUNCTION_PAD_M := 4.0
const CENTER_CITY := Rect2(-225.0, -393.0, 244.0, 205.0)
const PARK_AVENUE := Rect2(2060.0, 298.0, 213.0, 205.0)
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
	&"C-1": [&"storefront"],
}
const STYLE := {
	&"brick_office": {"band": Color("#c49873"), "wall": Color("#9d6550"), "glass": Color("#4f6873"), "story": 3.3, "bay": 3.3},
	&"stone_civic": {"band": Color("#d0ccb6"), "wall": Color("#aaa292"), "glass": Color("#536972"), "story": 4.4, "bay": 4.1},
	&"glass_office": {"band": Color("#a7afb0"), "wall": Color("#657486"), "glass": Color("#315465"), "story": 3.5, "bay": 3.1},
	&"storefront": {"band": Color("#dcb097"), "wall": Color("#9e6559"), "glass": Color("#38585b"), "story": 3.25, "bay": 2.65},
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
var _box := BoxMesh.new()
var _gable := PrismMesh.new()
var _material := StandardMaterial3D.new()


func prepare(roads: Dictionary, junction: PackedVector3Array, landmarks: Array,
		ground: Callable) -> void:
	_by_tile.clear()
	_skipped.clear()
	_entrance_sides.clear()
	_ground = ground
	_material.vertex_color_use_as_albedo = true
	_material.roughness = 0.93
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


func mount_tile(root: Node3D, tile: Vector2i) -> void:
	var items := lots_in(tile)
	if items.is_empty():
		return
	var shells: Array = []
	var facades: Array = []
	var lit_panes: Array = []
	var roofs: Array = []
	var bodies := StaticBody3D.new()
	bodies.name = "RochesterBuildingCollider"
	bodies.collision_layer = 1
	bodies.collision_mask = 0
	bodies.add_to_group("rochester_building_surface")
	root.add_child(bodies)
	var origin := Vector2(tile) * TILE
	for lot: Array in items:
		var center: Vector2 = lot[1]
		var size: Vector3 = lot[2]
		var yaw: float = lot[3]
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
		# The same unscaled transform and exact volume drive render and collision.
		_piece(shells, yaw_basis, hull_center, hull, palette.wall)
		var entrance_side := -1
		if lot[4] in [&"brick_office", &"house"]:
			entrance_side = int(_entrance_sides.get(lot[0], 0))
			var door := ENTRANCE.instantiate() as Node3D
			var face := Basis(Vector3.UP, yaw + entrance_side * PI * 0.5)
			var depth := size.z if entrance_side % 2 == 0 else size.x
			door.name = "Entrance_" + str(lot[0])
			door.transform = Transform3D(face, pos + face * Vector3(0, 0, -depth * 0.5 - 0.01))
			root.add_child(door)
			for part in door.find_children("*", "GeometryInstance3D", true, false):
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_build_facades(facades, roofs, lit_panes, pos, yaw_basis, size, palette, lot[4], str(lot[0]).hash(), entrance_side)
	_make_batch(root, "RochesterBuildingShells", _box, shells, true)
	_make_batch(root, "RochesterBuildingFacades", _box, facades, false)
	_make_batch(root, "RochesterBuildingRooflines", _gable, roofs, true)
	WindowLights.mount(root, lit_panes)


func _piece(batch: Array, basis: Basis, pos: Vector3, size: Vector3, color: Color) -> void:
	batch.append([Transform3D(basis.scaled_local(size), pos), color])


func _build_facades(facades: Array, roofs: Array, lit_panes: Array, center: Vector3, yaw: Basis, size: Vector3,
		style: Dictionary, family: StringName, seed: int, entrance_side: int) -> void:
	var floors := clampi(roundi(size.y / float(style.story)), 2, 8)
	var story := (size.y - 0.55) / floors
	if family == &"house":
		_piece(roofs, yaw, center + Vector3.UP * (size.y + 1.15),
			Vector3(size.x + 0.32, 2.3, size.z + 0.32), style.band.darkened(0.42))
	else:
		_piece(facades, yaw, center + Vector3.UP * (size.y - 0.23),
			Vector3(size.x + 0.36, 0.46, size.z + 0.36), style.band)
	# 4 frontages × 8 floors × max 7 panes. Material is one vertex-colored
	# batch for all details in a cell, without hundreds of draw nodes.
	for side in 4:
		var axis := Basis(Vector3.UP, side * PI * 0.5)
		var face := yaw * axis
		var w := size.x if side % 2 == 0 else size.z
		var d := size.z if side % 2 == 0 else size.x
		var bays := clampi(roundi(w / float(style.bay)), 2, 7)
		var step := w / bays
		for floor_id in floors:
			var y := (floor_id + 0.52) * story
			for bay in bays:
				var x := (bay + 0.5) * step - w * 0.5
				if side == entrance_side and floor_id == 0 and absf(x) < 0.60 + step * 0.31:
					continue
				var storefront := floor_id == 0 and family == &"storefront"
				var window := Vector3(step * (0.78 if storefront else 0.62),
					story * (0.71 if storefront else 0.52), 0.11)
				var color: Color = style.glass
				if posmod(seed + 13 * side + 17 * floor_id + 31 * bay, 11) < 2:
					color = color.lightened(0.14)
				var p := center + face * Vector3(x, y, -d * 0.5 - 0.025)
				_piece(facades, face, p, window, color)
				var occupancy := 72 if storefront else (43 if family == &"house" else 38)
				var tint := WindowLights.tint_index(seed, side, floor_id, bay, occupancy)
				WindowLights.place(lit_panes, face, p + face*Vector3.FORWARD*(window.z*0.5+0.009),
					window.x, window.y, tint)
			if family != &"house":
				var p := center + face * Vector3(0.0, y - story * 0.44, -d * 0.5 - 0.035)
				_piece(facades, face, p, Vector3(w, 0.17, 0.18), style.band)


func _make_batch(root: Node3D, label: String, mesh: Mesh, items: Array, casts: bool) -> void:
	if items.is_empty():
		return
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = items.size()
	for i in items.size():
		batch.set_instance_transform(i, items[i][0])
		batch.set_instance_color(i, items[i][1])
	var instance := MultiMeshInstance3D.new()
	instance.name = label
	instance.multimesh = batch
	instance.material_override = _material
	root.add_child(instance)
	if casts:
		instance.add_to_group(ProfilerGroups.BUILDINGS)
		VideoSettings.apply_object_shadows_to(instance)
	else:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
