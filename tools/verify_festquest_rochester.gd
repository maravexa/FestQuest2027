extends Node
## Headless physics and full-project entry test. A physical/rendered playtest is separate.
var _fail: int = 0

# Public NYS Streets centerline samples: South Plymouth Avenue eastbound ramp → I-490.
# Independent of the tile generator's runtime, and long enough to cross x=0 and x=256 seams.
const RAMP_ROUTE := [
	Vector2(-164.4,107.2), Vector2(-154.8,110.6), Vector2(-101.0,125.7),
	Vector2(-50.2,139.9), Vector2(-36.5,145.2), Vector2(20.2,162.8),
	Vector2(99.3,182.9), Vector2(137.6,190.3), Vector2(173.3,195.4),
	Vector2(211.5,200.1), Vector2(256.0,204.6), Vector2(279.2,206.8),
	Vector2(360.5,213.8), Vector2(397.9,217.8), Vector2(427.7,223.1),
	Vector2(453.8,231.9), Vector2(478.1,243.2), Vector2(498.8,256.0),
]


# Eastbound main carriageway through the I-490 / I-590 merge, where a higher
# overlapping ramp used to arrest forward motion on its underside.
const I590_MERGE_ROUTE := [
	Vector2(5158.25,1200.12), Vector2(5197.71,1214.22), Vector2(5232.98,1226.85),
	Vector2(5249.49,1232.69), Vector2(5274.63,1240.9), Vector2(5288.1,1245.2),
	Vector2(5314.39,1253.85), Vector2(5333.15,1260.02), Vector2(5337.66,1261.61),
	Vector2(5361.97,1270.35), Vector2(5387.68,1280.0), Vector2(5424.83,1293.94),
	Vector2(5480.56,1318.86), Vector2(5558.71,1364.37), Vector2(5632.0,1422.12),
]


func _ready() -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		get_tree().quit(2)
		return
	call_deferred("_exercise")


func _exercise() -> void:
	Engine.physics_ticks_per_second = 120
	Engine.time_scale = 2.0
	var tree := get_tree()
	var boot_time := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot_time > 65000:
			_check("real menu reached Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	var sedan := map.get_node("Sedan") as CharacterBody3D
	var motorcycle := map.get_node("Motorcycle") as CharacterBody3D
	_check("production menu loaded real Rochester data", map.is_content_ready() and map._heights.size() == 1153 * 769 * 2)
	_check("downtown spawns beside two distinct vehicles", player.global_position.distance_to(sedan.global_position) < 10.0 and player.global_position.distance_to(motorcycle.global_position) < 18.0 and motorcycle.top_speed > sedan.top_speed)
	_check("district HUD uses Rochester property", str(shell.get_node("OverworldHUD").zone_hud._territory_label.text).contains("District"))
	_check("sky, weather and day/night in reused shell", shell.has_node("Environment/SkyClouds") and shell.has_node("Environment/WeatherSystem") and shell.has_node("DayNightCycle"))
	var nav: CanvasLayer = map.get_node("RochesterNavigation")
	await _test_navigation(shell,map,nav)
	var junction := Vector2(5310.01,1233.86)
	var street_below := Vector3(junction.x,map._deck_height(junction,0.0,"S-590"),junction.y)
	var street_above := Vector3(junction.x,map._deck_height(junction,1.0,"I-490"),junction.y)
	_check("same XY labels distinct mainline and underpass by deck height",
		map.street_at(street_above) == "I-490" and map.street_at(street_below,"I-490") == "S-590")
	_check("street label is absent off its deck", map.street_at(street_above + Vector3.UP*9.0).is_empty())
	_test_posted_limits(map)
	for ride: CharacterBody3D in [sedan, motorcycle]:
		player.global_position = ride.to_global(Vector3(-1.55, 0.56, 0.18))
		await tree.physics_frame
		await _action("interact")
		await tree.process_frame
		for step in range(280):
			if not ride.is_access_transition():
				break
			await tree.physics_frame
		_check("actual E mounts " + str(ride.name), ride.driver == player and map._occupied == ride
			and player.visible == ride.motorcycle and player.collision_mask == 0)
		if ride.driver != player:
			continue
		var headlights: Array[SpotLight3D] = ride._headlights
		var expected := 1 if ride.motorcycle else 2
		var forward_lanes := headlights.all(func(light: SpotLight3D) -> bool:
			return light.visible and light.position.z < 0.0 and light.rotation.x < 0.0 \
				and light.spot_range > 45.0 and not light.shadow_enabled)
		if not ride.motorcycle and headlights.size() == 2:
			forward_lanes = forward_lanes and headlights[0].position.x < -0.3 and headlights[1].position.x > 0.3
		_check(str(ride.name)+" has the occupied-only forward headlight layout",
			headlights.size() == expected and forward_lanes)
		var tail: SpotLight3D = ride._tail_light
		var running_energy := tail.light_energy
		var running_lens: float = ride._tail_lenses[0].emission_energy_multiplier if not ride._tail_lenses.is_empty() else -1.0
		_check(str(ride.name)+" projects a dim red pool onto the road behind it",
			tail.visible and tail.position.z > 0.80 and tail.spot_range >= 10.0
			and (-tail.basis.z).dot(Vector3.BACK) > 0.95 and (-tail.basis.z).y < -0.12
			and tail.light_color.r > 0.85 and tail.light_color.g < 0.15
			and running_energy > 0.0 and running_lens > 0.0)
		# A parked vehicle has not yet entered the physics solver. Mounting
		# starts it slightly above the road; reverse torque requires tire contact.
		for settle in range(45):
			if ride.is_on_floor():
				break
			await tree.physics_frame
		var reverse_on_road:bool=ride.is_on_floor()
		Input.action_press("move_backward")
		for frame in range(6):
			await tree.physics_frame
		Input.action_release("move_backward")
		_check(str(ride.name)+" reverse from rest does not light the brakes",
			reverse_on_road and ride._forward_speed < -0.2 and is_equal_approx(tail.light_energy,running_energy))
		await _test_camera(ride,nav)
		var from := ride.global_position
		Input.action_press("move_forward")
		var peak_speed := 0
		# Let the slower sedan reach the same camera-cue speed; acceptance
		# below still checks real travel, speed readout and unmodified top speed.
		for i in range(146):
			await tree.physics_frame
			peak_speed = maxi(peak_speed, ride.speed_kmh())
		var moved := ride.global_position.distance_to(from)
		Input.action_release("move_forward")
		_check("%s accelerates and moves (%.1f m, %d km/h)" % [ride.name, moved, peak_speed], moved > 6.0 and peak_speed >= 22)
		_check("speed cues reflect actual travel without moving speed cap", ride.road_speed_kmh() > 20
			and ride._camera.fov > 70.0 and absf(ride.top_speed - (62.0 if ride.motorcycle else 54.0)) < 0.01)
		map._update_drive_hud(player)
		var readout: PanelContainer = map._drive_readout
		var mph := roundi(ride._actual_speed*3600.0/1609.344)
		_check(str(ride.name)+" prominent driving speed shows measured MPH", mph > 15 and readout.visible
			and ride.road_speed_mph() == mph and readout.actual.text == "%d MPH" % mph
			and readout.actual.get_theme_font_size("font_size") > readout.limit_value.get_theme_font_size("font_size"))
		await _test_driving_layout(readout,ride)
		var speed_before_brake: float = ride._forward_speed
		Input.action_press("move_backward")
		for frame in range(3):
			await tree.physics_frame
		Input.action_release("move_backward")
		_check(str(ride.name)+" counter-throttle brake brightens while still rolling forward",
			ride._forward_speed > 0.0 and ride._forward_speed < speed_before_brake
			and tail.light_energy > running_energy*2.0)
		Input.action_press("jump")
		for i in range(175):
			await tree.physics_frame
			if ride.speed_kmh() <= 3 and ride.road_speed_kmh() <= 5:
				break
		Input.action_release("jump")
		_check("Space handbrake reduces speed", ride.speed_kmh() < peak_speed)
		_check(str(ride.name)+" handbrake brightens both rear lens and road throw",
			tail.light_energy > running_energy*2.0 and not ride._tail_lenses.is_empty()
			and ride._tail_lenses[0].emission_energy_multiplier > running_lens*2.0)
		for frame in range(2):
			await tree.physics_frame
		_check(str(ride.name)+" releasing the brake returns to dim running light",
			is_equal_approx(tail.light_energy,running_energy))
		for step in range(100):
			if absf(ride._forward_speed)<0.50 and ride._actual_speed<0.50:
				break
			await tree.physics_frame
		await _action("interact")
		await tree.process_frame
		for step in range(110):
			if not ride.is_access_transition():
				break
			await tree.physics_frame
		_check("E dismount restores avatar, camera and collision", ride.driver == null and player.visible and player.collision_mask != 0 and player.is_input_enabled())
		_check("dismount turns off front and rear world lights", not tail.visible
			and headlights.all(func(light: SpotLight3D) -> bool: return not light.visible))
		map._update_drive_hud(player)
		_check("dismount returns to on-foot MPH with no map-limit panel",
			map._drive_readout.visible and map._drive_readout.vehicle_name.text==player.on_foot_gait_name()
			and not map._drive_readout._signpost.visible)
		if ride.driver == player:
			ride.release_driver(true)
			map._occupied = null

	# Exercise a real I‑490 centerline, independent from the downtown mount tests.
	var row := _highway_fixture(map)
	_check("I-490 has a drivable data segment", not row.is_empty())
	if not row.is_empty():
		var p := Vector2(float(row[0]), float(row[1]))
		var end := Vector2(float(row[2]), float(row[3]))
		var direction := (end - p).normalized()
		p += direction * 15.0
		var y := float(map._deck_height(p, 0.0, "I-490"))
		sedan.global_position = Vector3(p.x, y+0.70, p.y)
		sedan.rotation.y = atan2(-direction.x, -direction.y)
		player.global_position = sedan.global_position + Vector3(2,1.4,0)
		var road_hit: Dictionary={}
		# The teleport asks streaming to load a tile, not to hold a human
		# suspended there. Wait for the physics body, not a render-frame count.
		for i in range(360):
			await tree.physics_frame
			if not map.ready_for_motion(sedan.global_position):
				continue
			var q:=PhysicsRayQueryParameters3D.create(sedan.global_position+Vector3.UP,
				sedan.global_position-Vector3.UP*2.0,1,[sedan.get_rid(),player.get_rid()])
			var hit: Dictionary=map.get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface"):
				road_hit=hit
				break
		_check("I-490 collision tile ready before moving", not road_hit.is_empty() and map.route_at(sedan.global_position) == "I-490")
		# An avatar can fall through the unbuilt tile during fixture prefetch.
		# Restage it only after the real road is ready, then exercise the real E.
		player.global_position = sedan.global_position + Vector3(2.0,1.35,0)
		player.velocity=Vector3.ZERO
		await _action("interact")
		Input.flush_buffered_events()
		# Allow the approach from the passenger side as well as the door cycle.
		for step in range(270):
			await tree.physics_frame
			if sedan.driver==player and not sedan.is_access_transition():
				break
		_check("real E mounts the sedan on I-490",sedan.driver==player and map._occupied==sedan and not sedan.is_access_transition())
		var from := sedan.global_position
		Input.action_press("move_forward")
		for i in range(235):
			await tree.physics_frame
		Input.action_release("move_forward")
		var delta := sedan.global_position - from
		_check("sedan travels on I-490 (%.1f m)" % Vector2(delta.x, delta.z).length(),
			sedan.driver == player and Vector2(delta.x, delta.z).length() > 26.0 and absf(delta.y) < 12.0 and map.route_at(sedan.global_position) == "I-490")
		_check("bounded active collision tile footprint", map._loaded.size() <= 81)
		sedan.release_driver(false)
		map._occupied = null
	if OS.get_cmdline_user_args().has("short-i490"):
		tree.quit(0 if _fail==0 else 1)
		return
	for ride: CharacterBody3D in [sedan, motorcycle]:
		await _drive_route(map, player, ride, RAMP_ROUTE, "South Plymouth ramp→I-490",
			"to Interstate 490 Eastbound", 0.0, 13.0)
		await _drive_route(map, player, ride, I590_MERGE_ROUTE, "I-590 merge on I-490",
			"I-490", 0.75, 24.0)
	await _test_terrain(map)
	tree.quit(0 if _fail == 0 else 1)


func _test_driving_layout(readout: PanelContainer, ride: CharacterBody3D) -> void:
	# Exercise the longest realistic current and mapped values without changing
	# either vehicle or data map. The real moving telemetry check ran just above.
	readout.update_speed(139,str(ride.name),true,65)
	await get_tree().process_frame
	await get_tree().process_frame
	var view := get_viewport().get_visible_rect()
	var box := readout.get_global_rect()
	var actual_rect: Rect2 = readout.actual.get_global_rect()
	var limit_rect: Rect2 = readout.limit_value.get_global_rect()
	_check("bottom-right MPH and map limit fit %s window (%s logical display)" %
		[str(get_window().size),str(view.size)], view.encloses(box)
		and is_equal_approx(view.end.x-box.end.x,24.0) and is_equal_approx(view.end.y-box.end.y,24.0)
		and box.encloses(actual_rect) and box.encloses(limit_rect) and not actual_rect.intersects(limit_rect))


func _test_posted_limits(map: Node3D) -> void:
	var east: Vector3 = _mid_of_road_id(map, "437632775")
	var west: Vector3 = _mid_of_road_id(map, "442396623")
	var additional: Vector3 = _mid_of_road_id(map, "800017139")
	var a: Dictionary = map._street_match(east)
	var b: Dictionary = map._street_match(west)
	var c: Dictionary = map._street_match(additional)
	var d: Dictionary = map._street_match(east+Vector3.UP*10)
	_check("two actual I-490 road segments can have different verified posted limits",
		a.get("on_road",false) and b.get("on_road",false) and a.get("posted_mph",0) == 40
		and b.get("posted_mph",0) == 55 and a.get("speed_mph",0)==40 and b.get("speed_mph",0)==55 and a.get("name","") == "I-490" and b.get("name","") == "I-490")
	_check("unreviewed I-490 uses its game default without claiming a posted value", c.get("on_road",false)
		and c.get("posted_mph",0)==0 and c.get("speed_mph",0)==55 and c.get("speed_source","")=="default")
	_check("off-deck location has no map speed limit", not d.get("on_road",false) and d.get("posted_mph",0)==0 and d.get("speed_mph",0)==0)
	var readout: PanelContainer = map._drive_readout
	readout.update_speed(26,"Sedan",true,a.get("posted_mph",0))
	_check("known limit is presented as MAP LIMIT separate from current speed", readout.actual.text == "26 MPH"
		and readout.limit_caption.text == "MAP LIMIT" and readout.limit_value.text == "40 MPH")
	readout.update_speed(26,"Sedan",true,c.get("speed_mph",0),"default")
	_check("game defaults are explicitly labeled apart from posted limits",
		readout.limit_value.text=="55 MPH" and readout.limit_caption.text=="DEFAULT LIMIT")
	readout.update_speed(26,"Sedan",false,0)
	_check("unmapped road card explicitly says Off road", readout.limit_value.text == "Off road")
	var decoder: RefCounted = map._posted_limits.get_script().new()
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(map._posted_limits.PATH))
	decoder.read_catalog(catalog,"x".repeat(64))
	_check("stale geometry hash fails closed without a posted value", decoder.mph_for("437632775") == 0)
	var hash: String = catalog.road_pack_sha256
	catalog.events["241686"].mph = "40"
	decoder.read_catalog(catalog,hash)
	_check("nonnumeric limit data fails closed for that record only", decoder.mph_for("437632775") == 0
		and decoder.mph_for("442396623") == 55)
	catalog.events["241686"].mph = 40
	catalog.source.field = "SPEED"
	decoder.read_catalog(catalog,hash)
	_check("average travel-speed data cannot be substituted for a posted limit", decoder.mph_for("437632775") == 0
		and decoder.mph_for("442396623") == 0)


func _mid_of_road_id(map: Node3D, id: String) -> Vector3:
	var longest := 0.0
	var world := Vector3.INF
	for tile: String in map._roads:
		for row: Array in map._roads[tile]:
			if str(row[9]) != id:
				continue
			var start := Vector2(float(row[0]),float(row[1]))
			var end := Vector2(float(row[2]),float(row[3]))
			var distance := start.distance_squared_to(end)
			if distance <= longest:
				continue
			longest = distance
			var p := (start+end)*0.5
			world = Vector3(p.x,map._deck_height(p,(float(row[4])+float(row[5]))*0.5,str(row[7])),p.y)
	return world


func _test_terrain(map: Node3D) -> void:
	await get_tree().physics_frame
	# An actual formerly buried I-490 shoulder just past the eastbound I-590 merge.
	var shoulder := Vector2(5328.43,1263.84)
	var centerline := Vector2(5330.02,1258.99)
	var deck: float = map._deck_height(centerline,0.0,"I-490")
	var raw: float = map.elevation_at(shoulder.x,shoulder.y)
	var old_deck: float = map._imported_deck_height(centerline,0.0,"I-490")
	var tile: Vector2i = map._tile_for(shoulder)
	var cell: Node3D = map._loaded.get(tile)
	if not is_instance_valid(cell):
		_check("sampled I-490 shoulder streaming cell current",false)
		return
	var ground := cell.get_node("RochesterGround") as MeshInstance3D
	var vertices: PackedVector3Array = ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var divisions := roundi(sqrt(vertices.size()))-1
	var conditioned := _surface_at(vertices, shoulder-Vector2(tile)*256.0, divisions)
	_check("actual I-490 mesh keeps a formerly buried shoulder clear (raw %.2fm above, now %.2fm clear)" %
		[raw-old_deck,deck-conditioned], raw-old_deck > 2.2 and deck-conditioned > 0.25 and divisions == 32)
	var collider: StaticBody3D = cell.get_node("RochesterRoadCollider")
	var shape := collider.get_child(0) as CollisionShape3D
	var fascia: MeshInstance3D = cell.get_node("RochesterDeckEdges")
	_check("3D fascia exists but the only asphalt collider is top-only", fascia.mesh.get_aabb().size.y > 0.38
		and fascia.get_child_count() == 0 and not shape.shape.backface_collision
		and cell.get_node("RochesterTerrainSkirt").get_child_count() == 0)
	var q := PhysicsRayQueryParameters3D.create(Vector3(centerline.x,deck+1.7,centerline.y),
		Vector3(centerline.x,deck-0.7,centerline.y),1)
	var hit := map.get_world_3d().direct_space_state.intersect_ray(q)
	_check("reference deck remains a real upward road collider", not hit.is_empty()
		and hit.collider.is_in_group("rochester_road_surface") and hit.normal.y > 0.70)
	# Waterfront can extend the north grid. Older Rochester checkouts may
	# still provide the original 24-tile extent while taking this test fix.
	var map_north: Variant = map.get("_north_tiles")
	var north_tiles := 24 if map_north == null else int(map_north)
	_check("far LOD mask covers every live tile but leaves outside cells visible",
		map._ground_cover.get_pixel(tile.x+36,tile.y+north_tiles).r > 0.99 and map._ground_cover.get_pixel(0,0).r < 0.01
		and not map._ground_cover_dirty and map.find_child("RochesterDistantTerrain",false,false) != null)
	_test_terrain_edges(map,false)


func _test_terrain_edges(map: Node3D, require_finer: bool) -> void:
	var joins := 0
	var joins_finer := 0
	var bad := 0
	var largest_normal_error := 0.0
	for id: Vector2i in map._loaded:
		for direction: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			var peer := id+direction
			if not map._loaded.has(peer):
				continue
			var a: ArrayMesh = map._loaded[id].get_node("RochesterGround").mesh
			var b: ArrayMesh = map._loaded[peer].get_node("RochesterGround").mesh
			var a_arrays := a.surface_get_arrays(0)
			var b_arrays := b.surface_get_arrays(0)
			var ad := roundi(sqrt(a_arrays[Mesh.ARRAY_VERTEX].size()))-1
			var bd := roundi(sqrt(b_arrays[Mesh.ARRAY_VERTEX].size()))-1
			if ad == bd:
				continue
			var fine := a_arrays if ad>bd else b_arrays
			var coarse := b_arrays if ad>bd else a_arrays
			var fd := maxi(ad,bd)
			var cd := mini(ad,bd)
			var across_x := direction==Vector2i.RIGHT
			var outer_f := fd if ad>bd else 0
			var outer_c := 0 if ad>bd else cd
			for i in range(fd+1):
				var iff := i*(fd+1)+outer_f if across_x else outer_f*(fd+1)+i
				var step := float(i)*cd/fd
				var lo := floori(step)
				var hi := mini(lo+1,cd)
				var ic0 := lo*(cd+1)+outer_c if across_x else outer_c*(cd+1)+lo
				var ic1 := hi*(cd+1)+outer_c if across_x else outer_c*(cd+1)+hi
				var y0: Vector3 = coarse[Mesh.ARRAY_VERTEX][ic0]
				var y1: Vector3 = coarse[Mesh.ARRAY_VERTEX][ic1]
				var height := lerpf(y0.y,y1.y,step-lo)
				if absf(fine[Mesh.ARRAY_VERTEX][iff].y-height)>0.001:
					bad+=1
				var n0: Vector3 = coarse[Mesh.ARRAY_NORMAL][ic0]
				var n1: Vector3 = coarse[Mesh.ARRAY_NORMAL][ic1]
				var n: Vector3 = fine[Mesh.ARRAY_NORMAL][iff]
				largest_normal_error=maxf(largest_normal_error,n.distance_to(n0.lerp(n1,step-lo).normalized()))
			joins+=1
			joins_finer+=int(fd==64)
	# Mesh normals use engine octahedral packing, then normalize for lighting.
	_check("mixed terrain borders share heights and lighting (%d joins, %d high detail, error %.4f)" %
		[joins,joins_finer,largest_normal_error], joins > 0 and (not require_finer or joins_finer>0) and bad == 0 and largest_normal_error < 0.002)


func _surface_at(vertices: PackedVector3Array, local: Vector2, div: int) -> float:
	var p := local/(256.0/float(div))
	var x := floori(p.x)
	var z := floori(p.y)
	var dx := p.x-x
	var dz := p.y-z
	var i := z*(div+1)+x
	var a := vertices[i].y
	var b := vertices[i+1].y
	var c := vertices[i+div+1].y
	var d := vertices[i+div+2].y
	if dx+dz <= 1.0:
		return a*(1.0-dx-dz)+b*dx+c*dz
	return d*(dx+dz-1.0)+b*(1.0-dz)+c*(1.0-dx)


func _test_navigation(shell: Node, map: Node3D, nav: CanvasLayer) -> void:
	var tree := get_tree()
	var controller := shell.get_node("OverworldController")
	for i in range(150):
		if not controller._booting and not controller._loading_screen.is_active():
			break
		await tree.process_frame
	_check("north-up local minimap and map popup share the road cache", nav._minimap.visible
		and is_same(nav._minimap._tiles,nav._map_view._tiles) and nav._minimap._tiles.size() > 1000)
	var hud: OverworldHUD = shell.get_node("OverworldHUD")
	var view := get_viewport().get_visible_rect()
	var mini: Rect2 = nav._minimap.get_global_rect()
	var district: Rect2 = nav._district_strip.get_global_rect()
	var drive_hint: Rect2 = map._drive_prompt.get_global_rect()
	_check("minimap uses equal safe top/right margins; drive hint is right-aligned below it",
		view.encloses(mini) and view.encloses(drive_hint)
		and is_equal_approx(view.end.x-mini.end.x,24.0) and is_equal_approx(mini.position.y-view.position.y,24.0)
		and is_equal_approx(drive_hint.end.x,mini.end.x) and is_equal_approx(drive_hint.position.y-mini.end.y,8.0)
		and not mini.intersects(drive_hint)
		and nav._district_strip.visible and district.position.x == 24.0
		and district.position.y >= hud.vitals_bottom()+5 and not mini.intersects(district)
		and not hud.zone_hud._territory_label.get_parent().visible)
	var line := LineEdit.new()
	shell.get_node("OverworldHUD").add_child(line)
	line.grab_focus()
	await tree.process_frame
	await _key(KEY_M)
	_check("M respects a focused input", not nav.is_map_open() and not tree.paused)
	line.release_focus()
	line.queue_free()
	var build := shell.get_node("BuildModeController")
	build.active = true
	await _key(KEY_M)
	_check("M is not intercepted while build mode owns input", not nav.is_map_open())
	build.active = false
	var saved_mouse := Input.mouse_mode
	await _key(KEY_M)
	for i in range(8):
		await tree.process_frame
	_check("real M opens clickable map and freezes only the gameplay", nav.is_map_open()
		and tree.paused and not nav._minimap.visible and not map._drive_prompt.visible
		and nav._map_view.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	_check("map draws named zones and streets", nav._map_view._viewport_road_count > 0
		and nav._map_view._visible_labels.size() >= 4)
	var zoom: float = nav._map_view._meters_per_pixel
	_send_wheel(MOUSE_BUTTON_WHEEL_UP,nav._map_view.get_global_rect().get_center())
	# Wheel input now schedules a camera animation; after just one test
	# frame it is legal for the rendered lens to be at its original scale.
	var zoom_deadline:=Time.get_ticks_msec()+750
	while nav._map_view._meters_per_pixel>=zoom-0.001 and Time.get_ticks_msec()<zoom_deadline:
		await tree.process_frame
	_check("actual popup scroll zooms the map", nav._map_view._meters_per_pixel < zoom-0.001)
	await _key(KEY_ESCAPE)
	_check("one Escape closes map and restores gameplay, not pause", not nav.is_map_open()
		and not tree.paused and not controller._paused and Input.mouse_mode == saved_mouse)
	await _key(KEY_M)
	await _key(KEY_M)
	_check("M can close the same popup", not nav.is_map_open() and not tree.paused)
	_check("navigation lives on the current Rochester map", nav.get_parent() == map)


func _test_camera(ride: CharacterBody3D, nav: CanvasLayer) -> void:
	var tree := get_tree()
	var target: float = ride._camera_zoom_target
	var before: float = ride._camera_arm.spring_length
	_send_wheel(MOUSE_BUTTON_WHEEL_DOWN,Vector2(900,500))
	for i in range(6):
		await tree.physics_frame
	_check("occupied vehicle scroll zoom eases instead of jumping", ride._camera_zoom_target > target
		and ride._camera_arm.spring_length > before and ride._camera_arm.spring_length < ride._camera_zoom_target)
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var cube := BoxShape3D.new()
	cube.size = Vector3(4.0,3.0,0.55)
	collider.shape = cube
	wall.add_child(collider)
	ride.get_parent().add_child(wall)
	wall.global_transform = Transform3D(ride.global_basis,ride.to_global(Vector3(0,1.9,2.4)))
	for i in range(8):
		await tree.physics_frame
	_check("native camera arm pulls the lens in before an obstruction", ride._camera_arm.get_hit_length() < 4.0
		and ride._camera_arm.spring_length > 6.0)
	wall.queue_free()
	await tree.process_frame
	var frozen_zoom: float = ride._camera_zoom_target
	await _key(KEY_M)
	var frozen_position := ride.global_position
	Input.action_press("move_forward")
	_send_wheel(MOUSE_BUTTON_WHEEL_DOWN,nav._map_view.get_global_rect().get_center())
	for i in range(12):
		await tree.process_frame
	Input.action_release("move_forward")
	_check("map owns zoom and prevents hidden driving", nav.is_map_open()
		and ride.global_position.is_equal_approx(frozen_position) and is_equal_approx(ride._camera_zoom_target,frozen_zoom))
	await _key(KEY_ESCAPE)
	_send_wheel(MOUSE_BUTTON_WHEEL_UP,Vector2(900,500))
	await tree.process_frame


func _send_wheel(button: MouseButton, at: Vector2) -> void:
	var wheel := InputEventMouseButton.new()
	wheel.button_index = button
	wheel.pressed = true
	wheel.position = at
	wheel.global_position = at
	Input.parse_input_event(wheel)


func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	var released := ev.duplicate() as InputEventKey
	released.pressed = false
	Input.parse_input_event(released)
	await get_tree().process_frame


func _drive_route(map: Node3D, player: CharacterBody3D, ride: CharacterBody3D,
		points: Array, label: String, initial_route: String, initial_level: float,
		starting_speed: float) -> void:
	var start: Vector2 = points[0]
	var heading: Vector2 = (points[1]-start).normalized()
	var y: float = map._deck_height(start, initial_level, initial_route) + 0.47
	ride.global_position = Vector3(start.x,y,start.y)
	ride.rotation.y = atan2(-heading.x,-heading.y)
	player.global_position = ride.global_position + Vector3(2.0,1.35,0)
	for i in range(60):
		await get_tree().process_frame
	_check(str(ride.name) + " starts on " + label, map.route_at(ride.global_position).contains(initial_route))
	# Restage the player after collision prefetch. The real E-key interaction is exercised above;
	# using the same seat admission here isolates routing from the test teleport.
	player.global_position = ride.global_position + Vector3(2.0,1.35,0)
	if not ride.try_enter(player):
		_check(str(ride.name) + " mounts for " + label, false)
		return
	map._occupied = ride
	var index := 1
	var frames := 0
	var grounded_frames := 0
	var highway_seen := false
	var tiles := {}
	var max_error := 0.0
	while index < points.size() and frames < 4200:
		var p := Vector2(ride.global_position.x, ride.global_position.z)
		var segment: Vector2 = points[index]-points[index-1]
		if ((p-points[index-1]).dot(segment) >= segment.length_squared()
				or p.distance_to(points[index]) < 2.6):
			index += 1
			continue
		var speed: float = ride.speed_kmh()/3.6
		var lookahead := 3.5 + speed * 0.36
		var carrot: Vector2 = points[index]
		var remaining := lookahead - p.distance_to(carrot)
		var j := index
		while remaining > 0.0 and j < points.size()-1:
			var next: Vector2 = points[j+1]
			var leg := carrot.distance_to(next)
			if leg > remaining:
				carrot = carrot.move_toward(next, remaining)
				remaining = 0
			else:
				carrot = next
				remaining -= leg
				j += 1
		var facing := Vector2(-ride.global_basis.z.x, -ride.global_basis.z.z)
		var angle := facing.angle_to(p.direction_to(carrot))
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_press("move_right" if angle > 0.0 else "move_left", clampf(absf(angle)*1.8, 0.0, 1.0))
		var target: float = starting_speed if index < 6 else (24.0 if starting_speed < 20.0 else 30.0)
		Input.action_press("move_forward", target / ride.top_speed)
		max_error = maxf(max_error, p.distance_to(Geometry2D.get_closest_point_to_segment(p,points[index-1],points[index])))
		if max_error > 13.0 or ride.global_position.y < 132.0 or not map.ready_for_motion(ride.global_position):
			break
		tiles[map._tile_for(p)] = true
		grounded_frames += int(ride.is_on_floor())
		if frames % 24 == 0 and map.route_at(ride.global_position) == "I-490":
			highway_seen = true
		frames += 1
		await get_tree().physics_frame
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_forward")
	print("FQ_ROUTE ", ride.name, ride.global_position, map.route_at(ride.global_position), " expected waypoint=", index, " speed=", ride.speed_kmh())
	ride.release_driver(false)
	map._occupied = null
	_check("%s drives %s across %d tiles (%d/%d waypoints, %.1f m max error, %d/%d grounded frames)" % [
		ride.name, label, tiles.size(), index, points.size(), max_error, grounded_frames, frames],
		index == points.size() and highway_seen and tiles.size() >= 3 and grounded_frames > frames*0.88)


func _highway_fixture(map: Node3D) -> Array:
	for key: String in map._roads:
		for row: Array in map._roads[key]:
			var a := Vector2(float(row[0]), float(row[1]))
			var b := Vector2(float(row[2]), float(row[3]))
			if row[7] == "I-490" and row[4] == 0 and row[5] == 0 and a.x < -1800 and a.x > -6500 and absf(a.y) < 4000 and a.distance_to(b) > 105.0:
				return row
	return []


func _press(root: Node, label: String) -> void:
	for node in root.find_children("*", "Button", true, false):
		if node.text == label and node.visible and not node.disabled:
			node.pressed.emit()
			return
	_check("visible button: " + label, false)
	get_tree().quit(1)


func _action(name: StringName) -> void:
	var event := InputEventAction.new()
	event.action = name
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame
	var release := event.duplicate() as InputEventAction
	release.pressed = false
	Input.parse_input_event(release)
	Input.flush_buffered_events()


func _check(label: String, pass_check: bool) -> void:
	if not pass_check:
		_fail += 1
	print("FQ_ROC ", "PASS " if pass_check else "FAIL ", label)
