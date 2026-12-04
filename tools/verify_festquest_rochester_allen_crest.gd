## No authored test track: traverses actual Allen Street and legacy I-490 collision.
extends "res://tools/verify_festquest_rochester.gd"

# Packed NYS Streets road source 437630243, northeast to southwest within one named city corridor.
# Start just past State Street to give the slower normal engine a real run-up.
const APPROACH := Vector2(-223.25,-670.59)
const END := Vector2(-377.14,-550.89)
const Surface = preload("res://ff27/scripts/rochester/rochester_ride_surface.gd")
const MP_CONVERSION := 3600.0/1609.344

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
		if Time.get_ticks_msec()-boot>80_000:
			_check("normal game entry reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map := MapContext.instance.active_map
	var player := MapContext.instance.player
	for ride_name: String in ["Sedan","Motorcycle"]:
		var ride := map.get_node(ride_name) as CharacterBody3D
		await _run_allen(map,player,ride,11.0)
		await _run_allen(map,player,ride,35.0)
		await _run_i490_spike(map,player,ride)
	tree.quit(0 if _fail==0 else 1)


func _stage_on_road(map: Node3D, player: CharacterBody3D, ride: CharacterBody3D,
		start: Vector2, bearing: Vector2, route: String, grade: float) -> bool:
	var height: float = map._deck_height(start,grade,route)
	ride.release_driver(false)
	ride.global_position = Vector3(start.x,height+0.23,start.y)
	ride.rotation.y = atan2(-bearing.x,-bearing.y)
	player.global_position = ride.global_position+ride.global_basis.x*1.7+Vector3.UP*0.9
	for i in 64:
		await get_tree().physics_frame
	player.global_position = ride.global_position+ride.global_basis.x*1.7+Vector3.UP*0.9
	var named: String = map.route_at(ride.global_position)
	if named!=route or not ride.try_enter(player):
		_check("%s stages on real %s pavement (matched %s)" % [ride.name,route,named],false)
		return false
	map._occupied = ride
	return true


func _run_allen(map: Node3D, player: CharacterBody3D, ride: CharacterBody3D, target_mps: float) -> void:
	var parked := ride.global_transform
	var bearing := APPROACH.direction_to(END)
	var from := APPROACH+bearing*13.0
	if not await _stage_on_road(map,player,ride,from,bearing,"Allen Street",0.0):
		ride.global_transform = parked
		return
	Input.action_press("move_forward",target_mps/float(ride.top_speed))
	var result := await _sample_travel(ride,from,bearing,167.0,1100)
	Input.action_release("move_forward")
	var title := "%s real Allen Street %.0f MPH trial (%.1fm; peak %.1f MPH; %d unsupported ticks, longest %d; %.2fm sampled gap)" % [
		ride.name,target_mps*MP_CONVERSION,result.length,result.peak,result.air,result.longest,result.gap]
	_check(title,result.length>162.0 and result.peak >= (47.0 if target_mps>20.0 else 22.0)
		and not result.launch and result.longest<=3 and result.gap<0.48)
	ride.release_driver(false)
	map._occupied = null
	# The next trial is not a standing traffic collision test.
	ride.global_transform = parked


func _run_i490_spike(map: Node3D, player: CharacterBody3D, ride: CharacterBody3D) -> void:
	var parked := ride.global_transform
	# NYS Streets ID 442396633 contains a previously abrupt vertical change
	# near (78,177). Travel west on this existing deck before the adjacent seam.
	var a := Vector2(99.26,182.91)
	var b := Vector2(20.20,162.76)
	var bearing := a.direction_to(b)
	var from := a+3.0*bearing
	if not await _stage_on_road(map,player,ride,from,bearing,"I-490",0.626):
		ride.global_transform = parked
		return
	# Initial horizontal energy is seeded to represent a long run-up. There
	# is no upward seed, automation flight or altered road surface.
	var heading := Vector3(bearing.x,0,bearing.y)
	var speed: float = ride.top_speed
	var v := heading*speed
	ride._forward_speed = speed
	ride._motion = v
	ride.velocity = v
	Input.action_press("move_forward")
	# This benchmark brackets the suspected crest, not the unrelated narrow
	# neighboring junction; the broad suite exercises the full ramp route.
	var crest_station := (Vector2(78.0,177.5)-from).dot(bearing)
	var result := await _sample_travel(ride,from,bearing,57.0,160,crest_station)
	Input.action_release("move_forward")
	var title := "%s real I-490 source 442396633 at speed (%.1fm; %.1f MPH minimum at the crest, peak %.1f MPH; %d unsupported ticks, longest %d; %.2fm sampled gap)" % [
		ride.name,result.length,result.focus_min,result.peak,result.air,result.longest,result.gap]
	_check(title,result.length>55.0 and result.focus_samples>3 and result.focus_min>speed*MP_CONVERSION*0.91
		and not result.launch and result.longest<=3 and result.gap<0.48)
	ride.release_driver(false)
	map._occupied = null
	ride.global_transform = parked


func _sample_travel(ride: CharacterBody3D, origin: Vector2, bearing: Vector2, quota: float,
		budget: int, focus_station: float = INF) -> Dictionary:
	var air := 0
	var current_air := 0
	var longest := 0
	var peak := 0.0
	var focus_min := INF
	var focus_samples := 0
	var gap := 0.0
	var travel := 0.0
	var launch := false
	for tick in budget:
		await get_tree().physics_frame
		var here := Vector2(ride.global_position.x,ride.global_position.z)
		travel = (here-origin).dot(bearing)
		if travel>=quota:
			break
		if travel<5.0:
			continue
		var v := ride.get_real_velocity()
		var mph := Vector2(v.x,v.z).length()*MP_CONVERSION
		peak = maxf(peak,mph)
		if absf(travel-focus_station)<5.0:
			focus_samples+=1
			focus_min=minf(focus_min,mph)
		launch = launch or ride._crest_airborne or ride._crest_release_remaining>0.0
		if ride.is_on_floor():
			current_air=0
		else:
			air+=1
			current_air+=1
			longest=maxi(longest,current_air)
			var hit := Surface.below(ride,ride.global_position-Vector3.UP*0.18,0.15,1.0)
			if not hit.is_empty() and Surface.is_ordinary_road(hit.collider as Node):
				gap=maxf(gap,ride.global_position.y-0.18-float(hit.position.y))
	return {"length":travel,"peak":peak,"gap":gap,"air":air,"longest":longest,"launch":launch,
		"focus_min":focus_min,"focus_samples":focus_samples}
