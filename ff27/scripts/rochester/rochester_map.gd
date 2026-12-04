## Rochester driving proof: offline government-data terrain and streets with bounded near tiles.
extends OverworldMap

const Navigation = preload("res://ff27/scripts/rochester/rochester_navigation.gd")
const DevTravel = preload("res://ff27/scripts/rochester/rochester_dev_travel.gd")
const DriveReadout = preload("res://ff27/scripts/rochester/rochester_drive_readout.gd")
const PostedLimits = preload("res://ff27/scripts/rochester/rochester_posted_limits.gd")
const Streetscape = preload("res://ff27/scripts/roads/rochester_streetscape.gd")
const JunctionPatch = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const TerrainGrade = preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const BuildingPilot = preload("res://ff27/scripts/rochester/rochester_building_pilot.gd")
const FarTerrain = preload("res://ff27/scripts/rochester/rochester_far_terrain.gdshader")
const NearTerrain = preload("res://ff27/scripts/rochester/rochester_ground.gdshader")
const GrassColor = preload("res://ff27/assets/rochester_surfaces/leafy_grass.webp")
const DirtColor = preload("res://ff27/assets/rochester_surfaces/dirt.webp")
const ConcreteColor = preload("res://ff27/assets/rochester_surfaces/concrete_pavement_02.webp")
const Vehicle = preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
const TimesSquare = preload("res://ff27/scripts/rochester/rochester_times_square.gd")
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
# West Main's west approach: foot on the south walk, rides in the eastbound lane.
const DOWNTOWN_SPAWN := Vector2(-109.7, -273.3)
const DOWNTOWN_SEDAN := Vector2(-111.4, -275.9)
const DOWNTOWN_MOTORCYCLE := Vector2(-118.5, -273.8)
const DOWNTOWN_HEADING := Vector2(55.37, -16.28)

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
	[TimesSquare.CENTER, TimesSquare.BASE, TimesSquare.TITLE],
]

@export var enable_west_main_junction_proof := true

var _west_main_patch: Dictionary = {}
var _west_main_streetscape: Dictionary = {}
var _heights: PackedByteArray
var _roads: Dictionary
var _loaded: Dictionary = {}
var _queue: Array[Vector2i] = []
var _center := Vector2i(10000, 10000)
var _ready_tiles: bool = false
var _travel_pending := false
var _ground_material: ShaderMaterial
var _sidewalk_material: StandardMaterial3D
var _curb_material: StandardMaterial3D
var _soil_shoulder_material: StandardMaterial3D
var _grade: RefCounted
var _ground_cover: Image
var _ground_cover_texture: ImageTexture
var _ground_cover_dirty := false
var _road_material: StandardMaterial3D
var _edge_material: StandardMaterial3D
var _mark_material: StandardMaterial3D
var _building_material: StandardMaterial3D
var _building_pilot := BuildingPilot.new()
var _rides: Array[CharacterBody3D] = []
var _occupied: CharacterBody3D
var _drive_prompt: Label
var _drive_readout: PanelContainer
var _posted_limits := PostedLimits.new()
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
	_posted_limits.load_for_pack(packed)
	_ground_material = ShaderMaterial.new()
	_ground_material.shader = NearTerrain
	_ground_material.set_shader_parameter("grass_color", GrassColor)
	_ground_material.set_shader_parameter("dirt_color", DirtColor)
	_sidewalk_material = _projected_surface(ConcreteColor, 1.8, Color(0.88, 0.90, 0.93))
	_curb_material = _projected_surface(ConcreteColor, 1.8, Color(0.72, 0.74, 0.76))
	_soil_shoulder_material = _projected_surface(DirtColor, 2.0, Color(0.90, 0.91, 0.86))
	_road_material = _material(Color(0.19, 0.21, 0.23))
	_edge_material = _material(Color(0.26, 0.28, 0.27))
	_mark_material = _material(Color(0.88, 0.83, 0.57))
	_building_material = _material(Color(0.43, 0.50, 0.58))
	_grade = TerrainGrade.new()
	_grade.build(_roads,elevation_at,_deck_height)
	if enable_west_main_junction_proof:
		var local_rows: Array = _roads.get(_key(JunctionPatch.TILE), [])
		_west_main_patch = JunctionPatch.prepare(local_rows, _deck_height)
		_west_main_streetscape = Streetscape.bake(local_rows,_west_main_patch,_deck_height,Callable(_grade,"sample"))
	_building_pilot.prepare(_roads, _west_main_patch.get("outline", PackedVector3Array()), LANDMARKS, _grade.sample)
	_make_far_ground()
	_make_landmarks()
	_requeue(DOWNTOWN_SPAWN)
	# Spawn and adjacent colliders exist before the veil reveals the map.
	for i in range(mini(9, _queue.size())):
		_load_tile(_queue.pop_front())
	_sync_ground_cover()
	_make_vehicle(DOWNTOWN_SEDAN, false)
	_make_vehicle(DOWNTOWN_MOTORCYCLE, true)
	if not _west_main_patch.is_empty():
		_make_downtown_corner_sign()
	_build_drive_hud()
	_navigation = Navigation.new()
	_navigation.name = "RochesterNavigation"
	add_child(_navigation)
	_navigation.prepare(_roads, DISTRICTS, DOWNTOWN_SPAWN)
	_ready_tiles = true


## Advertise one explicitly supported editor asset. Saved authoring data is
## not consumed by the live road/collider path in this phase.
func has_road_graph_authoring() -> bool:
	return not _west_main_patch.is_empty()


func road_graph_authoring_source() -> Dictionary:
	if not has_road_graph_authoring():
		return {}
	return {
		"graph": _west_main_patch.authoring_seed.duplicate(true),
		"base_sha256": FileAccess.get_sha256(GIS_PATH),
		"label": "West Main × Fitzhugh",
		"profile_id": "matching_legacy"
	}


func is_content_ready() -> bool:
	return _ready_tiles


func get_default_spawn() -> Transform3D:
	var p := DOWNTOWN_SPAWN
	# Leave the player root unrotated (the camera rig owns look yaw), and
	# start above either the walk surface or the legacy terrain fallback.
	return Transform3D(Basis.IDENTITY, Vector3(p.x, elevation_at(p.x, p.y) + 2.15, p.y))


func get_default_camera_yaw() -> float:
	return atan2(-DOWNTOWN_HEADING.x, -DOWNTOWN_HEADING.y)


func _make_downtown_corner_sign() -> void:
	var p := Vector2(-95.8, -274.5)
	var signpost := Node3D.new()
	signpost.name = "WestMainFitzhughStreetSign"
	signpost.position = Vector3(p.x, elevation_at(p.x, p.y), p.y)
	add_child(signpost)
	_add_corner_sign_box(signpost, Vector3(0.09, 3.45, 0.09), Vector3(0, 1.72, 0), Color(0.45, 0.48, 0.51))
	_add_corner_sign_blade(signpost, "W MAIN ST", 3.10, 0.285)
	_add_corner_sign_blade(signpost, "S FITZHUGH ST", 2.77, 0.285 + PI / 2.0)


func _add_corner_sign_blade(parent: Node3D, title: String, height: float, yaw: float) -> void:
	var blade := Node3D.new()
	blade.position.y = height
	blade.rotation.y = yaw
	parent.add_child(blade)
	_add_corner_sign_box(blade, Vector3(1.47, 0.28, 0.065), Vector3.ZERO, Color(0.055, 0.28, 0.18))
	for side: float in [-1.0, 1.0]:
		var label := Label3D.new()
		label.text = title
		label.position.z = side * 0.035
		label.rotation.y = 0.0 if side > 0.0 else PI
		label.font_size = 52
		label.pixel_size = 0.0036
		label.outline_size = 0
		label.shaded = true
		blade.add_child(label)


func _add_corner_sign_box(parent: Node3D, size: Vector3, position: Vector3, color: Color) -> void:
	var piece := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	piece.mesh = mesh
	piece.position = position
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(piece)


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
	return str(_street_match(feet,previous).get("name",""))


func _street_match(feet: Vector3, previous: String = "") -> Dictionary:
	var p := Vector2(feet.x,feet.z)
	var tile := _tile_for(p)
	var least := INF
	var best := {}
	var driving_candidates: Array[Vector2] = []
	for a in range(-1,2):
		for b in range(-1,2):
			for row: Array in _roads.get(_key(tile+Vector2i(a,b)),[]):
				var name := str(row[7])
				var start := Vector2(float(row[0]),float(row[1]))
				var end := Vector2(float(row[2]),float(row[3]))
				var closest := Geometry2D.get_closest_point_to_segment(p,start,end)
				var offset := closest.distance_to(p)
				var same := not previous.is_empty() and name == previous
				if offset > float(row[6]) + (4.8 if same else 2.5):
					continue
				var t := start.distance_to(closest)/maxf(start.distance_to(end),0.01)
				var elevation_error := absf(feet.y-_deck_height(closest,lerpf(float(row[4]),float(row[5]),t),name))
				if elevation_error > 1.65:
					continue
				var score := offset + elevation_error*3.0 - (1.8 if same else 0.0)
				var on_road := offset <= float(row[6])+0.25 and elevation_error <= 1.25
				var source_id := str(row[9]) if row.size() > 9 else ""
				var mph := _posted_limits.mph_for(source_id) if on_road else 0
				if on_road:
					driving_candidates.append(Vector2(score,mph))
				if score < least:
					least = score
					best = {"name": name if name != "Connecting Road" else "",
						"source_id": source_id,"on_road": on_road,"posted_mph": mph}
	# At a close merge or transition several physically plausible surfaces can
	# overlap. Do not borrow one lane's limit when the winning match is uncertain.
	if best.get("posted_mph",0) > 0:
		for candidate in driving_candidates:
			if candidate.x <= least+0.85 and int(candidate.y) != best.posted_mph:
				best.posted_mph = 0
				break
	return best


func open_rochester_map() -> bool:
	if _travel_pending or not is_instance_valid(_navigation) or not is_content_ready():
		return false
	var player: CharacterBody3D = MapContext.instance.player
	if not is_instance_valid(player) or (not is_driving() and not player.is_input_enabled()):
		return false
	_update_drive_hud(player)
	var opened: bool = _navigation.open_map()
	if opened:
		_drive_readout.hide()
	return opened


func valid_rochester_map_target(point: Vector2) -> bool:
	return is_finite(point.x) and is_finite(point.y) and absf(point.x) < DX-0.75 and absf(point.y) < DZ-0.75


func can_dev_fast_travel() -> bool:
	var ctx := MapContext.instance
	if ctx == null or ctx.active_map != self or not is_content_ready():
		return false
	var controller := ctx.get_parent().get_node_or_null("BuildModeController") as BuildModeController
	return is_instance_valid(controller) and controller.allows_dev_world_tools()


## Only the Rochester map dialog calls this. An explicit per-click destination
## is rechecked after the bounded collider staging and before changing actors.
func fast_travel_dev_on_foot(point: Vector2, upper_deck: bool) -> String:
	if _travel_pending or not can_dev_fast_travel() or not _navigation.is_map_open():
		return "Fast travel requires active Dev Build Mode and the Rochester map."
	if not valid_rochester_map_target(point) or (upper_deck and point != Navigation.LIGHT_PILOT):
		return "Select a location inside the Rochester map."
	var player: CharacterBody3D = MapContext.instance.player
	if not is_instance_valid(player):
		return "No active player."
	var ride := _occupied
	if is_instance_valid(ride) and (not ride.is_on_floor() or ride.speed_kmh() > 9):
		return "Land and stop your vehicle before fast traveling on foot."
	if not is_instance_valid(ride) and not player.is_input_enabled():
		return "Close the active gameplay overlay first."
	var old_input: bool = player.is_input_enabled()
	var old_motion := player.velocity
	var player_processing := player.is_physics_processing()
	var ride_processing := is_instance_valid(ride) and ride.is_physics_processing()
	player.set_input_enabled(false)
	player.set_physics_process(false)
	if is_instance_valid(ride):
		ride.set_physics_process(false)
	_travel_pending = true
	_navigation.close_map()
	var added: Array[Vector2i] = []
	var destination_cell := _tile_for(point)
	# Keep the origin and original readiness ring until the destination is proven.
	for x in range(-1,2):
		for z in range(-1,2):
			var id := destination_cell+Vector2i(x,z)
			if _in_bounds(id) and not _loaded.has(id):
				_load_tile(id)
				added.append(id)
	_sync_ground_cover()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var destination := Vector3.INF
	if can_dev_fast_travel() and is_instance_valid(player):
		destination = DevTravel.resolve(self,player,point,upper_deck)
	if destination == Vector3.INF:
		for id in added:
			if _loaded.has(id):
				_loaded[id].queue_free()
				_loaded.erase(id)
				_ground_cover.set_pixel(id.x+36,id.y+24,Color.BLACK)
		_ground_cover_dirty = not added.is_empty()
		_sync_ground_cover()
		if is_instance_valid(player):
			player.set_input_enabled(old_input)
			player.set_physics_process(player_processing)
			player.velocity = old_motion
		if is_instance_valid(ride):
			ride.set_physics_process(ride_processing)
		_travel_pending = false
		return "No safe landing surface there. Try a nearby location."
	if is_instance_valid(ride):
		ride.release_driver(false)
		_occupied = null
	# Clear on-foot flight and snap out of any camera/physics interpolation from
	# the old position. B stays enabled, so the tester can start flying again.
	player.set_build_mode_active(false)
	player.set_build_mode_active(true)
	player.global_position = destination
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	player.set_input_enabled(true)
	player.set_physics_process(player_processing)
	for id in added:
		_queue.erase(id)
	_requeue(Vector2(destination.x,destination.z))
	_sync_ground_cover()
	_update_drive_hud(player)
	_travel_pending = false
	return ""


func dev_landing_visual_clear(point: Vector2, radius: float) -> bool:
	# Landmark and old city visuals have no colliders; the clearance probe
	# handles them explicitly. The pilot uses actual streamed static shapes.
	for row: Array in LANDMARKS:
		var extent := Vector2(row[1].x,row[1].z)*0.5+Vector2.ONE*radius
		if Rect2(row[0]-extent,extent*2.0).has_point(point):
			return false
	var tile := _tile_for(point)
	for x in range(-1,2):
		for z in range(-1,2):
			var cell: Node3D = _loaded.get(tile+Vector2i(x,z))
			if not is_instance_valid(cell):
				continue
			var child := cell.get_node_or_null("RochesterLegacyCityBlocks") as MultiMeshInstance3D
			if child == null or child.multimesh == null:
				continue
			for local: Transform3D in child.get_meta("authored_blocks", []):
				var pos: Vector3 = child.to_global(local.origin)
				var size := local.basis.get_scale()
				var extent := Vector2(size.x,size.z)*0.5+Vector2.ONE*radius
				var center := Vector2(pos.x,pos.z)
				if Rect2(center-extent,extent*2.0).has_point(point):
					return false
	return true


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
	if not _ready_tiles or _travel_pending:
		return
	var ctx := MapContext.instance
	if ctx == null or not is_instance_valid(ctx.player):
		return
	var player_pos := ctx.player.global_position
	_requeue(Vector2(player_pos.x, player_pos.z))
	if not _queue.is_empty():
		# One ready mesh/collider package per frame; pacing is a prototype.
		_load_tile(_queue.pop_front())
	_sync_ground_cover()
	_hud_tick += delta
	if _hud_tick >= 0.16:
		_hud_tick = 0.0
		_update_drive_hud(ctx.player)


func _unhandled_input(event: InputEvent) -> void:
	if _travel_pending:
		return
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
	_drive_readout = DriveReadout.new()
	layer.add_child(_drive_readout)


func _update_drive_hud(player: CharacterBody3D) -> void:
	var feet := player.global_position
	feet.y = player.world_feet_y()
	var camera := get_viewport().get_camera_3d()
	var facing := -camera.global_basis.z if is_instance_valid(camera) else Vector3.FORWARD
	var driving := is_instance_valid(_occupied)
	if driving:
		feet = _occupied.global_position
		feet.y -= 0.18
		facing = -_occupied.global_basis.z
	var road := _street_match(feet,_current_street)
	_current_street = str(road.get("name",""))
	if driving:
		_drive_prompt.text = ""
		_drive_readout.visible = not (is_instance_valid(_navigation) and _navigation.is_map_open())
		_drive_readout.update_speed(_occupied.road_speed_mph(),str(_occupied.name),
			bool(road.get("on_road",false)),int(road.get("posted_mph",0)))
		_drive_readout.set_developer_controls(can_dev_fast_travel(),_occupied.has_cockpit_view())
	else:
		_drive_readout.hide()
		var ride := _nearest_vehicle(player.global_position)
		_drive_prompt.text = "E  ·  Drive %s" % ride.name if ride != null else ""
	if is_instance_valid(_navigation):
		_navigation.update_navigation(feet,Vector2(facing.x,facing.z),district_at(feet),_current_street,
			not player.favorites_open())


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
			_ground_cover.set_pixel(old.x+36,old.y+24,Color.BLACK)
			_ground_cover_dirty = true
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
	var divisions := 32 if _grade.is_fine(tile) else 16
	_make_near_ground(root,tile,divisions)
	var rows: Array = _roads.get(_key(tile), [])
	_make_roads(root, rows, origin, _west_main_patch if tile == JunctionPatch.TILE else {})
	if tile == JunctionPatch.TILE and not _west_main_streetscape.is_empty():
		_make_streetscape(root,origin)
	_make_city_blocks(root, tile, origin)
	_building_pilot.mount_tile(root, tile)
	add_child(root)
	_loaded[tile] = root
	_ground_cover.set_pixel(tile.x+36,tile.y+24,Color.WHITE)
	_ground_cover_dirty = true


func _terrain_color(y: float, p: Vector2) -> Color:
	# World-space variation keeps adjacent tiles identical at a shared vertex.
	var variation := sin(p.x/93.0)*cos(p.y/109.0)*0.09 + sin((p.x+p.y)/26.0)*0.028
	var land := clampf((y-82.0)/132.0+variation,0.0,1.0)
	return Color(0.57,0.65,0.60).lerp(Color(0.95,0.96,0.83),land)


func _make_near_ground(root: Node3D, tile: Vector2i, divisions: int) -> void:
	var origin := Vector2(tile)*TILE
	var spacing := TILE/float(divisions)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var indices := PackedInt32Array()
	var pitch := divisions+1
	for z in range(pitch):
		for x in range(pitch):
			var local := Vector2(x,z)*spacing
			var wp := origin+local
			var y: float = _grade.sample_vertex(tile,x,z,divisions)
			v.append(Vector3(local.x,y,local.y))
			# Use one consistent terrain normal sample distance across 8 m/16 m joins.
			var dx := elevation_at(wp.x+STEP,wp.y)-elevation_at(wp.x-STEP,wp.y)
			var dz := elevation_at(wp.x,wp.y+STEP)-elevation_at(wp.x,wp.y-STEP)
			n.append(Vector3(-dx,STEP*2.0,-dz).normalized())
			c.append(_terrain_color(y,wp))
			if x < divisions and z < divisions:
				var i := z*pitch+x
				indices.append_array(PackedInt32Array([i,i+1,i+pitch,i+1,i+pitch+1,i+pitch]))
	_add_mesh(root,_array_mesh(v,n,c,indices),_ground_material,true).name = "RochesterGround"
	# A render-only skirt closes the far LOD edge. Internal streamed tile
	# borders share vertex heights; the skirt is never used for collision.
	var skirts := SurfaceTool.new()
	skirts.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(divisions):
		_terrain_skirt(skirts,v[i],v[i+1],c[i],Vector3.FORWARD)
		_terrain_skirt(skirts,v[divisions*pitch+i],v[divisions*pitch+i+1],c[divisions*pitch+i],Vector3.BACK)
		_terrain_skirt(skirts,v[i*pitch],v[(i+1)*pitch],c[i*pitch],Vector3.LEFT)
		_terrain_skirt(skirts,v[i*pitch+divisions],v[(i+1)*pitch+divisions],c[i*pitch+divisions],Vector3.RIGHT)
	_add_mesh(root,skirts.commit(),_ground_material,false).name = "RochesterTerrainSkirt"


func _terrain_skirt(s: SurfaceTool, a: Vector3, b: Vector3, color: Color, normal: Vector3) -> void:
	s.set_color(color)
	_side_quad(s,a,b,a-Vector3.UP*14.0,b-Vector3.UP*14.0,normal)


func _make_far_ground() -> void:
	_ground_cover = Image.create_empty(72,48,false,Image.FORMAT_R8)
	_ground_cover.fill(Color.BLACK)
	_ground_cover_texture = ImageTexture.create_from_image(_ground_cover)
	var mat := ShaderMaterial.new()
	mat.shader = FarTerrain
	mat.set_shader_parameter("occupied_tiles",_ground_cover_texture)
	var root := Node3D.new()
	root.name = "RochesterDistantTerrain"
	root.position = Vector3(-DX, 0, -DZ)
	add_child(root)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var pitch := 145
	for z in range(97):
		for x in range(pitch):
			var p := Vector2(x,z)*128.0
			var wp := p-Vector2(DX,DZ)
			var y := elevation_at(wp.x,wp.y)
			v.append(Vector3(p.x,y-6.0,p.y))
			n.append(Vector3.UP)
			colors.append(_terrain_color(y,wp))
			if x < 144 and z < 96:
				var i := z*pitch+x
				indices.append_array(PackedInt32Array([i,i+1,i+pitch,i+1,i+pitch+1,i+pitch]))
	_add_mesh(root,_array_mesh(v,n,colors,indices),mat,false)


func _sync_ground_cover() -> void:
	if _ground_cover_dirty:
		_ground_cover_texture.update(_ground_cover)
		_ground_cover_dirty = false


func _make_roads(root: Node3D, rows: Array, origin: Vector2, patch: Dictionary) -> void:
	var asphalt := SurfaceTool.new()
	var marks := SurfaceTool.new()
	var fascia := SurfaceTool.new()
	asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	marks.begin(Mesh.PRIMITIVE_TRIANGLES)
	fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	var painted := 0
	var cuts: Dictionary = patch.get("cuts", {})
	if not patch.is_empty():
		root.set_meta("road_junction", JunctionPatch.ID)
		var outline: PackedVector3Array = patch.outline
		for v: Vector3 in patch.faces:
			asphalt.set_normal(Vector3.UP)
			asphalt.add_vertex(v - Vector3(origin.x, 0.0, origin.y))
		for i in range(1, outline.size(), 2):
			# Only the outside sectors receive fascia, not the shared lane mouths.
			var p := outline[i] - Vector3(origin.x, 0.0, origin.y)
			var q := outline[(i + 1) % outline.size()] - Vector3(origin.x, 0.0, origin.y)
			var direction := q - p
			var side := Vector3(direction.z, 0.0, -direction.x).normalized()
			var bottom := side * 0.62 - Vector3.UP * 0.38
			_side_quad(fascia, p, q, p + bottom, q + bottom, (side + Vector3.UP * 0.28).normalized())
		count += 1
	for row_index in range(rows.size()):
		var row: Array = rows[row_index]
		var a := Vector2(float(row[0]), float(row[1]))
		var b := Vector2(float(row[2]), float(row[3]))
		var cut: Dictionary = cuts.get(row_index, {})
		if not cut.is_empty():
			# One top surface owns the seam. Keep source rows unchanged for
			# navigation, posted limits, city setbacks and legacy terrain fitting.
			if cut.from_center:
				a = cut.point
			else:
				b = cut.point
		var delta := b-a
		var distance := delta.length()
		if distance <= 0.06:
			continue
		var normal := Vector2(-delta.y, delta.x) / distance
		var width := float(row[6])
		var route := str(row[7])
		var signed := route.begins_with("I-") or route.begins_with("S-")
		var elevated := maxf(float(row[4]),float(row[5])) > 0.1
		var spacing := Streetscape.ROAD_STEP_M if not cut.is_empty() and not _west_main_streetscape.is_empty() else 6.0
		var pieces := maxi(1, ceili(distance/spacing))
		for k in range(pieces):
			var t0 := float(k)/pieces
			var t1 := float(k+1)/pieces
			var p := a.lerp(b,t0)
			var q := a.lerp(b,t1)
			var h0 := _deck_height(p, lerpf(float(row[4]),float(row[5]),t0), route)
			var h1 := _deck_height(q, lerpf(float(row[4]),float(row[5]),t1), route)
			var mouth_at_start: bool = not cut.is_empty() and cut.from_center and k == 0
			var mouth_at_end: bool = not cut.is_empty() and not cut.from_center and k == pieces - 1
			var mouth := PackedVector3Array()
			if mouth_at_start or mouth_at_end:
				# Preserve the exact baked vertex coordinates rather than asking
				# the shortened legacy row to recalculate its port perpendicular.
				var shift := Vector3(origin.x, 0.0, origin.y)
				mouth = PackedVector3Array([cut.right-shift, cut.left-shift] if mouth_at_start
					else [cut.left-shift, cut.right-shift])
			_road_quad(asphalt, p-origin, q-origin, normal*width, h0, h1, mouth, mouth_at_start)
			var thickness := 0.65 if elevated else 0.38
			if h0-elevation_at(p.x,p.y) > 0.85 or h1-elevation_at(q.x,q.y) > 0.85:
				thickness = 0.65
			for sign: float in [-1.0,1.0]:
				var toward := normal*sign
				var ap := p-origin+toward*width
				var bp := q-origin+toward*width
				var v0 := Vector3(ap.x,h0,ap.y)
				var v1 := Vector3(bp.x,h1,bp.y)
				if mouth_at_start:
					v0 = mouth[0 if sign > 0.0 else 1]
				if mouth_at_end:
					v1 = mouth[0 if sign > 0.0 else 1]
				var profile := toward*(0.22 if thickness > 0.4 else 0.62)
				var bottom := Vector3(profile.x,-thickness,profile.y)
				_side_quad(fascia,v0,v1,v0+bottom,v1+bottom,Vector3(toward.x,0.28,toward.y).normalized())
				if signed:
					var edge := toward*(width-0.42)
					_road_quad(marks,p-origin+edge,q-origin+edge,normal*0.078,h0+0.042,h1+0.042)
					painted += 1
			count += 1
			if signed and k % 2 == 0:
				_road_quad(marks, p-origin, q-origin, normal*0.085, h0+0.035, h1+0.035)
				painted += 1
	if count > 0:
		asphalt.index()
		_add_mesh(root, asphalt.commit(), _road_material, true, true).name = "RochesterRoadDeck"
		# Fascias and stripe ribbons are not fed to the road trimesh collider.
		_add_mesh(root, fascia.commit(), _edge_material, false).name = "RochesterDeckEdges"
	if painted > 0:
		_add_mesh(root, marks.commit(), _mark_material, false).name = "RochesterLanePaint"


func _make_streetscape(root: Node3D, origin: Vector2) -> void:
	var shift := Vector3(origin.x,0,origin.y)
	var contacts := PackedVector3Array()
	for part in [
		["walks","RochesterSidewalk",_sidewalk_material,true],
		["curbs","RochesterCurbs",_curb_material,false],
		["shoulders","RochesterSidewalkShoulder",_soil_shoulder_material,true],
		["scoring","RochesterSidewalkJoints",_material(Color(0.41,0.40,0.37)),false],
		["crossings","RochesterCrosswalks",_material(Color(0.88,0.87,0.77)),false]
	]:
		var faces: PackedVector3Array = _west_main_streetscape[part[0]]
		if faces.is_empty():
			continue
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for vertex: Vector3 in faces:
			tool.add_vertex(vertex-shift)
			if part[3]:
				contacts.append(vertex-shift)
		tool.generate_normals()
		tool.index()
		_add_mesh(root,tool.commit(),part[2],false).name = part[1]
	if not contacts.is_empty():
		var body := StaticBody3D.new()
		body.name = "RochesterSidewalkCollider"
		body.add_to_group("rochester_ground_surface")
		body.add_to_group("rochester_sidewalk_surface")
		var shape := CollisionShape3D.new()
		var top := ConcavePolygonShape3D.new()
		top.set_faces(contacts)
		shape.shape = top
		body.add_child(shape)
		root.add_child(body)


func _deck_height(p: Vector2, level: float, route: String) -> float:
	var h := elevation_at(p.x, p.y) + 0.25
	if route == "I-490" and p.x > 110 and p.x < 470 and p.y > 70 and p.y < 400:
		# Authored bridge-deck approximation through the river crossing, not surveyed elevation.
		h = lerpf(h, maxf(h, 155.0), smoothstep(110.0, 180.0, p.x) * (1.0-smoothstep(405.0,470.0,p.x)))
	return h + clampf(level, 0.0, 3.0) * 4.0


func _road_quad(s: SurfaceTool, a: Vector2, b: Vector2, side: Vector2, ha: float, hb: float,
		mouth := PackedVector3Array(), at_start := false) -> void:
	var points: Array[Vector3] = [
		Vector3(a.x+side.x,ha,a.y+side.y), Vector3(a.x-side.x,ha,a.y-side.y),
		Vector3(b.x+side.x,hb,b.y+side.y), Vector3(b.x-side.x,hb,b.y-side.y)]
	if mouth.size() == 2:
		var i := 0 if at_start else 2
		points[i] = mouth[0]
		points[i + 1] = mouth[1]
	# Godot front faces are clockwise, viewed from over the deck.
	for i: int in [0, 1, 2, 1, 3, 2]:
		s.set_normal(Vector3.UP)
		s.add_vertex(points[i])


func _side_quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	s.set_normal(normal)
	for point: Vector3 in [a,b,c,c,b,d]:
		s.add_vertex(point)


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


func _add_mesh(root: Node3D, mesh: ArrayMesh, material: Material, collide: bool, is_road: bool = false) -> MeshInstance3D:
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
			body.name = "RochesterRoadCollider"
			body.add_to_group("rochester_road_surface")
		else:
			body.add_to_group("rochester_ground_surface")
	return instance


func _make_city_blocks(root: Node3D, id: Vector2i, origin: Vector2) -> void:
	if (origin + Vector2(128,128)).distance_to(Vector2(350,-350)) > 1500.0:
		return
	var transforms: Array[Transform3D] = []
	var placed: Array[Rect2] = []
	# Candidates are inset 16 m, but a neighbor road (+ its shoulders) may
	# still reach a corner. Index nearby rows once per tile, not per candidate.
	var nearby: Array = []
	for x in range(-1,2):
		for z in range(-1,2):
			for row: Array in _roads.get(_key(id + Vector2i(x,z)), []):
				var a := Vector2(float(row[0]), float(row[1]))
				var b := Vector2(float(row[2]), float(row[3]))
				var radius := float(row[6]) + BuildingPilot.WALK_AND_BUFFER_M
				nearby.append([a, b, radius, Rect2(a.min(b),(b-a).abs()).grow(radius)])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	for i in range(36):
		var p := Vector2(rng.randf_range(16,240), rng.randf_range(16,240))
		var world := p + origin
		var h := rng.randf_range(6, 31)
		var size := Vector3(rng.randf_range(8,21), h, rng.randf_range(8,21))
		var extent := Vector2(size.x, size.z) * 0.5
		var bounds := Rect2(world-extent,extent*2.0)
		if world.distance_to(DOWNTOWN_SPAWN) < 42.0:
			continue
		if BuildingPilot.reserved_for_pilot(world, extent) or BuildingPilot.reserved_for_landmark(world, extent, LANDMARKS):
			continue
		if placed.any(func(other: Rect2) -> bool: return bounds.intersects(other,true)):
			continue
		var corners := BuildingPilot.corners(world, extent*2.0, 0.0)
		var blocked := false
		for row: Array in nearby:
			if bounds.intersects(row[3],true) and BuildingPilot.overlaps_capsule(corners,row[0],row[1],row[2]):
				blocked = true
				break
		if blocked:
			continue
		placed.append(bounds)
		var high := elevation_at(world.x,world.y)
		var low := high
		for corner: Vector2 in corners:
			var y := elevation_at(corner.x,corner.y)
			high = maxf(high,y)
			low = minf(low,y)
		low -= 0.6
		size.y = high+h-low
		transforms.append(Transform3D(Basis.IDENTITY.scaled(size), Vector3(p.x,low+size.y*0.5,p.y)))
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = transforms.size()
	var body := StaticBody3D.new()
	body.name = "RochesterLegacyBuildingCollider"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("rochester_legacy_building_surface")
	for i in transforms.size():
		var form := transforms[i]
		mm.set_instance_transform(i,form)
		var shape := BoxShape3D.new()
		shape.size = form.basis.get_scale()
		var proxy := CollisionShape3D.new()
		proxy.position = form.origin
		proxy.shape = shape
		body.add_child(proxy)
	var mi := MultiMeshInstance3D.new()
	mi.name = "RochesterLegacyCityBlocks"
	# Draw transforms aren't available from a headless MultiMesh.
	mi.set_meta("authored_blocks", transforms)
	mi.multimesh = mm
	mi.material_override = _building_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	root.add_child(body)


func _make_landmarks() -> void:
	for row: Array in LANDMARKS:
		if row[2] == TimesSquare.TITLE:
			var center := TimesSquare.CENTER
			add_child(TimesSquare.build(elevation_at(center.x, center.y)))
			continue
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


func _projected_surface(texture: Texture2D, repeat_m: float, tint: Color) -> StandardMaterial3D:
	var mat := _material(tint)
	mat.albedo_texture = texture
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE / repeat_m
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


func _make_vehicle(p: Vector2, motorcycle: bool) -> void:
	var ride := Vehicle.new()
	ride.world_map = self
	ride.motorcycle = motorcycle
	ride.name = "Motorcycle" if motorcycle else "Sedan"
	ride.position = Vector3(p.x, _deck_height(p, 0.0, "West Main Street") + 0.5, p.y)
	ride.rotation.y = get_default_camera_yaw()
	add_child(ride)
	_rides.append(ride)
