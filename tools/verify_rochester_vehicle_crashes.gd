extends Node3D

const Vehicle = preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
const SURFACE_RADIUS_M := 155.0
var _fails := 0

class Driver extends CharacterBody3D:
	var accepts_input := true

	func is_input_enabled() -> bool:
		return accepts_input

	func set_input_enabled(enabled: bool) -> void:
		accepts_input = enabled


class PedestrianContact extends StaticBody3D:
	var contacts := 0
	var closing_speed := 0.0

	func receive_rochester_impact(_where: Vector3, _velocity: Vector3, closing: float) -> void:
		contacts += 1
		closing_speed = closing
		set_deferred("collision_layer",0)


func _ready() -> void:
	call_deferred("_run")


func ready_for_motion(_point: Vector3) -> bool:
	return true


func _run() -> void:
	_add_box(Vector3(0.0,-0.5,0.0),Vector3(115.0,1.0,280.0)).add_to_group(Vehicle.RideSurface.ROAD)
	var wall := _add_box(Vector3(0.0,1.0,-10.0),Vector3(12.0,2.0,0.4))
	var bike := _ride(true)
	var car := _ride(false)
	for result: Array in [[car,13.0,false],[bike,3.2,false],[bike,16.0,true]]:
		await _wall_strike(result[0],result[1],result[2])
	wall.queue_free()
	await get_tree().physics_frame
	await _pedestrian_probe(car,20.0,0.71,29.0)
	await _pedestrian_probe(bike,25.0,0.26,22.0)
	await _fallen_bike_runout(bike)
	await _two_vehicle_probe(car,bike)
	await _debris_probe(car)
	await _hard_landing_probe(car,7.0,false)
	await _hard_landing_probe(bike,3.5,false)
	await _hard_landing_probe(bike,8.0,true)
	for ride: CharacterBody3D in [car,bike]:
		_check("%s suspension bounds remain small after its collisions" % ride.name,ride.floor_snap_length<=0.15)
	var crest := _make_crest()
	for ride: CharacterBody3D in [car,bike]:
		# The game motorcycle has deliberately heavier air gravity, so it
		# must reach a higher speed than the sedan at the same real crest.
		for speed_mph: float in [30.0,65.0,96.0,128.0 if ride.motorcycle else 116.0]:
			await _sweep_crest(ride,speed_mph)
	crest.queue_free()
	get_tree().quit(1 if _fails else 0)


func _wall_strike(ride: CharacterBody3D, speed: float, should_eject: bool) -> void:
	var actor := _seat(ride,Vector3(0.0,0.19,-4.0))
	var ejected: Array = []
	var on_ejection := func(passenger: CharacterBody3D, impulse: Vector3) -> void:
		ejected.append([passenger,impulse,ride.rochester_chassis_velocity()])
	ride.driver_ejected.connect(on_ejection)
	await _hold(12)
	_seed(ride,speed)
	var bounce := 0.0
	var bounced_off := false
	for i in 135:
		await get_tree().physics_frame
		bounce = maxf(bounce,ride.rochester_chassis_velocity().z)
		bounced_off = bounced_off or (bounce>0.15 and ride.get_real_velocity().z>0.15)
		if bounced_off and (not should_eject or not ejected.is_empty()):
			break
	_check("%s physical wall impact at %.1f m/s produced a visible rebound (%.2f m/s)" %
		[ride.name,speed,bounce],bounced_off and bounce>speed*0.09 and bounce<speed*0.32)
	_check("%s ejection is %s for this contact (camera/controls restored before the event)" %
		[ride.name,"required" if should_eject else "not expected"],
		ejected.size()==1 and ejected[0][0]==actor and ejected[0][1].y>0.0
		and ejected[0][2].z>0.0 and ride.driver==null and actor.visible and actor.is_input_enabled()
		and actor.collision_layer!=0 if should_eject else ejected.is_empty() and ride.driver==actor)
	ride.driver_ejected.disconnect(on_ejection)
	_retire_driver(ride,actor)
	await _hold(2)


func _pedestrian_probe(ride:CharacterBody3D,lane_x:float,offset:float,speed:float)->void:
	var pedestrian := PedestrianContact.new()
	pedestrian.collision_layer = Vehicle.PEDESTRIAN_CONTACT_LAYER
	pedestrian.collision_mask = 0
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.6
	collider.shape = capsule
	pedestrian.add_child(collider)
	add_child(pedestrian)
	pedestrian.global_position=Vector3(lane_x+offset,0.80,-15.0)
	var actor := _seat(ride,Vector3(lane_x,0.19,-3.0))
	await _hold(12)
	_seed(ride,speed)
	var inbound:=Vector3.ZERO
	var outbound:=Vector3.ZERO
	for i:int in range(70):
		inbound=ride._motion
		await get_tree().physics_frame
		if pedestrian.contacts>0:
			outbound=ride._motion
			break
	var lost:=inbound.length()-outbound.length()
	var turn:=rad_to_deg(inbound.angle_to(outbound)) if not outbound.is_zero_approx() else 180.0
	_check("%s actual offset pedestrian contact keeps course (%.2f°), slows %.2f m/s" %
		[ride.name,turn,lost],pedestrian.contacts==1 and pedestrian.closing_speed>8.0
		and turn<0.25 and lost>0.4 and lost<speed*0.20 and ride.driver==actor)
	await _hold(10)
	_check("%s clears pedestrian position without rebound or repeated contact" % ride.name,
		ride.global_position.z < -15.0 and absf(ride.global_position.x-lane_x)<0.36 and pedestrian.contacts==1)
	_retire_driver(ride,actor)
	pedestrian.queue_free()
	await _hold(2)


func _fallen_bike_runout(bike:CharacterBody3D)->void:
	var runs:Array[Dictionary]=[]
	for spec:Array in [[Vector3(4.8,0,-3.6),0.0],[Vector3(4.8,0,-20.0),3.2]]:
		var actor:=_seat(bike,Vector3(-6.0,0.19,74.0))
		await _hold(12)
		var begin:=bike.global_position
		bike._motion=spec[0]
		bike.velocity=Vector3(spec[0].x,spec[1],spec[0].z)
		bike._eject_rider(Vector3(3,1,-2))
		var rise:=0.0
		var air:=0
		var side_after_air:=0.0
		for i:int in range(420):
			await get_tree().physics_frame
			rise=maxf(rise,bike.global_position.y-begin.y)
			if not bike.is_on_floor():
				air+=1
				side_after_air=bike.global_position.x-begin.x
			if not bike._settling_unoccupied:
				break
		var d:=bike.global_position-begin
		var roll:=absf(bike._chassis.rotation.z)
		runs.append({"m":Vector2(d.x,d.z).length(),"side":absf(d.x),"rise":rise,"air":air})
		var ground_side:=absf(d.x-side_after_air)
		_check("fallen bike settles leaned; ground drift %.2f m (%.2f m including air)" %
			[ground_side,absf(d.x)],not bike._settling_unoccupied and bike.is_on_floor()
			and ground_side<1.6 and roll>0.65)
		_retire_driver(bike,actor)
		await _hold(3)
	var low:=runs[0];var high:=runs[1]
	_check("seeded ejection runout scales with energy: low %.2f m, fast %.2f m, fast airborne %d ticks" %
		[low.m,high.m,high.air],low.m>0.2 and low.m<4.0 and high.m>low.m*2.0
		and high.air>3 and high.rise>0.12 and low.rise<0.10)


func _two_vehicle_probe(car: CharacterBody3D,bike: CharacterBody3D) -> void:
	var idle_at := Vector3(36.0,0.19,-10.0)
	bike.reset_developer_motion()
	bike.global_position = idle_at
	var actor := _seat(car,Vector3(36.0,0.19,-4.0))
	await _hold(12)
	_seed(car,12.0)
	await _hold(85)
	var moved := idle_at.z-bike.global_position.z
	_check("parked motorcycle receives the heavier sedan's impact and rolls %.2f m" % moved,
		moved>1.5 and bike.driver==null and is_instance_valid(car))
	bike.set_physics_process(false)
	bike.reset_developer_motion()
	bike.global_position = Vector3(51.0,0.19,10.0)
	_retire_driver(car,actor)
	await _hold(2)


func _debris_probe(car: CharacterBody3D) -> void:
	# Freeze a rigid fixture only in this test so it cannot get pushed out
	# of the way and hide a missing collision layer.
	var debris := RigidBody3D.new()
	debris.freeze = true
	debris.collision_layer = Vehicle.DEBRIS_CONTACT_LAYER
	debris.collision_mask = 1
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size=Vector3(4.0,0.65,0.23)
	collider.shape=box
	debris.add_child(collider)
	add_child(debris)
	debris.global_position=Vector3(-21.0,0.33,-9.0)
	var actor := _seat(car,Vector3(-21.0,0.19,-3.0))
	await _hold(12)
	_seed(car,11.0)
	var contacted := false
	for i in 80:
		await get_tree().physics_frame
		for j in car.get_slide_collision_count():
			contacted = contacted or car.get_slide_collision(j).get_collider()==debris
	_check("moving chassis physically contacts solid fixture debris on its own layer",
		contacted and car.global_position.z>debris.global_position.z+0.50)
	_retire_driver(car,actor)
	debris.queue_free()
	await _hold(2)


func _hard_landing_probe(ride: CharacterBody3D, height: float, should_eject: bool) -> void:
	var actor := _seat(ride,Vector3(-38.0,height,23.0))
	var falling := false
	var floor_hit := false
	var rise := 0.0
	var ejected := false
	var impact_y := 0.0
	for i in 155:
		await get_tree().physics_frame
		falling = falling or ride.velocity.y < -7.0
		if falling and ride.is_on_floor() and not floor_hit:
			floor_hit = true
			impact_y = ride.global_position.y
		if floor_hit:
			rise = maxf(rise,ride.global_position.y-impact_y)
		ejected = ejected or ride.driver==null
		if rise>=0.16 and (not should_eject or ejected):
			break
	_check("%s hard landing rebounds %.2fm and %s rider" %
		[ride.name,rise,"ejects" if should_eject else "keeps"],
		floor_hit and rise>=0.16 and ejected==should_eject)
	_retire_driver(ride,actor)
	await _hold(2)


func _crest_y(s:float) -> float:
	return 14.0-s*s/(2.0*SURFACE_RADIUS_M)


func _make_crest() -> StaticBody3D:
	var shape := ConcavePolygonShape3D.new()
	var faces := PackedVector3Array()
	for segment in range(200):
		var sa := -25.0+float(segment)*0.25
		var sb := sa+0.25
		var al := Vector3(-5.0,_crest_y(sa),-sa)
		var ar := Vector3(5.0,_crest_y(sa),-sa)
		var bl := Vector3(-5.0,_crest_y(sb),-sb)
		var br := Vector3(5.0,_crest_y(sb),-sb)
		faces.append_array(PackedVector3Array([al,bl,ar,ar,bl,br]))
	shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.add_child(collider)
	body.add_to_group(Vehicle.RideSurface.ROAD)
	add_child(body)
	return body


func _sweep_crest(ride: CharacterBody3D,mph: float) -> void:
	const ENTRY_S := -23.0
	var actor := _seat(ride,Vector3(0.0,_crest_y(ENTRY_S)+0.27,-ENTRY_S))
	await _hold(24)
	var speed := mph/Vehicle.MPH_PER_MPS
	_seed(ride,speed)
	Input.action_press("move_forward",speed/ride.top_speed)
	var longest_air := 0
	var current_air := 0
	var observed_release := false
	var final_s := ENTRY_S
	for i in 225:
		await get_tree().physics_frame
		final_s = -ride.global_position.z
		if final_s > 18.0:
			break
		# Ignore staging. Thereafter count actual floor state alongside the
		# controller's release flag, not merely intention to launch.
		if final_s < -17.0:
			continue
		current_air = 0 if ride.is_on_floor() else current_air+1
		longest_air = maxi(current_air,longest_air)
		observed_release = observed_release or (ride._crest_airborne and not ride.is_on_floor())
	Input.action_release("move_forward")
	_check("%s %.0f MPH on continuous %.0fm-radius road crest: airborne %d ticks; release %s" %
		[ride.name,mph,SURFACE_RADIUS_M,longest_air,str(observed_release)],
		final_s>18.0 and (observed_release and longest_air>=3 if mph>100.0 else not observed_release and longest_air<=1))
	_retire_driver(ride,actor)
	await _hold(2)


func _seat(ride: CharacterBody3D,point: Vector3) -> Driver:
	var actor := Driver.new()
	var body := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius=0.32
	capsule.height=1.72
	body.shape = capsule
	actor.add_child(body)
	add_child(actor)
	ride.reset_developer_motion()
	ride.global_position = point
	actor.global_position = point+Vector3(1.45,0.90,0.0)
	_check("%s seat admission" % ride.name,ride.try_enter(actor))
	return actor


func _retire_driver(ride: CharacterBody3D,actor: Driver) -> void:
	ride.release_driver(false)
	ride.set_physics_process(false)
	ride.global_position = Vector3(50.0 if ride.motorcycle else 47.0,0.19,10.0)
	actor.queue_free()


func _ride(motorcycle: bool) -> CharacterBody3D:
	var ride := Vehicle.new()
	ride.world_map = self
	ride.motorcycle = motorcycle
	ride.name = "Motorcycle" if motorcycle else "Sedan"
	add_child(ride)
	ride.global_position = Vector3(50.0 if motorcycle else 47.0,0.19,10.0)
	return ride


func _add_box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var geo := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	geo.shape = box
	body.add_child(geo)
	add_child(body)
	body.global_position = at
	return body


func _seed(ride: CharacterBody3D,speed: float) -> void:
	ride._forward_speed = speed
	ride._motion = Vector3.FORWARD*speed


func _hold(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _check(name: String,pass_: bool) -> void:
	print("FQ_VEHICLE_CRASH ", "PASS " if pass_ else "FAIL ",name)
	_fails+=int(not pass_)
