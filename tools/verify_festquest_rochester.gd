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
	for ride: CharacterBody3D in [sedan, motorcycle]:
		player.global_position = ride.global_position + Vector3(2.3, 1.4, 0)
		await tree.physics_frame
		await _action("interact")
		await tree.process_frame
		_check("actual E mounts " + str(ride.name), ride.driver == player and map._occupied == ride and not player.visible)
		if ride.driver != player:
			continue
		var from := ride.global_position
		Input.action_press("move_forward")
		var peak_speed := 0
		for i in range(110):
			await tree.physics_frame
			peak_speed = maxi(peak_speed, ride.speed_kmh())
		var moved := ride.global_position.distance_to(from)
		Input.action_release("move_forward")
		_check("%s accelerates and moves (%.1f m, %d km/h)" % [ride.name, moved, peak_speed], moved > 6.0 and peak_speed >= 22)
		Input.action_press("jump")
		for i in range(90):
			await tree.physics_frame
		Input.action_release("jump")
		_check("Space handbrake reduces speed", ride.speed_kmh() < peak_speed)
		await _action("interact")
		await tree.process_frame
		_check("E dismount restores avatar, camera and collision", ride.driver == null and player.visible and player.collision_mask != 0 and player.is_input_enabled())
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
		for i in range(60):
			await tree.process_frame
		_check("I-490 collision tile ready before moving", map.ready_for_motion(sedan.global_position) and map.route_at(sedan.global_position) == "I-490")
		await _action("interact")
		await tree.process_frame
		var from := sedan.global_position
		Input.action_press("move_forward")
		for i in range(180):
			await tree.physics_frame
		Input.action_release("move_forward")
		var delta := sedan.global_position - from
		_check("sedan travels on I-490 (%.1f m)" % Vector2(delta.x, delta.z).length(),
			sedan.driver == player and Vector2(delta.x, delta.z).length() > 26.0 and absf(delta.y) < 12.0 and map.route_at(sedan.global_position) == "I-490")
		_check("bounded active collision tile footprint", map._loaded.size() <= 81)
		sedan.release_driver(false)
		map._occupied = null
	for ride: CharacterBody3D in [sedan, motorcycle]:
		await _drive_route(map, player, ride, RAMP_ROUTE, "South Plymouth ramp→I-490",
			"to Interstate 490 Eastbound", 0.0, 13.0)
		await _drive_route(map, player, ride, I590_MERGE_ROUTE, "I-590 merge on I-490",
			"I-490", 0.75, 24.0)
	tree.quit(0 if _fail == 0 else 1)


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
	await get_tree().process_frame
	var release := event.duplicate() as InputEventAction
	release.pressed = false
	Input.parse_input_event(release)


func _check(label: String, pass_check: bool) -> void:
	if not pass_check:
		_fail += 1
	print("FQ_ROC ", "PASS " if pass_check else "FAIL ", label)
