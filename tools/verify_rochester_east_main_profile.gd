## Real downtown entry: bridge and valley floor in different collision layers,
## historic junction ties still usable, and both rides can cross the entire span.
extends "res://tools/verify_festquest_rochester.gd"

const Fit = preload("res://ff27/scripts/rochester/rochester_vertical_alignment.gd")
const PATH_POINTS := [Vector2(131.0,-344.67),Fit.CITY_WEST,Vector2(181.06,-359.93),
	Vector2(214.17,-371.57),Vector2(246.67,-381.23),Vector2(283.24,-392.54),
	Fit.CITY_EAST,Vector2(365.0,-416.30)]

func _exercise() -> void:
	Engine.physics_ticks_per_second = 120
	Engine.time_scale = 3.0
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	var start := Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester":
		if Time.get_ticks_msec()-start>60_000:
			_check("normal menus enter Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	_check("East Main profile recognized both real original source abutments",map._vertical_alignment.city_enabled)
	var wait_for := Vector2(214.0,-372.0)
	player.global_position=Vector3(wait_for.x,157.0,wait_for.y)
	for i in 100:
		await tree.physics_frame
	await _verify_decks(map,player)
	await _ride_bridge(map,player,map.get_node("Sedan"),false)
	await _ride_bridge(map,player,map.get_node("Motorcycle"),true)
	tree.quit(0 if _fail==0 else 1)


func _verify_decks(map: Node3D, player: CharacterBody3D) -> void:
	var shared := 0.0
	for tie: Array in [[Fit.CITY_WEST,"Graves Street"],[Fit.CITY_EAST,"South Avenue"],[Fit.CITY_EAST,"St Paul Street"]]:
		shared=maxf(shared,absf(map._deck_height(tie[0],0.0,Fit.CITY_MAIN)-map._deck_height(tie[0],0.0,tie[1])))
	_check("all same-grade road abutment heights unchanged (max drift %.6f m)"%shared,shared<0.001)
	await get_tree().physics_frame
	var hit_upper:=0
	var hit_lower:=0
	var min_gap:=INF
	for station in range(-5,6):
		for cross in [-0.92,0.11,1.05]:
			var p:=Vector2(211.0,-370.45)+float(station)*1.5*Vector2(0.945,-0.327)+float(cross)*Vector2(0.327,0.945)
			var height: float=map._deck_height(p,1.0,Fit.CITY_MAIN)
			var a:=_road_ray(map,player,p,height+1.0,height-0.3)
			var b:=_road_ray(map,player,p,height-1.0,height-16.0)
			if not a.is_empty() and a.collider.is_in_group("rochester_road_surface"):
				hit_upper+=1
			if not b.is_empty() and b.collider.is_in_group("rochester_ground_surface"):
				hit_lower+=1
			if not a.is_empty() and not b.is_empty():
				min_gap=minf(min_gap,a.position.y-b.position.y-0.65)
	_check("%d/33 upper deck hits and %d/33 independent valley-floor hits; %.2f m modeled minimum clearance"%
		[hit_upper,hit_lower,min_gap],hit_upper==33 and hit_lower==33 and min_gap>3.8)


func _road_ray(map: Node3D,player: CharacterBody3D,p: Vector2, source:float,target:float)->Dictionary:
	var q:=PhysicsRayQueryParameters3D.create(Vector3(p.x,source,p.y),Vector3(p.x,target,p.y),1,[player.get_rid()])
	q.hit_back_faces=false
	return map.get_world_3d().direct_space_state.intersect_ray(q)


func _ride_bridge(map:Node3D, p:CharacterBody3D, car:CharacterBody3D, westbound:bool) -> void:
	var path := PATH_POINTS.duplicate()
	if westbound:
		path.reverse()
	var origin:Vector2=path[0]
	var heading:Vector2=origin.direction_to(path[1])
	var parked: CharacterBody3D = map.get_node("Sedan" if car.name=="Motorcycle" else "Motorcycle")
	parked.global_position = Vector3(origin.x-50.0,168.0,origin.y-35.0)
	car.release_driver(false)
	car.global_position=Vector3(origin.x,map._deck_height(origin,0.0,Fit.CITY_MAIN)+0.48,origin.y)
	car.rotation.y=atan2(-heading.x,-heading.y)
	p.global_position=car.global_position+Vector3.UP*1.5
	for i in 12:
		await get_tree().physics_frame
	p.global_position=car.global_position+Vector3.UP*1.5
	if not car.try_enter(p):
		_check(str(car.name)+" can mount at East Main",false)
		return
	map._occupied=car
	var station:=1
	var frames:=0
	var contact:=0
	var profile:=0.0
	while station<path.size() and frames<3000:
		var here:=Vector2(car.global_position.x,car.global_position.z)
		var target:Vector2=path[station]
		var from:Vector2=path[station-1]
		if here.distance_to(target)<2.25:
			station+=1
			continue
		profile=maxf(profile,here.distance_to(Geometry2D.get_closest_point_to_segment(here,from,target)))
		var current_heading:=Vector2(-car.global_basis.z.x,-car.global_basis.z.z)
		var angle:=current_heading.angle_to(here.direction_to(target))
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_press("move_right" if angle>0.0 else "move_left",clampf(absf(angle)*2.0,0.0,1.0))
		Input.action_press("move_forward",9.0/car.top_speed)
		contact+=int(car.is_on_floor())
		await get_tree().physics_frame
		frames+=1
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_forward")
	car.release_driver(false)
	map._occupied=null
	_check("%s drives East Main %s tie to tie (%d/%d stations, %d/%d grounded, %.2fm max lateral error)"%
		[car.name,"westbound" if westbound else "eastbound",station,path.size(),contact,frames,profile],
		station==path.size() and contact>=frames*0.95 and profile<2.7)
