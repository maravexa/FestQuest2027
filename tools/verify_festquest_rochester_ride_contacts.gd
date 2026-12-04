## Actual production Rochester vehicles on controlled test-only physical decks.
## No scripted jump/boost or elevation change after acceleration begins.
extends "res://tools/verify_festquest_rochester.gd"

const Surface = preload("res://ff27/scripts/rochester/rochester_ride_surface.gd")
const RADIUS := 0.33
const CREST := [Vector2(-8,0),Vector2(16,0),Vector2(26,4.0),Vector2(41,0.5),Vector2(90,0.5)]
const FLAT := [Vector2(-8,0),Vector2(90,0)]
const DOWNHILL := [Vector2(-8,0),Vector2(26,0),Vector2(44,-4),Vector2(90,-4)]
const SLOPE := [Vector2(-8,-2.2),Vector2(90,24.2)]
const KERB := [Vector2(-8,0),Vector2(-0.01,0),Vector2(0.01,0.15),Vector2(90,0.15)]


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot > 80_000:
			_check("normal menu reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var bike := map.get_node("Motorcycle") as CharacterBody3D
	var sedan := map.get_node("Sedan") as CharacterBody3D
	var player := MapContext.instance.player
	var p := Vector3(-610, map.elevation_at(-610,-520)+42.0,-520)
	await _check_wheels(map,bike,player,p)
	await _drive_case(map,sedan,player,p+Vector3(60,0,0),CREST,true,"uphill convex crest")
	await _drive_case(map,sedan,player,p+Vector3(85,0,0),FLAT,false,"flat control")
	await _drive_case(map,sedan,player,p+Vector3(110,0,0),DOWNHILL,false,"flat-to-downhill control")
	tree.quit(0 if _fail==0 else 1)


func _make_surface(map: Node3D, center: Vector3, profile: Array) -> StaticBody3D:
	var shape := ConcavePolygonShape3D.new()
	var faces := PackedVector3Array()
	for i in range(profile.size()-1):
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[i+1]
		var al := Vector3(-8,a.y,-a.x)
		var ar := Vector3(8,a.y,-a.x)
		var bl := Vector3(-8,b.y,-b.x)
		var br := Vector3(8,b.y,-b.x)
		faces.append_array(PackedVector3Array([al,bl,ar,ar,bl,br]))
	shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.add_to_group("rochester_road_surface")
	body.add_child(collider)
	map.add_child(body)
	body.global_position = center
	return body


func _stage(ride: CharacterBody3D, player: CharacterBody3D, start: Vector3) -> void:
	ride.reset_developer_motion()
	ride.global_position = start
	ride.rotation.y = 0.0
	player.global_position = start+Vector3(1.65,0.92,0)
	for i in 9:
		await get_tree().physics_frame


func _check_wheels(map: Node3D, bike: CharacterBody3D, player: CharacterBody3D, p: Vector3) -> void:
	for item: Array in [[FLAT, "flat", 0.25], [SLOPE, "slope", 0.45], [KERB, "150mm kerb", 0.34]]:
		var surface := _make_surface(map,p,item[0])
		await _stage(bike,player,p+Vector3.UP*float(item[2]))
		bike._align_bike_visual(0.0,true)
		var errors := _tire_errors(bike)
		_check("parked bike tire contact on %s, front/rear=%s" % [item[1],str(errors)],
			errors.size()==2 and absf(errors[0])<0.045 and absf(errors[1])<0.045)
		surface.queue_free()
		await get_tree().physics_frame
	var ground := _make_surface(map,p,FLAT)
	await _stage(bike,player,p+Vector3.UP*0.66)
	await _key(KEY_E)
	var had_air := false
	for i in 40:
		await get_tree().physics_frame
		had_air = had_air or not bike.is_on_floor()
	var land_errors := _tire_errors(bike)
	_check("mounted bike lands under gravity with both tires on the collision surface (%s)" % [str(land_errors)],
		bike.driver==player and had_air and bike.is_on_floor() and land_errors.size()==2
		and absf(land_errors[0])<0.035 and absf(land_errors[1])<0.035)
	await _key(KEY_E)
	ground.queue_free()
	await get_tree().physics_frame


func _tire_errors(vehicle: CharacterBody3D) -> Array[float]:
	var result: Array[float] = []
	for wheel: Node3D in vehicle._bike_wheels:
		var axle := wheel.global_position
		var ground := Surface.below(vehicle,axle,0.1,0.75)
		if ground.is_empty():
			continue
		var axis := wheel.global_basis.x.normalized()
		var normal: Vector3 = ground.normal
		var wheel_plane := (normal-axis*normal.dot(axis)).normalized()
		var patch := axle-wheel_plane*RADIUS
		var under := Surface.below(vehicle,patch,0.35,0.50)
		if not under.is_empty():
			result.append(patch.y-float(under.position.y))
	return result


func _drive_case(map: Node3D, sedan: CharacterBody3D, player: CharacterBody3D, p: Vector3,
		shape: Array, should_jump: bool, title: String) -> void:
	var road := _make_surface(map,p,shape)
	await _stage(sedan,player,p+Vector3.UP*0.20)
	await _key(KEY_E)
	if sedan.driver != player:
		_check(title+" production E mount",false)
		road.queue_free()
		return
	var saw_crest := false
	var landed := false
	var timed_air := 0
	var max_gap := 0.0
	var launch_speed := 0.0
	var highest_vy := 0.0
	var min_planar := INF
	var max_planar := 0.0
	var travel := 0.0
	Input.action_press("move_forward")
	for frame in 280:
		await get_tree().physics_frame
		travel = p.z-sedan.global_position.z
		var unlocked: bool = sedan._crest_airborne
		if should_jump and travel >= 21.0 and travel <= 30.0 and OS.get_environment("FQ_CREST_TRACE") == "1":
			var at := sedan.global_position-Vector3.UP*0.18
			var here := Surface.below(sedan,at,1.0,2.0)
			var nose := Surface.below(sedan,at+Vector3.FORWARD*1.6,1.0,2.0)
			var lead := Surface.below(sedan,at+Vector3.FORWARD*2.7,1.0,2.0)
			print("FQ_CREST s=",snappedf(travel,0.01)," y=",at.y-p.y," grounded=",sedan.is_on_floor(),
				" speed=",sedan._motion.length()," actual_y=",sedan.get_real_velocity().y,
				" floor_n=",sedan.get_floor_normal()," road=",here.get("position")," nose=",nose.get("position"),
				" lead=",lead.get("position")," select=",Surface.sedan_takeoff(sedan,sedan._motion,sedan.get_real_velocity(),1.0/60.0,17.0))
		if unlocked and not sedan.is_on_floor():
			saw_crest = true
			timed_air += 1
			launch_speed = maxf(launch_speed,float(sedan.road_speed_mph()))
			highest_vy = maxf(highest_vy,sedan.velocity.y)
			var planar := Vector2(sedan.velocity.x,sedan.velocity.z).length()
			min_planar = minf(min_planar,planar)
			max_planar = maxf(max_planar,planar)
			var foot := sedan.global_position-Vector3.UP*0.18
			var hit := Surface.below(sedan,foot,0.30,5.0)
			if not hit.is_empty():
				max_gap = maxf(max_gap,foot.y-float(hit.position.y))
		if saw_crest and not unlocked and sedan.is_on_floor():
			landed = true
		if (not should_jump and travel >= 47.5) or (should_jump and landed and travel>41.0) or travel>=80.0:
			break
	Input.action_release("move_forward")
	var data := "(%.1f m driven, %d airborne ticks, %.2f m gap, %.2f m/s climb, %d MPH)" % [
		travel,timed_air,max_gap,highest_vy,roundi(launch_speed)]
	if should_jump:
		_check(title+" launches and lands under ordinary gravity "+data,
			saw_crest and landed and timed_air>=9 and max_gap>=0.25 and highest_vy>1.0 and launch_speed>=30 and max_planar-min_planar<0.6)
	else:
		_check(title+" does not trigger crest takeoff "+data,not saw_crest and travel>40)
	sedan.release_driver(false)
	map._occupied = null
	road.queue_free()
	await get_tree().physics_frame
