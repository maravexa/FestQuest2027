## Rochester driving proof: offline government-data terrain and streets with bounded near tiles.
extends OverworldMap

const Navigation = preload("res://ff27/scripts/rochester/rochester_navigation.gd")
const Vehicle = preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
const GIS_PATH := "res://ff27/data/rochester/rochester.gis.gz"
const MAX_GIS_BYTES := 15 * 1024 * 1024
const STEP := 16.0
const TILE := 256.0
const RING := 3
const RETAIN_RING := 4
const DX := 9216.0
const DZ := 6144.0
const GRID_WIDTH := 1153
const GRID_HEIGHT := 769
const DOWNTOWN_SPAWN := Vector2(-52.0, -146.0)

# Authored game districts and approximate landmark locations, not copied municipal polygons.
const DISTRICTS := [
	[Vector2(444, -254), 590.0, "Central Business District"],
	[Vector2(-226, 417), 480.0, "Corn Hill"],
	[Vector2(905, -560), 610.0, "East End"],
	[Vector2(-580, -878), 420.0, "High Falls"],
	[Vector2(1460, 1260), 790.0, "South Wedge"],
	[Vector2(-570, -1680), 880.0, "Brown Square"],
	[Vector2(722, -1280), 790.0, "Upper Falls"],
	[Vector2(1580, -995), 850.0, "Market District"],
	[Vector2(2450, -230), 780.0, "Neighborhood of the Arts"],
	[Vector2(-1550, -350), 860.0, "Susan B. Anthony District"],
	[Vector2(2470, 1510), 1060.0, "Swillburg"],
	[Vector2(1340, 2620), 1430.0, "Highland Park"],
]
const LANDMARKS := [
	[Vector2(667, -187), Vector3(32, 135, 32), "Innovation Square"],
	[Vector2(442, -208), Vector3(25, 122, 38), "Legacy Tower"],
	[Vector2(466, -338), Vector3(38, 119, 32), "The Metropolitan"],
	[Vector2(-533, -956), Vector3(32, 103, 36), "Kodak Tower"],
	[Vector2(109, -72), Vector3(34, 64, 24), "Gannett Building"],
]

var _heights: PackedByteArray
var _roads: Dictionary
var _loaded: Dictionary = {}
var _queue: Array[Vector2i] = []
var _center := Vector2i(10000, 10000)
var _ready_tiles: bool = false
var _ground_material: StandardMaterial3D
var _road_material: StandardMaterial3D
var _mark_material: StandardMaterial3D
var _building_material: StandardMaterial3D
var _rides: Array[CharacterBody3D] = []
var _occupied: CharacterBody3D
var _drive_prompt: Label
var _hud_tick: float = 0.0
var _navigation: CanvasLayer
var _current_street: String = ""


func _ready() -> void:
	var packed := FileAccess.get_file_as_bytes(GIS_PATH)
	var raw := packed.decompress_dynamic(MAX_GIS_BYTES, FileAccess.COMPRESSION_GZIP)
	var data: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not data is Dictionary or int(data.get("format", 0)) != 1 or int(data.get("epsg", 0)) != 26918:
		push_error("Rochester: bundled USGS/NYS data pack missing or invalid.")
		set_process(false)
		return
	_heights = Marshalls.base64_to_raw(data.heights)
	if _heights.size() != GRID_WIDTH * GRID_HEIGHT * 2:
		push_error("Rochester: elevation grid dimensions do not match the map.")
		set_process(false)
		return
	_roads = data.roads
	_ground_material = _material(Color(0.19, 0.25, 0.17), true)
	_road_material = _material(Color(0.16, 0.17, 0.19))
	_mark_material = _material(Color(0.82, 0.79, 0.49))
	_building_material = _material(Color(0.43, 0.50, 0.58))
	_make_far_ground()
	_make_landmarks()
	_requeue(DOWNTOWN_SPAWN)
	# Spawn and adjacent colliders exist before the veil reveals the map.
	for i in range(mini(9, _queue.size())):
		_load_tile(_queue.pop_front())
	_make_vehicle(Vector2(-53, -140), false)
	_make_vehicle(Vector2(-53, -133), true)
	_build_drive_hud()
	_navigation = Navigation.new()
	_navigation.name = "RochesterNavigation"
	add_child(_navigation)
	_navigation.prepare(_roads, DISTRICTS)
	_ready_tiles = true


func is_content_ready() -> bool:
	return _ready_tiles


func get_default_spawn() -> Transform3D:
	var p := DOWNTOWN_SPAWN
	return Transform3D(Basis.IDENTITY, Vector3(p.x, elevation_at(p.x, p.y) + 1.55, p.y))


func fog_override() -> Dictionary:
	return {"tint": Color(0.82, 0.88, 1.0), "density": 0.45}


func district_at(pos: Vector3) -> String:
	var p := Vector2(pos.x, pos.z)
	var lookup := "Downtown Rochester" if p.length() < 2000.0 else "Greater Rochester"
	var closest := INF
	for row: Array in DISTRICTS:
		var d: float = p.distance_to(row[0])
		if d < float(row[1]) and d < closest:
			lookup = row[2]
			closest = d
	return lookup


func route_at(pos: Vector3) -> String:
	var p := Vector2(pos.x, pos.z)
	var tile := _tile_for(p)
	var best := 14.0
	var name := ""
	for ax in range(-1, 2):
		for az in range(-1, 2):
			for row: Array in _roads.get(_key(tile + Vector2i(ax, az)), []):
				var a := Vector2(float(row[0]), float(row[1]))
				var b := Vector2(float(row[2]), float(row[3]))
				var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
				if d < best:
					best = d
					name = str(row[7])
	return name


## Deck-aware proximity for UI only. route_at() is a geometric lookup used by
## the routing fixtures, not the appropriate answer at overpasses.
func street_at(feet: Vector3, previous: String = "") -> String:
	var p := Vector2(feet.x,feet.z)
	var tile := _tile_for(p)
	var least := INF
	var title := ""
	for a in range(-1,2):
		for b in range(-1,2):
			for row: Array in _roads.get(_key(tile+Vector2i(a,b)),[]):
				var name := str(row[7])
				if name.is_empty() or name == "Connecting Road":
					continue
				var start := Vector2(float(row[0]),float(row[1]))
				var end := Vector2(float(row[2]),float(row[3]))
				var closest := Geometry2D.get_closest_point_to_segment(p,start,end)
				var offset := closest.distance_to(p)
				var same := name == previous
				if offset > float(row[6]) + (4.8 if same else 2.5):
					continue
				var t := start.distance_to(closest)/maxf(start.distance_to(end),0.01)
				var elevation_error := absf(feet.y-_deck_height(closest,lerpf(float(row[4]),float(row[5]),t),name))
				if elevation_error > 1.65:
					continue
				var score := offset + elevation_error*3.0 - (1.8 if same else 0.0)
				if score < least:
					least = score
					title = name
	return title


func open_rochester_map() -> bool:
	if not is_instance_valid(_navigation) or not is_content_ready():
		return false
	var player: CharacterBody3D = MapContext.instance.player
	if not is_instance_valid(player) or (not is_driving() and not player.is_input_enabled()):
		return false
	_update_drive_hud(player)
	return _navigation.open_map()


func elevation_at(x: float, z: float) -> float:
	if _heights.is_empty():
		return 0.0
	var gx := clampf((x + DX) / STEP, 0.0, GRID_WIDTH - 1.001)
	var gz := clampf((z + DZ) / STEP, 0.0, GRID_HEIGHT - 1.001)
	var ix := floori(gx)
	var iz := floori(gz)
	var i := (iz * GRID_WIDTH + ix) * 2
	var a := lerpf(_heights.decode_s16(i), _heights.decode_s16(i + 2), gx - ix)
	var j := i + GRID_WIDTH * 2
	var b := lerpf(_heights.decode_s16(j), _heights.decode_s16(j + 2), gx - ix)
	return lerpf(a, b, gz - iz) * 0.1


func ready_for_motion(pos: Vector3) -> bool:
	return _loaded.has(_tile_for(Vector2(pos.x, pos.z)))


func _tile_for(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


func _key(tile: Vector2i) -> String:
	return "%d,%d" % [tile.x, tile.y]


func _in_bounds(tile: Vector2i) -> bool:
	return tile.x >= -36 and tile.x < 36 and tile.y >= -24 and tile.y < 24


func _process(delta: float) -> void:
	if not _ready_tiles:
		return
	var ctx := MapContext.instance
	if ctx == null or not is_instance_valid(ctx.player):
		return
	var player_pos := ctx.player.global_position
	_requeue(Vector2(player_pos.x, player_pos.z))
	if not _queue.is_empty():
		# One ready mesh/collider package per frame; pacing is a prototype.
		_load_tile(_queue.pop_front())
	_hud_tick += delta
	if _hud_tick >= 0.16:
		_hud_tick = 0.0
		_update_drive_hud(ctx.player)


func _unhandled_input(event: InputEvent) -> void:
	if is_driving() and event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			_occupied.adjust_drive_zoom(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			get_viewport().set_input_as_handled()
			return
	if not event.is_action_pressed("interact"):
		return
	var ctx := MapContext.instance
	if ctx == null or not is_instance_valid(ctx.player):
		return
	if is_instance_valid(_occupied):
		if _occupied.try_exit():
			_occupied = null
		get_viewport().set_input_as_handled()
		return
	var ride := _nearest_vehicle(ctx.player.global_position)
	if ride != null and ride.try_enter(ctx.player):
		_occupied = ride
		get_viewport().set_input_as_handled()


func is_driving() -> bool:
	return is_instance_valid(_occupied)


func prepare_for_map_exit() -> void:
	if is_instance_valid(_navigation):
		_navigation.close_map()
	if is_instance_valid(_occupied):
		_occupied.release_driver(false)
		_occupied = null


func _nearest_vehicle(pos: Vector3) -> CharacterBody3D:
	var nearest: CharacterBody3D
	var threshold := 4.0
	for ride in _rides:
		var d := pos.distance_to(ride.global_position)
		if d < threshold:
			threshold = d
			nearest = ride
	return nearest


func _build_drive_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	_drive_prompt = Label.new()
	_drive_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_drive_prompt.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_drive_prompt.offset_left = -590
	_drive_prompt.offset_right = -30
	_drive_prompt.offset_top = 92
	_drive_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_drive_prompt, UITextStandard.Role.BODY, {"outlined": true})
	layer.add_child(_drive_prompt)


func _update_drive_hud(player: CharacterBody3D) -> void:
	var feet := player.global_position
	feet.y = player.world_feet_y()
	var camera := get_viewport().get_camera_3d()
	var facing := -camera.global_basis.z if is_instance_valid(camera) else Vector3.FORWARD
	if is_instance_valid(_occupied):
		feet = _occupied.global_position
		feet.y -= 0.18
		facing = -_occupied.global_basis.z
		_drive_prompt.text = "%s  ·  %d km/h\nW/A/S/D drive · Space brake · Scroll camera · E exit" % [
			_occupied.name, _occupied.road_speed_kmh()]
	else:
		var ride := _nearest_vehicle(player.global_position)
		_drive_prompt.text = "E  ·  Drive %s" % ride.name if ride != null else ""
	if is_instance_valid(_navigation):
		_current_street = street_at(feet, _current_street)
		_navigation.update_navigation(feet,Vector2(facing.x,facing.z),district_at(feet),_current_street)


func _requeue(p: Vector2) -> void:
	var center := _tile_for(p)
	if center == _center:
		return
	_center = center
	_queue.clear()
	for old: Vector2i in _loaded.keys():
		var delta := old - _center
		if maxi(absi(delta.x), absi(delta.y)) > RETAIN_RING:
			_loaded[old].queue_free()
			_loaded.erase(old)
	for x in range(-RING, RING + 1):
		for z in range(-RING, RING + 1):
			var id := _center + Vector2i(x, z)
			if _in_bounds(id) and not _loaded.has(id):
				_queue.append(id)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - _center).length_squared() < (b - _center).length_squared())


func _load_tile(tile: Vector2i) -> void:
	var root := Node3D.new()
	var origin := Vector2(tile) * TILE
	root.position = Vector3(origin.x, 0.0, origin.y)
	root.name = "RochesterTile_%d_%d" % [tile.x, tile.y]
	var terrain := _make_ground(origin, 16, 16, STEP, 0.0)
	_add_mesh(root, terrain, _ground_material, true)
	var rows: Array = _roads.get(_key(tile), [])
	_make_roads(root, rows, origin)
	_make_city_blocks(root, tile, rows, origin)
	add_child(root)
	_loaded[tile] = root


func _terrain_color(y: float) -> Color:
	return Color(0.66, 0.68, 0.59).lerp(Color(1.0, 1.0, 1.0), clampf((y - 85.0) / 132.0, 0.0, 1.0))


func _make_ground(origin: Vector2, nx: int, nz: int, spacing: float, y_offset: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var pitch := nx + 1
	for z in range(nz + 1):
		for x in range(nx + 1):
			var lx := x * spacing
			var lz := z * spacing
			var y := elevation_at(origin.x + lx, origin.y + lz)
			vertices.append(Vector3(lx, y + y_offset, lz))
			normals.append(Vector3.UP)
			colors.append(_terrain_color(y))
			if x < nx and z < nz:
				var i := z * pitch + x
				indices.append_array(PackedInt32Array([i, i+1, i+pitch, i+1, i+pitch+1, i+pitch]))
	return _array_mesh(vertices, normals, colors, indices)


func _make_far_ground() -> void:
	var root := Node3D.new()
	root.name = "RochesterDistantTerrain"
	root.position = Vector3(-DX, 0, -DZ)
	add_child(root)
	_add_mesh(root, _make_ground(Vector2(-DX,-DZ), 144, 96, 128.0, -4.0), _ground_material, false)


func _make_roads(root: Node3D, rows: Array, origin: Vector2) -> void:
	var asphalt := SurfaceTool.new()
	var marks := SurfaceTool.new()
	asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	marks.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	var painted := 0
	for row: Array in rows:
		var a := Vector2(float(row[0]), float(row[1]))
		var b := Vector2(float(row[2]), float(row[3]))
		var delta := b-a
		var distance := delta.length()
		if distance <= 0.06:
			continue
		var normal := Vector2(-delta.y, delta.x) / distance
		var width := float(row[6])
		var pieces := maxi(1, ceili(distance/6.0))
		for k in range(pieces):
			var t0 := float(k)/pieces
			var t1 := float(k+1)/pieces
			var p := a.lerp(b,t0)
			var q := a.lerp(b,t1)
			var h0 := _deck_height(p, lerpf(float(row[4]),float(row[5]),t0), str(row[7]))
			var h1 := _deck_height(q, lerpf(float(row[4]),float(row[5]),t1), str(row[7]))
			_road_quad(asphalt, p-origin, q-origin, normal*width, h0, h1)
			count += 1
			if str(row[7]).begins_with("I-") and k % 2 == 0:
				_road_quad(marks, p-origin, q-origin, normal*0.085, h0+0.035, h1+0.035)
				painted += 1
	if count > 0:
		asphalt.index()
		_add_mesh(root, asphalt.commit(), _road_material, true, true)
	if painted > 0:
		_add_mesh(root, marks.commit(), _mark_material, false)


func _deck_height(p: Vector2, level: float, route: String) -> float:
	var h := elevation_at(p.x, p.y) + 0.25
	if route == "I-490" and p.x > 110 and p.x < 470 and p.y > 70 and p.y < 400:
		# Authored bridge-deck approximation through the river crossing, not surveyed elevation.
		h = lerpf(h, maxf(h, 155.0), smoothstep(110.0, 180.0, p.x) * (1.0-smoothstep(405.0,470.0,p.x)))
	return h + clampf(level, 0.0, 3.0) * 4.0


func _road_quad(s: SurfaceTool, a: Vector2, b: Vector2, side: Vector2, ha: float, hb: float) -> void:
	var points: Array[Vector3] = [
		Vector3(a.x+side.x,ha,a.y+side.y), Vector3(a.x-side.x,ha,a.y-side.y),
		Vector3(b.x+side.x,hb,b.y+side.y), Vector3(b.x-side.x,hb,b.y-side.y)]
	# Godot front faces are clockwise, viewed from over the deck.
	for i: int in [0, 1, 2, 1, 3, 2]:
		s.set_normal(Vector3.UP)
		s.add_vertex(points[i])


func _array_mesh(v: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, ix: PackedInt32Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = ix
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result


func _add_mesh(root: Node3D, mesh: ArrayMesh, material: StandardMaterial3D, collide: bool, is_road: bool = false) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(instance)
	if collide:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var terrain_shape := mesh.create_trimesh_shape()
		# Treat deck ribbons as top surfaces: an overlapping merge ramp cannot
		# catch a vehicle from underneath on the through carriageway.
		terrain_shape.backface_collision = not is_road
		shape.shape = terrain_shape
		body.add_child(shape)
		root.add_child(body)
		if is_road:
			body.add_to_group("rochester_road_surface")


func _make_city_blocks(root: Node3D, id: Vector2i, rows: Array, origin: Vector2) -> void:
	if (origin + Vector2(128,128)).distance_to(Vector2(350,-350)) > 1500.0:
		return
	var t: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	for i in range(36):
		var p := Vector2(rng.randf_range(16,240), rng.randf_range(16,240))
		var world := p + origin
		if world.distance_to(DOWNTOWN_SPAWN) < 42.0:
			continue
		var clear := true
		for row: Array in rows:
			var a := Vector2(float(row[0]), float(row[1]))
			var b := Vector2(float(row[2]), float(row[3]))
			if world.distance_to(Geometry2D.get_closest_point_to_segment(world, a, b)) < 19.0:
				clear = false
				break
		if not clear:
			continue
		var h := rng.randf_range(6, 31)
		var basis := Basis.IDENTITY.scaled(Vector3(rng.randf_range(8,21),h,rng.randf_range(8,21)))
		t.append(Transform3D(basis, Vector3(p.x,elevation_at(world.x,world.y)+h/2,p.y)))
	if not t.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = BoxMesh.new()
		mm.instance_count = t.size()
		for i: int in range(t.size()):
			mm.set_instance_transform(i,t[i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = _building_material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)


func _make_landmarks() -> void:
	for row: Array in LANDMARKS:
		var p: Vector2 = row[0]
		var size: Vector3 = row[1]
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = size
		mi.mesh = box
		mi.name = str(row[2])
		mi.material_override = _building_material
		mi.position = Vector3(p.x,elevation_at(p.x,p.y)+size.y/2,p.y)
		add_child(mi)


func _material(color: Color, vertex_color: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = vertex_color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	return mat


func _make_vehicle(p: Vector2, motorcycle: bool) -> void:
	var ride := Vehicle.new()
	ride.world_map = self
	ride.motorcycle = motorcycle
	ride.name = "Motorcycle" if motorcycle else "Sedan"
	ride.position = Vector3(p.x, elevation_at(p.x,p.y)+0.45, p.y)
	ride.rotation.y = PI + 0.25
	add_child(ride)
	_rides.append(ride)
