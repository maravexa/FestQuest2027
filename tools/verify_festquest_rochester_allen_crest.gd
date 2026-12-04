## No authored test track: drives the existing scene's Allen Street deck on ordinary input.
extends "res://tools/verify_festquest_rochester.gd"

# Packed NYS Streets road source 437630243, northeast to southwest within one named city corridor.
const APPROACH := Vector2(-273.46,-629.03)
const END := Vector2(-377.14,-550.89)
const Surface = preload("res://ff27/scripts/rochester/rochester_ride_surface.gd")
const REAL_DECK_APPROACH_CREST := Vector2(-310.1,-601.4)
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
		await _run_allen(map,player,ride,11.0,false)
		await _run_allen(map,player,ride,35.0,true)
	tree.quit(0 if _fail==0 else 1)


func _run_allen(map: Node3D, player: CharacterBody3D, ride: CharacterBody3D,
		target_mps: float, expect_air: bool) -> void:
	var bearing := APPROACH.direction_to(END)
	var from := APPROACH+bearing*4.0
	var height: float = map._deck_height(from,0.0,"Allen Street")
	ride.release_driver(false)
	ride.global_position = Vector3(from.x,height+0.23,from.y)
	ride.rotation.y = atan2(-bearing.x,-bearing.y)
	player.global_position = ride.global_position+ride.global_basis.x*1.7+Vector3.UP*0.9
	for i in 64:
		await get_tree().physics_frame
	player.global_position = ride.global_position+ride.global_basis.x*1.7+Vector3.UP*0.9
	var named: String = map.route_at(ride.global_position)
	if named!="Allen Street" or not ride.try_enter(player):
		_check("%s stages on the real Allen Street road (matched %s)" % [ride.name,named],false)
		return
	map._occupied = ride
	Input.action_press("move_forward",target_mps/float(ride.top_speed))
	var airborne := 0
	var grounded_near := 0
	var position_first := Vector2.ZERO
	var air_before := false
	var launches := 0
	var max_gap := 0.0
	var last_floor_grade := 0.0
	var launch_grade := 0.0
	var close_to_mapped_crest := false
	var launch_speed := 0.0
	var launch_vy := 0.0
	var fastest := 0.0
	var landing_seen := false
	var distance := 0.0
	var last_site := Vector2.ZERO
	for i in 750:
		await get_tree().physics_frame
		var here := Vector2(ride.global_position.x,ride.global_position.z)
		distance = (here-from).dot(bearing)
		last_site = here
		var v := ride.get_real_velocity()
		fastest = maxf(fastest,Vector2(v.x,v.z).length()*MP_CONVERSION)
		if here.distance_to(REAL_DECK_APPROACH_CREST)<14.0 and ride.is_on_floor():
			grounded_near+=1
		if ride.is_on_floor():
			var normal := ride.get_floor_normal()
			last_floor_grade = -normal.dot(Vector3(bearing.x,0,bearing.y))/maxf(normal.y,0.66)
		var air_now: bool = ride._crest_airborne and not ride.is_on_floor()
		if air_now:
			airborne+=1
			var hit := Surface.below(ride,ride.global_position-Vector3.UP*0.18,0.25,5.0)
			if not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface"):
				max_gap = maxf(max_gap,ride.global_position.y-0.18-float(hit.position.y))
			if not air_before:
				launches+=1
				if launches == 1:
					position_first = here
					launch_speed = Vector2(v.x,v.z).length()*MP_CONVERSION
					launch_vy = ride.velocity.y
					launch_grade = last_floor_grade
				close_to_mapped_crest = close_to_mapped_crest or here.distance_to(REAL_DECK_APPROACH_CREST)<11.0
		if airborne>0 and ride.is_on_floor() and not ride._crest_airborne and air_before:
			landing_seen = true
		air_before = air_now
		if distance>=114.0:
			break
	Input.action_release("move_forward")
	var description := "%s real Allen Street %.0f MPH trial (%.1f m to %s, peak %.1f MPH, %d launches/%d air ticks, first %s / %.1f MPH / %.2f m/s up from %.1f%% grade, %.2f m gap, %d grounded near crest)" % [
		ride.name,target_mps*MP_CONVERSION,distance,last_site,fastest,launches,airborne,position_first,launch_speed,
		launch_vy,launch_grade*100.0,max_gap,grounded_near]
	if expect_air:
		_check(description,airborne>=5 and landing_seen and close_to_mapped_crest and distance>108.0
			and launch_speed>45.0 and launch_vy>0.55 and launch_grade>0.02 and max_gap>0.16)
	else:
		_check(description,distance>99.0 and grounded_near>=10 and airborne==0)
	ride.release_driver(false)
	map._occupied = null
