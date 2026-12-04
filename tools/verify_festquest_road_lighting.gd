extends Node
## Production-entry probe with an optional nondestructive disposable GPU capture.
const JUNCTION := Vector2(5310.01, 1233.86)
var _failures := 0


func _ready() -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		get_tree().quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	var tree := get_tree()
	var deadline := Time.get_ticks_msec() + 45000
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	if not _press("Enter the Overworld"):
		return
	await tree.scene_changed
	if not _press("Start Game"):
		return
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec() > deadline:
			_check("load production map", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var lighting := map.get_node_or_null("RoadLightingPilot")
	if not is_instance_valid(lighting):
		_check("production map includes pilot", false)
		tree.quit(1)
		return
	var player := MapContext.instance.player
	var clock := shell.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	await tree.process_frame
	var bridge: Array = lighting._fixtures.filter(func(f: Dictionary) -> bool: return f.street == "I-490")
	var downtown: Array = lighting._fixtures.filter(func(f: Dictionary) -> bool: return f.street == "West Main Street")
	_check("six I-490 fixtures and local West Main fixtures share one three-spot pool",
		bridge.size() == 6 and downtown.size() == 3 and lighting._spots.size() == 3)
	if bridge.is_empty() or downtown.is_empty():
		tree.quit(1)
		return
	var initial_nodes: Array = lighting._spots.duplicate()
	var cells: Dictionary = lighting._fixture_cells
	_check("visuals are at most two instanced batches per small cell",
		cells.size() in [3, 4, 5, 6] and cells.values().all(func(node: Node3D) -> bool:
			return node.get_child_count() == 2 and node.get_child(0) is MultiMeshInstance3D))
	var spawn: Vector3 = player.global_position
	var sedan := map.get_node("Sedan") as Node3D
	var bike := map.get_node("Motorcycle") as Node3D
	var signpost := map.get_node_or_null("WestMainFitzhughStreetSign") as Node3D
	_check("fresh Overworld start puts both rides and the Fitzhugh corner sign within sight",
		spawn.distance_to(sedan.global_position) < 6.0 and spawn.distance_to(bike.global_position) < 13.0
		and is_instance_valid(signpost) and spawn.distance_to(signpost.global_position) < 18.0
		and player.camera_gimbal.global_basis.z.dot(sedan.global_basis.z) > 0.99)
	var star := map.get_node_or_null("TimesSquareLandmark") as Node3D
	await tree.physics_frame
	var landmark_solid := false
	if star != null:
		var ray := PhysicsRayQueryParameters3D.create(star.global_position + Vector3.UP*15,
			star.global_position + Vector3.UP*2, 1)
		var hit := star.get_world_3d().direct_space_state.intersect_ray(ray)
		landmark_solid = hit.get("collider") == star.get_node("LandmarkCollision")
	_check("the identifiable, individually authored landmark is a reserved solid, not a random block",
		star != null and star.get_meta("landmark_name") == "Times Square Building"
		and star.get_node("FourFinCrown").multimesh.instance_count == 16 and landmark_solid)
	var entrance_group: Array[Node] = map.find_children("Entrance_*", "Node3D", true, false)
	_check("detailed CC0 street entrances load with the downtown building tiles",
		entrance_group.size() >= 2 and entrance_group.all(func(entry: Node) -> bool:
			return not entry.find_children("*", "MeshInstance3D", true, false).is_empty()))
	clock.skip_to_phase(&"midnight")
	lighting._refresh(spawn + Vector3.UP*2)
	var lights_downtown := _count(lighting)
	_check("downtown gets real night spots at the default spawn without a second pool",
		lights_downtown == 3 and lighting._assignments.all(func(id: int) -> bool:
			return id >= 0 and lighting._fixtures[id].street == "West Main Street"))
	clock.skip_to_phase(&"noon")
	var upper := Vector3(JUNCTION.x, map._deck_height(JUNCTION,1.0,"I-490"), JUNCTION.y)
	var lower := Vector3(JUNCTION.x, map._deck_height(JUNCTION,0.0,"S-590"), JUNCTION.y)
	player.global_position = upper + Vector3.UP*1.3
	for i in 65:
		await tree.process_frame
	lighting.set_process(false)
	lighting._refresh(upper + Vector3.UP*9)
	_check("daylight retains fixtures and disables every spot and emission",
		_count(lighting) == 0 and not lighting._lamp_material.emission_enabled
		and cells.values().any(func(node: Node3D) -> bool: return node.visible))
	clock.skip_to_phase(&"midnight")
	lighting._refresh(upper + Vector3.UP*9)
	_check("the real day/night phase enables exactly the capped nearest spots",
		_count(lighting) == 3 and lighting._lamp_material.emission_enabled)
	_check("upper and lower road labels resolve separately at the same coordinates",
		map.street_at(upper) == "I-490" and map.street_at(lower) == "S-590" and is_equal_approx(upper.y-lower.y, 4.0))
	await tree.physics_frame
	_check("both production decks have separate road collision surfaces",
		_road_hit(player, upper) and _road_hit(player, lower))
	_check("upper asphalt intersects a real downward spot",
		lighting._spots.any(func(s: SpotLight3D) -> bool: return _contains(s, upper)))
	_check("entire sampled underpass cross-section is below spot volume",
		_underpass_outside_spots(map, lighting))
	_check("street lights cast no shadows and leave the vehicle headlight intact",
		lighting._spots.all(func(s: SpotLight3D) -> bool: return not s.shadow_enabled)
		and map.get_node("Sedan")._headlight.spot_range > 25.0)
	var old: Array = lighting._assignments.duplicate()
	lighting._refresh(lighting.to_global(lighting._fixtures[0].head) + Vector3.UP*3)
	_check("moving along the road reuses rather than creates SpotLight nodes",
		lighting._spots == initial_nodes and lighting._assignments != old and _count(lighting) <= 3)
	lighting._refresh(upper + Vector3(0,0,500))
	_check("distant fixture cells and all real lights are culled",
		_count(lighting) == 0 and cells.values().all(func(node: Node3D) -> bool: return not node.visible))
	if OS.get_environment("FQ_ROAD_LIGHT_CAPTURE") == "1":
		# Keep the baseline unobscured and invariant between shots. Diagnostic fill
		# exists only in this disposable GPU probe, never in the playable map.
		clock.set_fog_enabled(false)
		shell.get_node("Environment/SkyClouds").hide()
		shell.get_node("Environment/WeatherSystem").hide()
		player.hide()
		if is_instance_valid(clock.sun_light):
			clock.sun_light.hide()
		var fill := DirectionalLight3D.new()
		fill.light_energy = 0.35
		fill.rotation_degrees.x = -75.0
		shell.add_child(fill)
		await _capture(shell, lighting, "upper", upper + Vector3(-9, 6, -3), upper)
		var tangent := Vector2(15.14, -3.24).normalized()
		var eye := JUNCTION + tangent*6.0
		await _capture(shell, lighting, "underpass",
			Vector3(eye.x, map._deck_height(eye, 0.0, "S-590") + 1.6, eye.y), lower)
	clock.skip_to_phase(&"noon")
	_check("return to day clears spot assignments immediately",
		_count(lighting) == 0 and lighting._assignments.all(func(id: int) -> bool: return id == -1))
	print("FQ_ROAD_LIGHTING failures=", _failures)
	tree.quit(0 if _failures == 0 else 1)



func _road_hit(player: PhysicsBody3D, point: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP*1.55, point - Vector3.UP*0.17)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface") \
		and absf(hit.position.y - point.y) < 0.10


func _underpass_outside_spots(map: Node3D, lighting: Node3D) -> bool:
	# Sample ±6 m down the real S-590 underpass and ±3 m across it.
	var tangent := Vector2(15.14, -3.24).normalized()
	for along in range(-6, 7):
		for across in range(-3, 4):
			var p := JUNCTION + tangent*along + tangent.orthogonal()*across
			var lower := Vector3(p.x, map._deck_height(p, 0.0, "S-590"), p.y)
			for spot: SpotLight3D in lighting._spots:
				if _contains(spot, lower):
					return false
	return true


func _count(lighting: Node3D) -> int:
	return lighting._spots.filter(func(s: SpotLight3D) -> bool: return s.visible).size()


func _contains(spot: SpotLight3D, point: Vector3) -> bool:
	var p := spot.to_local(point)
	# A spherical range bound is typical; use the more conservative axial bound
	# so reaching the lower deck would also fail if renderer attenuation changes.
	return spot.visible and -p.z > 0.0 and -p.z <= spot.spot_range and \
		Vector2(p.x,p.y).length() <= -p.z*tan(deg_to_rad(spot.spot_angle))


func _capture(shell: Node, lighting: Node3D, label: String, eye: Vector3, target: Vector3) -> void:
	var camera := Camera3D.new()
	shell.add_child(camera)
	camera.fov = 55.0
	var baseline := Environment.new()
	baseline.background_mode = Environment.BG_COLOR
	baseline.background_color = Color(0.025, 0.025, 0.035)
	baseline.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	baseline.ambient_light_color = Color(0.6, 0.6, 0.6)
	baseline.ambient_light_energy = 0.25
	camera.environment = baseline
	camera.global_position = eye
	camera.look_at(target)
	camera.make_current()
	lighting._disable_spots()
	lighting._refresh(eye)
	for i in 20:
		await RenderingServer.frame_post_draw
	var active: Array[SpotLight3D] = []
	for light: SpotLight3D in lighting._spots:
		if light.visible:
			active.append(light)
	_check("capture " + label + " has real spots to toggle", not active.is_empty())
	var site: Vector3 = lighting.to_global(lighting._fixtures[-1].head)
	var projected := camera.unproject_position(Vector3(site.x, target.y, site.z))
	print("FQ_ROAD_LIGHTING ROI ", label, " ", projected)
	for variant in ["off", "on", "off-repeat"]:
		for light in active:
			light.visible = variant == "on"
		for i in 12:
			await RenderingServer.frame_post_draw
		var path: String = OS.get_environment("FQ_CONTRACT_USER_ROOT") + "/" + label + "-" + variant + ".png"
		_check("capture " + label + " " + variant, get_viewport().get_texture().get_image().save_png(path) == OK)
	camera.queue_free()


func _press(label: String) -> bool:
	for button: Button in get_tree().current_scene.find_children("*", "Button", true, false):
		if button.text == label and button.visible and not button.disabled:
			button.pressed.emit()
			return true
	_check("visible button: " + label, false)
	get_tree().quit(1)
	return false


func _check(label: String, passed: bool) -> void:
	_failures += 0 if passed else 1
	print("FQ_ROAD_LIGHTING ", "PASS " if passed else "FAIL ", label)
