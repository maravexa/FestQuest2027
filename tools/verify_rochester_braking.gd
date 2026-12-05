extends Node3D
## Production vehicle controller and Godot contacts on a flat, empty test road.
## Avoids traffic/streaming/gradient variance and measures body motion, not HUD
## smoothing or commanded speed. Seed 60 MPH to isolate braking from 0–60 behavior.
const Vehicle = preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
const SPEED_60 := 60.0/Vehicle.MPH_PER_MPS
const STOP_THRESHOLD := 1.0/Vehicle.MPH_PER_MPS
var _fails := 0


func _ready() -> void:
	call_deferred("_run")


func ready_for_motion(_point: Vector3) -> bool:
	return true


func _run() -> void:
	var track := StaticBody3D.new()
	track.add_to_group(Vehicle.RideSurface.ROAD)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40,1,500)
	shape.shape = box
	shape.position.y = -0.5
	track.add_child(shape)
	add_child(track)
	var actor := CharacterBody3D.new()
	actor.collision_layer=0
	actor.collision_mask=0
	add_child(actor)
	var bike = _vehicle(true,actor)
	var sedan = _vehicle(false,actor)
	var service := await _sample(bike,"move_backward",9.0)
	var rear := await _sample(bike,"jump",9.0)
	var coast := await _sample(bike,"",2.0)
	var car_service := await _sample(sedan,"move_backward",9.0)
	var car_rear := await _sample(sedan,"jump",9.0)
	var car_coast := await _sample(sedan,"",2.0)
	_check("bike service brake | %.2fs %.1fm" % [service.seconds,service.distance],
		service.seconds>=2.65 and service.seconds<=3.20 and service.distance>34.0 and service.distance<42.0)
	_check("bike rear brake overrides held throttle | %.2fs %.1fm" % [rear.seconds,rear.distance],
		rear.seconds>=3.35 and rear.seconds<=3.95 and rear.distance>45.0 and rear.distance<53.0)
	_check("bike coasts without brake lights | %.1f MPH after 2s" % [coast.mph],
		absf(coast.mph-53.45)<0.4 and not coast.lamp and not coast.stopped)
	_check("sedan service brake preserved | %.2fs %.1fm" % [car_service.seconds,car_service.distance],
		absf(car_service.seconds-3.60)<0.10 and absf(car_service.distance-51.0)<2.0)
	_check("sedan rear brake preserved | %.2fs %.1fm" % [car_rear.seconds,car_rear.distance],
		absf(car_rear.seconds-4.54)<0.10 and absf(car_rear.distance-65.0)<2.0)
	_check("sedan coasting preserved | %.1f MPH after 2s" % [car_coast.mph],
		absf(car_coast.mph-54.0)<0.4 and not car_coast.lamp and not car_coast.stopped)
	_check("all four brake runs stop, illuminate their brake lamp, and stay grounded",
		[service,rear,car_service,car_rear].all(func(result: Dictionary) -> bool:
			return result.stopped and result.lamp and result.grounded))
	get_tree().quit(1 if _fails else 0)


func _vehicle(is_bike: bool,actor: CharacterBody3D) -> CharacterBody3D:
	var ride := Vehicle.new()
	ride.motorcycle = is_bike
	ride.world_map = self
	add_child(ride)
	ride.driver = actor
	ride.global_position = Vector3(0 if is_bike else 4,0.19,0)
	ride.set_physics_process(false)
	return ride


func _sample(ride: CharacterBody3D, action: StringName, duration: float) -> Dictionary:
	ride.reset_developer_motion()
	ride.global_position = Vector3(0 if ride.motorcycle else 4,0.19,0)
	ride.set_physics_process(true)
	for i in range(12):
		await get_tree().physics_frame
	var rate := Engine.physics_ticks_per_second
	var from := ride.global_position
	ride._forward_speed = SPEED_60
	ride._motion = Vector3.FORWARD*SPEED_60
	if not action.is_empty():
		Input.action_press(action)
		if action==&"jump":
			Input.action_press("move_forward")
	var frames := 0
	var speed := SPEED_60
	var lamp := false
	var grounded := true
	while frames < roundi(duration*rate) and speed>STOP_THRESHOLD:
		await get_tree().physics_frame
		frames+=1
		var solved := ride.get_real_velocity()
		speed = Vector2(solved.x,solved.z).length()
		lamp = lamp or ride._brake_lights_active
		grounded = grounded and ride.is_on_floor() and not ride.is_on_wall()
	if not action.is_empty():
		Input.action_release(action)
		Input.action_release("move_forward")
	ride.set_physics_process(false)
	return {"seconds":float(frames)/rate,"distance":from.distance_to(ride.global_position),
		"mph":speed*Vehicle.MPH_PER_MPS,"stopped":speed<=STOP_THRESHOLD,"lamp":lamp,"grounded":grounded}


func _check(label: String, pass_: bool) -> void:
	print("FQ_BRAKE ", "PASS " if pass_ else "FAIL ", label)
	if not pass_:
		_fails += 1
