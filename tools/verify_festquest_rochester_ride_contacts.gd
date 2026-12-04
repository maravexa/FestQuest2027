## Actual production Rochester vehicles on controlled test-only physical decks.
## No scripted jump/boost or elevation change after acceleration begins.
extends "res://tools/verify_festquest_rochester.gd"

const Surface = preload("res://ff27/scripts/rochester/rochester_ride_surface.gd")
const RADIUS := 0.33
## The grade rises continuously and eases over the 20% crest. No discontinuous launch lip.
const CREST := [Vector2(-110,0),Vector2(14,0),Vector2(19,0.50),Vector2(24,1.40),
	Vector2(30,2.60),Vector2(32,2.80),Vector2(35,2.71),Vector2(52,0.50),Vector2(105,0.50)]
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
	for i in 2:
		var ride := sedan if i == 0 else bike
		var at := p+Vector3(55+i*24,0,0)
		await _drive_case(map,ride,player,at,CREST,6.5,false,"slow roll over the same authored jump",&"rochester_jump_surface")
		var medium := await _drive_case(map,ride,player,at,CREST,17.5,true,"medium authored jump",&"rochester_jump_surface")
		var fast := await _drive_case(map,ride,player,at,CREST,25.0,true,"fast authored jump",&"rochester_jump_surface")
		_check("%s faster approach increases airtime and launch speed (%d→%d ticks, %.1f→%.1f MPH)" %
			[ride.name,medium.get("ticks",0),fast.get("ticks",0),medium.get("speed",0.0),fast.get("speed",0.0)],
			fast.get("ticks",0) > medium.get("ticks",0)+3 and fast.get("speed",0.0) > medium.get("speed",0.0)+6.0)
		await _drive_case(map,ride,player,at,FLAT,24.0,false,"flat control")
		await _drive_case(map,ride,player,at,DOWNHILL,24.0,false,"flat-to-downhill control")
		await _drive_case(map,ride,player,at,CREST,25.0,true,"natural off-road crest",&"rochester_ground_surface")
		await _drive_pavement_at_top_speed(map,ride,player,at)
		await _leave_real_gap(map,ride,player,at)
	tree.quit(0 if _fail==0 else 1)


func _make_surface(map: Node3D, center: Vector3, profile: Array,
		surface_kind: StringName = &"rochester_road_surface") -> StaticBody3D:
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
	body.add_to_group(surface_kind)
	if surface_kind == &"rochester_jump_surface":
		body.add_to_group(&"rochester_road_surface")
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


func _drive_case(map: Node3D, ride: CharacterBody3D, player: CharacterBody3D, p: Vector3,
		shape: Array, limit_mps: float, should_jump: bool, title: String,
		surface_kind: StringName = &"rochester_road_surface") -> Dictionary:
	var road := _make_surface(map,p,shape,surface_kind)
	# Start medium and fast trials farther up the very same flat approach
	# so normal gradual acceleration can reach their requested speeds.
	var run_up := 68.0 if should_jump else 0.0
	await _stage(ride,player,p+Vector3(0,0.20,run_up))
	await _key(KEY_E)
	if ride.driver != player:
		_check("%s %s production E mount" % [ride.name,title],false)
		road.queue_free()
		await get_tree().physics_frame
		return {}
	var saw_crest := false
	var landed := false
	var timed_air := 0
	var max_gap := 0.0
	var launch_speed := 0.0
	var highest_vy := 0.0
	var min_planar := INF
	var max_planar := 0.0
	var gravity_sum := 0.0
	var gravity_samples := 0
	var last_vertical := 0.0
	var after_recontact := false
	var recontact_ticks := 0
	var landing_speed := 0.0
	var actual_air_on_ground_control := 0
	var travel := 0.0
	var dt := 1.0/Engine.physics_ticks_per_second
	var throttle := limit_mps/float(ride.top_speed)
	Input.action_press("move_forward",throttle)
	for frame in 680:
		await get_tree().physics_frame
		travel = p.z-ride.global_position.z
		var unlocked: bool = ride._crest_airborne
		if not should_jump and travel > 2.0 and not ride.is_on_floor():
			actual_air_on_ground_control += 1
		if should_jump and travel >= 24.0 and travel <= 35.0 and OS.get_environment("FQ_CREST_TRACE") == "1":
			var at := ride.global_position-Vector3.UP*0.18
			var here := Surface.below(ride,at,1.0,2.0)
			var nose := Surface.below(ride,at+Vector3.FORWARD*1.6,1.0,2.0)
			var lead := Surface.below(ride,at+Vector3.FORWARD*2.7,1.0,2.0)
			var probe: float = ride.BIKE_CREST_LEAD_M if ride.motorcycle else ride.SEDAN_CREST_LEAD_M
			print("FQ_CREST ",ride.name," s=",snappedf(travel,0.01)," y=",at.y-p.y," grounded=",ride.is_on_floor(),
				" speed=",ride._motion.length()," actual_y=",ride.get_real_velocity().y,
				" floor_n=",ride.get_floor_normal()," road=",here.get("position")," nose=",nose.get("position"),
				" lead=",lead.get("position")," select=",Surface.crest_takeoff(ride,ride.get_real_velocity(),probe,ride.ROAD_GRAVITY))
		if unlocked and not ride.is_on_floor():
			saw_crest = true
			timed_air += 1
			if timed_air == 1:
				launch_speed = Vector2(ride.velocity.x,ride.velocity.z).length()*ride.MPH_PER_MPS
				# No acceleration should be added while airborne, whether we
				# continue to ask for power or release the normal throttle.
				Input.action_release("move_forward")
			else:
				gravity_sum += (last_vertical-ride.velocity.y)/dt
				gravity_samples += 1
			last_vertical = ride.velocity.y
			highest_vy = maxf(highest_vy,ride.velocity.y)
			var planar := Vector2(ride.velocity.x,ride.velocity.z).length()
			min_planar = minf(min_planar,planar)
			max_planar = maxf(max_planar,planar)
			var foot := ride.global_position-Vector3.UP*0.18
			var hit := Surface.below(ride,foot,0.30,5.0)
			if not hit.is_empty():
				max_gap = maxf(max_gap,foot.y-float(hit.position.y))
		if saw_crest and not landed and not unlocked and ride.is_on_floor():
			landed = true
			landing_speed = Vector2(ride.velocity.x,ride.velocity.z).length()
			Input.action_press("jump") # Normal-mode Space brakes; there is no jump binding.
		if landed and ride.is_on_floor() and ride.floor_snap_length > 0.80:
			recontact_ticks += 1
			var speed := Vector2(ride.velocity.x,ride.velocity.z).length()
			after_recontact = recontact_ticks>=8 and ride._brake_lights_active and speed < landing_speed-0.40
		if (not should_jump and travel >= 47.5) or after_recontact and travel>35.0 or travel>=93.0:
			break
	Input.action_release("move_forward")
	Input.action_release("jump")
	var gravity := gravity_sum/maxi(1,gravity_samples)
	var data := "(%.1f m, %d airborne ticks, %.2f m gap, %.2f m/s climb, %.1f MPH, %.2f m/s²)" % [
		travel,timed_air,max_gap,highest_vy,launch_speed,gravity]
	if should_jump:
		_check("%s %s launches and recontacts under gravity %s" % [ride.name,title,data],
			saw_crest and landed and after_recontact and timed_air>=7 and max_gap>=(0.10 if ride.motorcycle else 0.12)
			and highest_vy>0.85 and launch_speed>=24 and max_planar-min_planar<0.55 and absf(gravity-ride._air_gravity())<0.30)
	else:
		_check("%s %s stays grounded with no launch (%d natural contact misses) %s" %
			[ride.name,title,actual_air_on_ground_control,data],
			not saw_crest and travel>40 and actual_air_on_ground_control < 5)
	ride.release_driver(false)
	map._occupied = null
	road.queue_free()
	await get_tree().physics_frame
	return {"ticks":timed_air,"speed":launch_speed}

func _drive_pavement_at_top_speed(map: Node3D, ride: CharacterBody3D, player: CharacterBody3D, at: Vector3) -> void:
	var floor := _make_surface(map,at,CREST)
	await _stage(ride,player,at+Vector3(0,0.20,22))
	if not ride.try_enter(player):
		_check(str(ride.name)+" mounts on ordinary high-speed asphalt",false)
		floor.queue_free()
		return
	map._occupied = ride
	# Seed only horizontal rolling speed to represent already arriving at
	# highway speed. All vertical motion below belongs to production physics.
	var top: float = ride.top_speed
	ride._forward_speed = top
	ride._motion = Vector3.FORWARD*top
	ride.velocity = ride._motion
	Input.action_press("move_forward")
	var saw_release := false
	var current_air := 0
	var longest_air := 0
	var total_air := 0
	var peak := 0.0
	var tested := 0
	var travel := 0.0
	for tick in 110:
		await get_tree().physics_frame
		travel = at.z-ride.global_position.z
		if travel>70.0:
			break
		if travel<14.0:
			continue
		tested+=1
		var v := ride.get_real_velocity()
		peak = maxf(peak,Vector2(v.x,v.z).length()*ride.MPH_PER_MPS)
		saw_release = saw_release or ride._crest_airborne or ride._crest_release_remaining > 0.0
		current_air = 0 if ride.is_on_floor() else current_air+1
		total_air += int(not ride.is_on_floor())
		longest_air = maxi(longest_air,current_air)
	Input.action_release("move_forward")
	_check("%s ordinary 20%% asphalt crest at highway speed (%.1f MPH, %d/%d airborne ticks, longest %d, %.1fm)" %
		[ride.name,peak,total_air,tested,longest_air,travel],
		travel>69.0 and tested>35 and peak>top*ride.MPH_PER_MPS*0.93
		and not saw_release and longest_air<=1 and total_air<=2)
	ride.release_driver(false)
	map._occupied = null
	floor.queue_free()
	await get_tree().physics_frame


func _leave_real_gap(map: Node3D, ride: CharacterBody3D, player: CharacterBody3D, at: Vector3) -> void:
	var shelf := _make_surface(map,at,[Vector2(-15.0,0),Vector2(12.0,0)])
	await _stage(ride,player,at+Vector3.UP*0.20)
	if not ride.try_enter(player):
		_check(str(ride.name)+" mounts on the incomplete pavement fixture",false)
		shelf.queue_free()
		return
	map._occupied = ride
	Input.action_press("move_forward")
	var gravity_total := 0.0
	var previous_vy := 0.0
	var count := 0
	var drop := 0.0
	var saw_release := false
	for tick in 195:
		await get_tree().physics_frame
		var travel := at.z-ride.global_position.z
		if travel < 15.5 or ride.is_on_floor():
			continue
		if count>0:
			gravity_total+=(previous_vy-ride.velocity.y)*Engine.physics_ticks_per_second
		previous_vy = ride.velocity.y
		count += 1
		drop = maxf(drop,at.y+0.18-ride.global_position.y)
		saw_release = saw_release or ride._crest_airborne or ride._crest_release_remaining > 0.0
		if count>=16:
			break
	Input.action_release("move_forward")
	var measured := gravity_total/maxi(1,count-1)
	_check("%s missing pavement is a real fall, not a road snap (%.2f m, %.2f m/s²)" %
		[ride.name,drop,measured],count>=15 and drop>0.20 and absf(measured-ride._air_gravity())<0.20 and not saw_release)
	ride.release_driver(false)
	map._occupied = null
	shelf.queue_free()
	await get_tree().physics_frame
