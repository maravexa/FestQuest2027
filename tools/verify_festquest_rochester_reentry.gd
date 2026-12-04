## Exercises real player and vehicle crossing from grass back onto paved road.
extends "res://tools/verify_festquest_rochester.gd"

const WALK_CASES := [
	[Vector2(-115.1,-277.07),Vector2(-0.282,-0.959),"West Main raised curb"],
	[Vector2(-124.5,-274.35),Vector2(0.282,0.959),"West Main opposite sidewalk"],
	[Vector2(1448.0,131.82),Vector2(0.444,-0.896),"Park Avenue city curb"],
	[Vector2(6045.0,1744.90),Vector2(0.603,-0.797),"I-490 non-curbed shoulder"]
]

func _exercise() -> void:
	Engine.physics_ticks_per_second=120
	Engine.time_scale=2.0
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot>45_000:
			_check("normal play reaches Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D=MapContext.instance.active_map
	var player: CharacterBody3D=MapContext.instance.player
	var rides: Array=[map.get_node("Sedan"),map.get_node("Motorcycle")]
	for i in range(14):
		await tree.physics_frame
	_test_terrain_edges(map,true)
	for row: Array in WALK_CASES:
		var center:Vector2=row[0]
		var out:Vector2=row[1].normalized()
		var title:String=row[2]
		var route: String = "I-490" if title.begins_with("I-490") else "West Main Street"
		var grass:=center+out*(10.5 if route=="I-490" else 8.15)
		var y:float=map._deck_height(center,0.0,route)
		var pos:=Vector3(grass.x,y+1.0,grass.y)
		player.global_position=pos
		for i in 78:
			await tree.physics_frame
		for r:CharacterBody3D in rides:
			await _ride(map,player,r,center,grass,y,title)
		if route!="I-490":
			await _walk(map,player,center,grass,y,title)
	tree.quit(0 if _fail==0 else 1)

func _ride(map:Node3D,p:CharacterBody3D,r:CharacterBody3D,center:Vector2,grass:Vector2,y:float,title:String)->void:
	var d:=grass.direction_to(center)
	_park_rides(map,grass,y)
	r.release_driver(false)
	r.global_position=Vector3(grass.x,_floor(map,grass,y,p,r)+0.41,grass.y)
	r.rotation.y=atan2(-d.x,-d.y)
	r.velocity=Vector3.ZERO
	r._motion=Vector3.ZERO
	r._forward_speed=0.0
	p.global_position=r.global_position+Vector3(0,1.4,0)
	for i in 2: await get_tree().physics_frame
	p.global_position=r.global_position+Vector3(0.0,1.3,0.0)
	if p._dead: p.revive()
	p.set_input_enabled(true)
	if not r.try_enter(p):
		_check(str(r.name)+" mounts for "+title,false)
		return
	map._occupied=r
	for i in 72: await get_tree().physics_frame
	var reached:=false
	var outbound:=false
	var paved_contact:=false
	var max_step:=0.0
	var ylast:=r.global_position.y
	for phase in 2:
		var target:=center if phase==0 else grass
		for i in 460:
			var here:=Vector2(r.global_position.x,r.global_position.z)
			if here.distance_to(target)<0.95:
				if phase==0:
					reached=true
					var foot:Vector3=r.global_position
					var hit:=_surface_at_actor(map,foot,p,r)
					paved_contact=r.is_on_floor() and not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface")
				else: outbound=true
				break
			# Reverse outbound without a turn, so both phases test the original curb contact.
			r.rotation.y=atan2(-d.x,-d.y)
			if phase==0: Input.action_press("move_forward",0.17)
			else: Input.action_press("move_backward",0.55)
			ylast=r.global_position.y
			await get_tree().physics_frame
			max_step=maxf(max_step,absf(r.global_position.y-ylast))
		Input.action_release("move_forward")
		Input.action_release("move_backward")
		if not reached: break
	var pos:=Vector2(r.global_position.x,r.global_position.z)
	r.release_driver(false)
	map._occupied=null
	_check("%s %s re-enters and exits (remaining %.2fm, peak vertical step %.2fm; road=%s)"%[r.name,title,pos.distance_to(grass),max_step,reached],
		reached and paved_contact and outbound and max_step<0.36)

func _walk(map:Node3D,p:CharacterBody3D,center:Vector2,grass:Vector2,y:float,title:String)->void:
	var d:=grass.direction_to(center)
	_park_rides(map,grass,y)
	var stand_height:float=p.global_position.y-p.world_feet_y()
	p.global_position=Vector3(grass.x,_floor(map,grass,y,p,map.get_node("Sedan"))+stand_height+0.12,grass.y)
	p.velocity=Vector3.ZERO
	if p._dead: p.revive()
	p.set_input_enabled(true)
	p._auto_center_active=false
	p.camera_gimbal.rotation.y=atan2(-d.x,-d.y)
	Input.action_press("move_forward")
	var ok:=false
	for i in 345:
		p.camera_gimbal.rotation.y=atan2(-d.x,-d.y)
		if Vector2(p.global_position.x,p.global_position.z).distance_to(center)<1.1:
			ok=true
			break
		await get_tree().physics_frame
	Input.action_release("move_forward")
	_check("Player walks "+title+" grass → asphalt without jumping (remaining %.2fm)"%Vector2(p.global_position.x,p.global_position.z).distance_to(center),ok)

func _floor(map:Node3D,p:Vector2,y:float,player:CharacterBody3D,ride:CharacterBody3D)->float:
	var q:=PhysicsRayQueryParameters3D.create(Vector3(p.x,y+3,p.y),Vector3(p.x,y-5,p.y),1,
		[player.get_rid(),ride.get_rid(),map.get_node("Sedan").get_rid(),map.get_node("Motorcycle").get_rid()])
	var h:=map.get_world_3d().direct_space_state.intersect_ray(q)
	return h.get("position",Vector3(0,y,0)).y


func _park_rides(map:Node3D,grass:Vector2,y:float)->void:
	map.get_node("Sedan").global_position=Vector3(grass.x+18,y+8,grass.y+17)
	map.get_node("Motorcycle").global_position=Vector3(grass.x+22,y+8,grass.y+17)

func _surface_at_actor(map:Node3D,pos:Vector3,player:CharacterBody3D,ride:CharacterBody3D)->Dictionary:
	var q:=PhysicsRayQueryParameters3D.create(pos+Vector3.UP*0.3,pos-Vector3.UP*1.4,1,
		[player.get_rid(),ride.get_rid(),map.get_node("Sedan").get_rid(),map.get_node("Motorcycle").get_rid()])
	q.hit_back_faces=false
	return map.get_world_3d().direct_space_state.intersect_ray(q)
