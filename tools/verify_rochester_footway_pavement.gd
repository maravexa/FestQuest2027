## Replays a pictured road obstruction in the real streamed scene, then tests
## a copy of that tile's generated walk and collision with exact road clearance.
## This test does not change the default city generator or player settings.
extends "res://tools/verify_festquest_rochester.gd"

const Clearance := preload("res://ff27/scripts/roads/rochester_footway_pavement_clearance.gd")
const TILE := Vector2i(-1,-3)
const STATE := Vector3(-193.57,150.127,-627.93)
const BLOCKED: Array[Vector2] = [Vector2(-195.6467,-622.5921),Vector2(-196.0883,-623.0408),
	Vector2(-196.5295,-623.4891),Vector2(-197.2643,-624.2357),Vector2(-196.7961,-627.9081)]
const RETAINED: Array[Vector2] = [Vector2(-199.0222,-626.0258),Vector2(-201.1964,-628.2629),
	Vector2(-203.6308,-630.7859),Vector2(-191.8183,-633.2719)]


func _exercise() -> void:
	_synthetic()
	if OS.get_environment("FQ_FOOTWAY_PAVEMENT_UNIT_ONLY")=="1":
		get_tree().quit(0 if _fail==0 else 1)
		return
	var tree:=get_tree()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	var cutoff:=Time.get_ticks_msec()+160000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>cutoff:
			_check("real menu loads Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var clock:=shell.get_node_or_null("DayNightCycle") as DayNightCycle
	if is_instance_valid(clock):
		clock.set_time_paused(true)
		clock.skip_to_phase(&"noon")
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	player.set_physics_process(false)
	player.global_position=STATE+Vector3.UP*2.0
	while not (map.ready_for_motion(STATE) and map._loaded.has(TILE)):
		if Time.get_ticks_msec()>cutoff:
			_check("State Street tile is ready",false)
			tree.quit(1)
			return
		await tree.process_frame
	var root:=map.get_node("RochesterTile_-1_-3")
	var pavement:=root.get_node("RochesterRoadDeck") as MeshInstance3D
	var walk:=root.get_node("RochesterNetworkSidewalk") as MeshInstance3D
	var curb:=root.get_node("RochesterNetworkCurb") as MeshInstance3D
	var bank:=root.get_node_or_null("RochesterGradeJoin") as MeshInstance3D
	var world:=map.get_world_3d().direct_space_state
	for i in 3:
		await tree.physics_frame
	var initial:=_count_top(world,BLOCKED,"RochesterNetworkSidewalkCollider")
	var keep_before:=_count_top(world,RETAINED,"RochesterNetworkSidewalkCollider")
	_check("five pictured same-grade road obstructions exist in shipped scene",initial==5)
	_check("four adjacent legitimate walk positions exist",keep_before==4)
	await _capture(map,"state-allens-before")
	var started:=Time.get_ticks_usec()
	var clear:=Clearance.new(pavement.mesh)
	var trimmed:=clear.clip_mesh(walk.mesh)
	var curb_trimmed:=clear.clip_mesh(curb.mesh)
	var bank_trimmed:=clear.clip_mesh(bank.mesh) if bank!=null else {"changed_faces":0}
	var cost:=Time.get_ticks_usec()-started
	_swap(root,walk,"RochesterNetworkSidewalkCollider",trimmed.mesh)
	_swap(root,curb,"RochesterNetworkCurbCollider",curb_trimmed.mesh)
	if bank_trimmed.changed_faces>0:
		_swap(root,bank,"RochesterGradeTransition",bank_trimmed.mesh)
	for i in 3:
		await tree.physics_frame
	var cleared:=_count_top(world,BLOCKED,"RochesterRoadCollider")
	var keep_after:=_count_top(world,RETAINED,"RochesterNetworkSidewalkCollider")
	await _capture(map,"state-allens-candidate")
	_check("all five formerly obstructed wheel samples now hit asphalt first",cleared==5)
	_check("all four legitimate sidewalk positions still hit walk first",keep_after==4)
	print("FQ_FOOTWAY_PAVEMENT ", JSON.stringify({"cleared_road_probes":cleared,
		"retained_walk_probes":keep_after,"walk_faces":trimmed.changed_faces,"curb_faces":curb_trimmed.changed_faces,
		"bank_faces":bank_trimmed.changed_faces,"tile_clipped_walk_m2":trimmed.removed_m2,"tile_compute_us":cost,"failures":_fail}))
	tree.quit(0 if _fail==0 else 1)


func _synthetic() -> void:
	var pavement:=_quad(0.0,0.0,2.0)
	var clear:=Clearance.new(pavement)
	var same_grade:=clear.clip_mesh(_quad(0.15,-1.0,3.0))
	_check("subtract projected pavement exactly on the same grade",
		is_equal_approx(float(same_grade.removed_m2),4.0) and same_grade.changed_faces==2)
	var overhead:=_quad(4.0,-1.0,3.0)
	_check("an unrelated overhead footway is preserved",clear.clip_mesh(overhead).mesh==overhead)
	var tunnel:=_quad(-4.0,-1.0,3.0)
	_check("an unrelated lower footway is preserved",clear.clip_mesh(tunnel).mesh==tunnel)
	var edge:=_quad(0.15,2.0,3.0)
	_check("mere sharing an exact edge does not trim either face",clear.clip_mesh(edge).mesh==edge)
	var slope:=_quad(-1.,0.,2.,1.)
	var band:=clear.clip_mesh(slope)
	_check("a grade-changing overlap removes only its same-grade band",
		absf(float(band.removed_m2)-1.68)<.0002)
	var crossing:=PackedVector3Array([Vector3(-1.,.15,1.),Vector3(3.,.15,1.)])
	var routes:=clear.clip_paths([crossing],Vector3.ZERO,.50)
	_check("a sidewalk path splits at the same road instead of routing across it",
		routes.size()==2 and absf(routes[0][-1].x+.30)<.001 and absf(routes[1][0].x-2.30)<.001)
	var elevated:=PackedVector3Array([Vector3(-1.,4.,1.),Vector3(3.,4.,1.)])
	_check("grade-separated path remains uninterrupted",clear.clip_paths([elevated],Vector3.ZERO,.50)==[elevated])


func _quad(y:float,left:float,right:float,end_y:float=INF)->ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if is_inf(end_y):
		end_y=y
	var a:=Vector3(left,y,0.)
	var b:=Vector3(left,y,2.)
	var c:=Vector3(right,end_y,2.)
	var d:=Vector3(right,end_y,0.)
	for v:Vector3 in [a,d,c,a,c,b]:
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(v.x,v.z))
		st.add_vertex(v)
	st.index()
	return st.commit()


func _swap(root:Node,vis:MeshInstance3D,name:String,mesh:ArrayMesh)->void:
	vis.mesh=mesh
	var collider:CollisionShape3D=root.get_node(name).get_child(0)
	var previous:=collider.shape as ConcavePolygonShape3D
	var shape:=mesh.create_trimesh_shape()
	shape.backface_collision=previous.backface_collision
	collider.shape=shape


func _count_top(world:PhysicsDirectSpaceState3D,points:Array[Vector2],label:String)->int:
	var count:=0
	for p:Vector2 in points:
		var ray:=PhysicsRayQueryParameters3D.create(Vector3(p.x,151.4,p.y),Vector3(p.x,149.2,p.y))
		var hit:=world.intersect_ray(ray)
		count+=int(not hit.is_empty() and str(hit.collider.name)==label)
	return count


func _capture(map:Node3D,label:String)->void:
	if DisplayServer.get_name()=="headless":
		return
	var old:=get_viewport().get_camera_3d()
	var camera:=Camera3D.new()
	map.add_child(camera)
	camera.global_position=STATE+Vector3(7.,12.,-7.)
	camera.look_at(STATE,Vector3.UP)
	camera.fov=62.
	camera.make_current()
	for i in 6:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join(label+".png"))
	old.make_current()
	camera.queue_free()
