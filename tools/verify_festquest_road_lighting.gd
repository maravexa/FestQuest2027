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
	lighting._refresh(player.global_position)
	var cells: Dictionary = lighting._fixture_cells
	_check("visuals are at most two instanced batches per small cell",
		not cells.is_empty() and cells.size() <= 121 and cells.values().all(func(node: Node3D) -> bool:
			return node.get_child_count() == 3 and node.get_child(0) is MultiMeshInstance3D \
				and node.get_child(1) is MultiMeshInstance3D and node.get_child(2) is StaticBody3D))
	var deployed := {}
	for fixture: Dictionary in lighting._fixtures:
		deployed[fixture.street] = true
	_check("eight graph-derived urban corridors plus two pilot streets, not a one-block showcase",
		lighting._fixtures.size() >= 190 and deployed.size() >= 10 and deployed.has("Park Avenue"))
	_check("curved tapered pole and optic have distinct simpler distance meshes",
		lighting._high[0].get_surface_count() == 1 and lighting._high[1].get_surface_count() == 1
		and lighting._high[0].surface_get_array_index_len(0) > 2*lighting._low[0].surface_get_array_index_len(0)
		and lighting._high[0].get_aabb().end.y > 6.0)
	var spawn: Vector3 = player.global_position
	var sedan := map.get_node("Sedan") as Node3D
	var bike := map.get_node("Motorcycle") as Node3D
	var signpost := lighting.get_node_or_null("WestMainFitzhughStreetSign") as Node3D
	_check("fresh Overworld start puts both rides and the Fitzhugh corner sign within sight",
		spawn.distance_to(sedan.global_position) < 6.0 and spawn.distance_to(bike.global_position) < 13.0
		and is_instance_valid(signpost) and spawn.distance_to(signpost.global_position) < 18.0
		and player.camera_gimbal.global_basis.z.dot(sedan.global_basis.z) > 0.99)
	var star := map.get_node_or_null("TimesSquareLandmark") as Node3D
	await tree.physics_frame
	_check("street name is double-faced, fixed to the pole with searchable mixed-case blades",
		signpost != null and signpost.get_meta("lamp_mount",false) and signpost.find_children("*","Label3D",true,false).size() == 4
		and signpost.find_children("*","Label3D",true,false).any(func(l: Label3D) -> bool: return l.text == "S Fitzhugh St"))
	var pole_hit := _side_hit(map,Vector3(downtown[0].base)+Vector3.UP*1.2)
	var overhang_clear := _side_hit(map,Vector3(downtown[0].head)-Vector3.UP*4.8)
	_check("street posts physically block a side ray, not the road beneath the head",
		pole_hit and not overhang_clear)
	var landmark_solid := false
	if star != null:
		var ray := PhysicsRayQueryParameters3D.create(star.global_position + Vector3.UP*15,
			star.global_position + Vector3.UP*2, 1)
		var hit := star.get_world_3d().direct_space_state.intersect_ray(ray)
		landmark_solid = hit.get("collider") == star.get_node("LandmarkCollision")
	_check("the identifiable, individually authored landmark is a reserved solid, not a random block",
		star != null and star.get_meta("landmark_name") == "Times Square Building"
		and star.get_node("FourFinCrown").multimesh.instance_count == 16 and landmark_solid)
	var reveals := map.find_children("RochesterBuildingReveals","MultiMeshInstance3D",true,false)
	_check("the new frontage kit provides detailed batched surrounds downtown",
		not reveals.is_empty() and reveals.all(func(item:MultiMeshInstance3D)->bool: return item.multimesh.instance_count>0))
	var green: Node3D = map._loaded[Vector2i(-1,-2)].get_node_or_null("RochesterGreenery")
	var planted: int = green.get_meta("placements").filter(func(row: Dictionary)->bool: return row.get("arrival",false)).size() if green != null else 0
	_check("arrival has deterministic foliage accents kept beyond sidewalk clearances",planted>=3)
	if OS.get_environment("FQ_ROADSIDE_DETAIL_CAPTURE") == "1":
		await _capture_city_detail(shell,clock,lighting,signpost,downtown[0])
	clock.skip_to_phase(&"midnight")
	lighting._refresh(spawn + Vector3.UP*2)
	var lights_downtown := _count(lighting)
	_check("downtown gets real night spots at the default spawn without a second pool",
		lights_downtown == 3 and lighting._assignments.all(func(id: int) -> bool:
			return id >= 0 and lighting._fixtures[id].street in ["West Main Street","Street-name junction"]))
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
		map.street_at(upper) == "I-490" and map.street_at(lower) == "S-590" and upper.y-lower.y > 5.0)
	await tree.physics_frame
	_check("both production decks have separate road collision surfaces",
		# Source centerlines cross at these coordinates; upper half-width is
		# 5.1 m and lower 4.2 m. New road surface sits one 2% crown above deck datum.
		_road_hit(player,upper+Vector3.UP*(5.1*0.020)) and _road_hit(player,lower+Vector3.UP*(4.2*0.020)))
	_verify_spanning_deck(player,lower,upper)
	_check("upper asphalt intersects a real downward spot",
		lighting._spots.any(func(s: SpotLight3D) -> bool: return _contains(s, upper)))
	_check("entire sampled underpass cross-section is below spot volume",
		_underpass_outside_spots(map, lighting))
	_check("street lights cast no shadows and leave the vehicle headlight intact",
		lighting._spots.all(func(s: SpotLight3D) -> bool: return not s.shadow_enabled)
		and map.get_node("Sedan")._headlight.spot_range > 25.0)
	var graph_sign: Dictionary = lighting._sign_cells.values()[0][0]
	var sign_xz: Vector2 = graph_sign.p
	lighting._refresh(lighting.to_global(Vector3(sign_xz.x,map._grade.sample(sign_xz),sign_xz.y)))
	_check("real network four-way receives both names with local-only sign cost",
		lighting._live_signs.has(sign_xz) and lighting._live_signs.size() < 8 and lighting._sign_cells.size() >= 20
		and lighting._live_signs[sign_xz].find_children("*","Label3D",true,false).size() == 4)
	lighting._refresh(upper + Vector3.UP*9)
	_check("leaving the district drops all nearby detailed text nodes",lighting._live_signs.is_empty())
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



## Raster gate uses the game's actual midnight environment, with no diagnostic
## ambient/fill light and no car headlights. Ground ROI is compared to itself.
func _capture_city_detail(shell: Node,clock: DayNightCycle,lights: Node3D,signpost: Node3D,fixture: Dictionary) -> void:
	var previous := get_viewport().get_camera_3d()
	var cam := Camera3D.new()
	shell.add_child(cam)
	cam.fov = 55.0
	cam.make_current()
	clock.set_fog_enabled(false)
	var p := signpost.global_position+Vector3(0.65,3.71,0.36)
	cam.global_position = p+Vector3(0.2,0.1,4.3)
	cam.look_at(p)
	await _city_image("day-street-name")
	p = Vector3(fixture.base)+Vector3.UP*3.9-Vector3(fixture.outward)*1.45
	cam.global_position = p+Vector3(8.5,-2.30,5.0)
	cam.look_at(p)
	await _city_image("day-streetlight")
	p = Vector3(fixture.head)-Vector3.UP*6.0
	cam.global_position = p+Vector3(-7,1.85,1.3)
	cam.look_at(p)
	clock.skip_to_phase(&"midnight")
	# Phase changes / camera tracking must work without manually refreshing
	# the light pool. Freeze it only after natural allocation for a paired test.
	await get_tree().create_timer(0.45).timeout
	var active: Array = lights._spots.filter(func(s: SpotLight3D) -> bool: return s.visible)
	_check("actual foot camera and clock activate 3 spotlights at night",active.size() == 3)
	lights.set_process(false)
	for spot: SpotLight3D in active:
		spot.hide()
	var off: Image = await _city_image("night-lights-off")
	for spot: SpotLight3D in active:
		spot.show()
	var on: Image = await _city_image("night-lights-on")
	var total := 0.0
	var samples := 0
	for x in range(int(on.get_width()*0.46),int(on.get_width()*0.56),4):
		for y in range(int(on.get_height()*0.56),int(on.get_height()*0.69),4):
			total += on.get_pixel(x,y).get_luminance()-off.get_pixel(x,y).get_luminance()
			samples += 1
	print("FQ_ROAD_LIGHTING measured street-level on-off mean code delta ",total/maxi(samples,1)," samples ",samples)
	_check("lights brighten actual asphalt, not just the glowing lens",total/maxi(samples,1)>0.025)
	lights.set_process(true)
	previous.make_current()
	cam.queue_free()
	clock.skip_to_phase(&"noon")


func _city_image(name_: String) -> Image:
	for k in 6:
		await RenderingServer.frame_post_draw
	var image_ := get_viewport().get_texture().get_image()
	var path := OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join(name_+".png")
	_check("capture " + name_,image_.save_png(path) == OK)
	return image_


func _side_hit(map: Node3D,p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(p-Vector3.RIGHT*0.7,p+Vector3.RIGHT*0.7,1)
	var hit := map.get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit.collider.is_in_group("rochester_street_pole")


func _road_hit(player: PhysicsBody3D, point: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP*1.55, point - Vector3.UP*0.17)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface") \
		and absf(hit.position.y - point.y) < 0.035


func _verify_spanning_deck(player: PhysicsBody3D, lower: Vector3, upper: Vector3) -> void:
	var space := player.get_world_3d().direct_space_state
	var hits := 0
	var smallest_gap := INF
	for x in range(-4,5):
		for z in range(-2,3):
			var shift := Vector3(float(x)*0.56+0.113,0.0,float(z)*0.22+0.071)
			var upper_ray := PhysicsRayQueryParameters3D.create(upper+shift+Vector3.UP*0.55,
				upper+shift-Vector3.UP*0.55,1,[player.get_rid()])
			var lower_ray := PhysicsRayQueryParameters3D.create(lower+shift+Vector3.UP*0.55,
				lower+shift-Vector3.UP*0.55,1,[player.get_rid()])
			var top := space.intersect_ray(upper_ray)
			var bottom := space.intersect_ray(lower_ray)
			if top.is_empty() or bottom.is_empty() or not top.collider.is_in_group("rochester_road_surface") \
				or not bottom.collider.is_in_group("rochester_road_surface"):
				print("FQ_SPAN_SAMPLE ",shift," top=",top.get("collider")," lower=",bottom.get("collider"))
				continue
			hits+=1
			smallest_gap=minf(smallest_gap,top.position.y-bottom.position.y-0.65)
	_check("%d/45 cross-span ray pairs hit separate real road faces; estimated minimum game soffit gap %.2fm" %
		[hits,smallest_gap], hits==45 and smallest_gap>4.85)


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
	var site: Vector3 = active[0].global_position if not active.is_empty() else eye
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
