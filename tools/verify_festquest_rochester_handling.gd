## Normal controls from the real title/menu on test-only flat pavement and rolling grades.
## Records actual physics displacement, not its controller's target/smoothed HUD reading.
extends "res://tools/verify_festquest_rochester_ride_contacts.gd"

const MPH := 3600.0/1609.344
const LEVEL_TEST := [Vector2(-15,0),Vector2(900,0)]
const ROLLING_TEST := [
	Vector2(-15,0),Vector2(4,0),Vector2(9,0.38),Vector2(15,0.50),Vector2(20,0.18),
	Vector2(25,0.02),Vector2(31,0.40),Vector2(36,0.79),Vector2(42,0.92),
	Vector2(48,0.63),Vector2(54,0.12),Vector2(72,0.12)
]

const SMALL_STEP_TEST := [
	Vector2(-15,0),Vector2(15.99,0),Vector2(16.01,0.15),Vector2(76,0.15)
]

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
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	var controller := shell.get_node("OverworldController")
	while router.current_map_id != &"fq_rochester" or router._transitioning or controller._booting:
		if Time.get_ticks_msec()-boot > 80_000:
			_check("regular game reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map := MapContext.instance.active_map
	var player := MapContext.instance.player
	var p := Vector3(-600,map.elevation_at(-600,-520)+42.0,-520)
	for ride_name in ["Sedan","Motorcycle"]:
		var ride := map.get_node(ride_name) as CharacterBody3D
		var parked:=ride.global_transform
		await _measure_level(map,ride,player,p)
		await _measure_cornering(map,ride,player,p)
		ride.global_transform=parked
	var bike: CharacterBody3D = map.get_node("Motorcycle")
	await _measure_rolling(map,bike,player,p,ROLLING_TEST,"rolling")
	await _measure_rolling(map,bike,player,p,SMALL_STEP_TEST,"150mm deck join")
	tree.quit(0 if _fail==0 else 1)


func _measure_level(map: Node3D, ride: CharacterBody3D, player: CharacterBody3D, at: Vector3) -> void:
	var floor := _make_surface(map,at,LEVEL_TEST)
	await _stage(ride,player,at+Vector3.UP*0.20)
	if not ride.try_enter(player):
		_check(str(ride.name)+" mounts on level calibration road",false)
		floor.queue_free()
		return
	map._occupied = ride
	Input.action_press("move_forward")
	var frame := 0
	var t30 := 0.0
	while frame < 650 and _measured_mph(ride)<59.98:
		await get_tree().physics_frame
		frame+=1
		if t30==0.0 and _measured_mph(ride)>=29.98:
			t30=float(frame)/Engine.physics_ticks_per_second
	var t60 := float(frame)/Engine.physics_ticks_per_second
	var at60 := _measured_mph(ride)
	Input.action_release("move_forward")
	for coast_tick in 120:
		await get_tree().physics_frame
	var coast_drop := at60-_measured_mph(ride)
	var coast_lights: bool = ride._brake_lights_active
	Input.action_press("move_forward")
	for tick in 250:
		if _measured_mph(ride)>=59.98:
			break
		await get_tree().physics_frame
	Input.action_release("move_forward")
	var start_stop := ride.global_position
	var braking_from := _measured_mph(ride)
	Input.action_press("move_backward")
	var stop_ticks := 0
	var brake_lamp_seen := false
	while stop_ticks < 400 and _measured_mph(ride)>0.85:
		await get_tree().physics_frame
		stop_ticks+=1
		brake_lamp_seen=brake_lamp_seen or ride._brake_lights_active
	Input.action_release("move_backward")
	var stopped := ride.global_position
	var stop_m := Vector2(stopped.x-start_stop.x,stopped.z-start_stop.z).length()
	var stop_t := float(stop_ticks)/Engine.physics_ticks_per_second
	Input.action_press("move_forward")
	for tick in 400:
		if _measured_mph(ride)>=32.0:
			break
		await get_tree().physics_frame
	var pre_space := _measured_mph(ride)
	Input.action_press("jump") # Space in normal driving is solely handbrake.
	for tick in 90:
		await get_tree().physics_frame
	var space_drop := pre_space-_measured_mph(ride)
	var handbrake_lamp: bool = ride._brake_lights_active
	Input.action_release("jump")
	Input.action_release("move_forward")
	print("FQ_HANDLING ",ride.name," t30=",t30," t60=",t60," actual60=",at60,
		" coast_drop=",coast_drop," brake_from=",braking_from," brake_distance=",stop_m,
		" brake_time=",stop_t," Space_with_gas_drop=",space_drop)
	if OS.get_environment("FQ_HANDLING_BASELINE")!="1":
		var bike: bool = ride.motorcycle
		_check(str(ride.name)+" real 0–60 MPH with fading acceleration (%.2fs / 0–30 %.2fs)" % [t60,t30],
			at60>=59.98 and t60>(3.8 if bike else 5.5) and t60<(5.4 if bike else 7.6) and t60-t30>t30)
		_check(str(ride.name)+" 60 MPH coast rolls off gradually without brake light (%.1f MPH over 2s)" % coast_drop,
			coast_drop>=3.0 and coast_drop<=8.0 and not coast_lights)
		_check(str(ride.name)+" real service stop from 60 MPH (%.1fm, %.2fs)" % [stop_m,stop_t],
			braking_from>=59.98 and stop_m>38.0 and stop_m<64.0 and stop_t>2.8 and stop_t<4.7 and brake_lamp_seen)
		_check(str(ride.name)+" throttle + Space brakes rather than accelerating (%.1f MPH lost)" % space_drop,
			pre_space>=32.0 and space_drop>=10.0 and handbrake_lamp and not ride._crest_airborne)
	ride.release_driver(false)
	map._occupied = null
	floor.queue_free()
	await get_tree().physics_frame


func _measure_rolling(map: Node3D, bike: CharacterBody3D, player: CharacterBody3D, at: Vector3,
		profile: Array, label: String) -> void:
	var floor := _make_surface(map,at,profile)
	await _stage(bike,player,at+Vector3.UP*0.20)
	if not bike.try_enter(player):
		_check("bike mounts on rolling calibration road",false)
		floor.queue_free()
		return
	map._occupied = bike
	Input.action_press("move_forward",9.0/float(bike.top_speed))
	var gaps: Array[float] = []
	var ticks_on_floor := 0
	var samples := 0
	var expected_samples := 0
	var total := 0
	var airborne := 0
	# Normal gaps include the brief non-ballistic contact interruptions at a join.
	var temporary_unloaded := 0
	var visual_gap_unloaded := 0.0
	var loose_frames := 0
	var longest_loose := 0
	for tick in 570:
		await get_tree().physics_frame
		var travel := at.z-bike.global_position.z
		if travel > 62.0:
			break
		if travel<5.0:
			continue
		total+=1
		airborne+=int(bike._crest_airborne)
		if not bike.is_on_floor():
			temporary_unloaded+=1
			for gap in _tire_errors(bike):
				visual_gap_unloaded=maxf(visual_gap_unloaded,absf(gap))
			continue
		ticks_on_floor+=1
		var errors := _tire_errors(bike)
		expected_samples+=2
		var worst_here := 0.0
		for gap in errors:
			worst_here = maxf(worst_here,absf(gap))
			gaps.append(absf(gap))
			samples+=1
		loose_frames = loose_frames+1 if worst_here>0.075 else 0
		longest_loose = maxi(longest_loose,loose_frames)
	Input.action_release("move_forward")
	gaps.sort()
	var p95 := gaps[floori((gaps.size()-1)*0.95)] if not gaps.is_empty() else INF
	var maximum := gaps[-1] if not gaps.is_empty() else INF
	print("FQ_HANDLING bike ",label," p95 tire gap=",p95," peak=",maximum," samples=",samples,
		"/",expected_samples," grounded=",ticks_on_floor,"/",total," ballistic=",airborne,
		" temporary_unloaded=",temporary_unloaded," visual_gap_unloaded=",visual_gap_unloaded,
		" transient_frames_over_75mm=",longest_loose)
	if OS.get_environment("FQ_HANDLING_BASELINE")!="1":
		# A sharp 150mm rise can put the projected tire point on the vertical
		# face rather than a top; measure how quickly it settles as well as peak.
		var peak_limit := 0.20 if label.contains("join") else 0.035
		_check("bike tires track %s asphalt (p95 %.1fcm, grounded peak %.1fcm, %d loose frames)" %
			[label,p95*100.0,maximum*100.0,longest_loose],
			airborne==0 and samples>expected_samples*0.98 and total>100 and ticks_on_floor>total*0.92
			and p95<0.015 and maximum<peak_limit and visual_gap_unloaded<0.13 and longest_loose<=12)
	bike.release_driver(false)
	map._occupied = null
	floor.queue_free()


func _measured_mph(ride: CharacterBody3D) -> float:
	var v := ride.get_real_velocity()
	return Vector2(v.x,v.z).length()*MPH

## Stable flat pad; seed only the approach speed, then exercise ordinary
## mounted input. Measure both chassis yaw and trajectory heading change.
func _measure_cornering(map:Node3D,ride:CharacterBody3D,player:CharacterBody3D,at:Vector3)->void:
	var pad:=_make_surface(map,at,LEVEL_TEST)
	var reports:Array=[]
	for trial:Array in [[9.0,false],[27.0,false],[57.0,false],[15.0,false],[15.0,true]]:
		await _stage(ride,player,at+Vector3.UP*0.20)
		if not ride.try_enter(player):
			_check(str(ride.name)+" mounts for cornering",false)
			pad.queue_free()
			return
		map._occupied=ride
		var approach:float=trial[0]
		var rear:bool=trial[1]
		for _i in 5:
			await get_tree().physics_frame
		ride._motion=Vector3.FORWARD*approach
		ride._forward_speed=approach
		ride.velocity=ride._motion
		Input.action_press("move_right")
		if rear:
			Input.action_press("jump")
		var start_yaw:=ride.rotation.y
		for _i in 36:
			await get_tree().physics_frame
		var v:=ride.get_real_velocity()
		var heading:=absf(rad_to_deg(atan2(v.x,-v.z)))
		var yaw:=absf(rad_to_deg(angle_difference(start_yaw,ride.rotation.y)))
		reports.append([yaw,heading])
		Input.action_release("move_right")
		Input.action_release("jump")
		ride.release_driver(false)
		map._occupied=null
	var a:Array=reports[0]
	var b:Array=reports[1]
	var c:Array=reports[2]
	_check("%s full steer at 20/60/128 mph in 0.60s: yaw %.1f/%.1f/%.1f°, trajectory %.1f/%.1f/%.1f°" %
		[ride.name,a[0],b[0],c[0],a[1],b[1],c[1]],a[0]>b[0]*2 and b[0]>c[0]*1.7 and c[0]<6.5
		and a[1]>b[1]*1.5 and b[1]>c[1]*1.4)
	var normal:float=reports[3][0]
	var rear:float=reports[4][0]
	_check("%s rear brake differentiates handling at 34 mph: %.1f° turn vs %.1f° without" %
		[ride.name,rear,normal],rear<normal*0.90 if ride.motorcycle else rear>normal*1.25)
	pad.queue_free()
	await get_tree().physics_frame
