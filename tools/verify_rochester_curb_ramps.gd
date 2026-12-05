extends "res://tools/verify_festquest_rochester.gd"

const Ramps := preload("res://ff27/scripts/roads/rochester_curb_ramps.gd")
const Walk := preload("res://ff27/scripts/roads/rochester_streetscape.gd")

func _exercise()->void:
	var tree:=get_tree()
	var start:=Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router:=tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning or tree.current_scene.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()-start>180000:
			_check("production startup",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:Node3D=MapContext.instance.player
	player.set_physics_process(false)
	var pilot:=_first_mesh(map,"RochesterWestMainDetectableWarnings")
	_check("default West Main Fitzhugh pilot mounts one render-only orange pad mesh",is_instance_valid(pilot))
	if is_instance_valid(pilot):
		await _surface_contract(map,pilot)
		var lighting:=map.get_node_or_null("RoadLightingPilot")
		if is_instance_valid(lighting):
			var fixture_deadline:=Time.get_ticks_msec()+25000
			while not lighting._city_ready and Time.get_ticks_msec()<fixture_deadline:
				await tree.process_frame
			_check("full City streetlight inventory mounted before measuring pad clearance",lighting._city_ready)
			var pads:Array=map._west_main_streetscape.tactile
			var nearest:=INF
			var pole_count:=0
			for f:Dictionary in lighting._fixtures:
				var base:Vector3=f.base
				var p:=Vector2(base.x,base.z)
				if p.distance_to(Vector2(-95.8,-274.5))>30.0:
					continue
				pole_count+=1
				for row:Dictionary in pads:
					var clearance:=Walk._pad_distance(p,row.quad)
					nearest=minf(nearest,clearance)
					if clearance<.34:
						print("FQ_TACTILE pole_overlap city_id=",f.get("city_id","none")," source=",f.get("provenance","authored")," point=",p)
			_check("all %d mounted downtown poles clear the tactile pads (nearest %.2f m)" % [pole_count,nearest],pole_count>=2 and nearest>=.34)
		var assembly:=pilot.get_parent().get_node_or_null("WestMainTrafficSignals")
		var mast_positions:Dictionary={}
		var mast_clearance:=INF
		if is_instance_valid(assembly):
			var heads:Array=assembly.get_meta("heads",[])
			for head:Dictionary in heads:
				var stem:Vector3=head.pole
				var point:=Vector2(stem.x,stem.z)
				mast_positions[point]=true
				for pad:Dictionary in map._west_main_streetscape.tactile:
					mast_clearance=minf(mast_clearance,Walk._pad_distance(point,pad.quad))
		_check("all %d modeled signal masts clear the tactile pads (nearest %.2f m)" % [mast_positions.size(),mast_clearance],
			mast_positions.size()==4 and mast_clearance>=.36)
		await _capture(map,pilot,"west-main-tactile.png")
	var selected:Dictionary={}
	for entry:Dictionary in map._signal_network.sites.values():
		if entry.plan.crossings.size()==4 and entry.center.distance_to(player.global_position)>350.0:
			selected=entry
			break
	_check("production signal inventory contains a second four-crosswalk site",not selected.is_empty())
	if not selected.is_empty():
		player.global_position=selected.center+Vector3.UP*1.2
		var tile:Vector2i=map._tile_for(Vector2(selected.center.x,selected.center.z))
		for i in 5000:
			if map._loaded.has(tile):
				break
			await tree.process_frame
		var network:=_first_mesh(map,"RochesterDetectableWarnings",tile)
		_check("streamed signal crossing has a tactile mesh on the owning approach tile",is_instance_valid(network))
		if is_instance_valid(network):
			await _surface_contract(map,network)
			await _capture(map,network,"network-tactile.png")
	print("FQ_TACTILE complete problems=",_fail)
	tree.quit(0 if _fail==0 else 1)


func _first_mesh(map:Node3D,node_name:String,tile:=Vector2i(999,999))->MeshInstance3D:
	for key:Vector2i in map._loaded:
		if tile!=Vector2i(999,999) and (key-tile).abs().length_squared()>2:
			continue
		var mesh:Node=map._loaded[key].get_node_or_null(node_name)
		if is_instance_valid(mesh):
			return mesh as MeshInstance3D
	return null


func _surface_contract(map:Node3D,mesh:MeshInstance3D)->void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var arrays:=mesh.mesh.surface_get_arrays(0)
	var positions:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var indices:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var tries:=0
	var valid:=0
	var worst_abs_mm:=0.0
	# A ray from the centroid of every pad triangle must land on its own
	# concrete. Terrain clipping, a floating plate, missing body or a duplicate
	# asphalt collision layer would all fail this.
	for i in range(0,indices.size(),3):
		var p:=mesh.to_global((positions[indices[i]]+positions[indices[i+1]]+positions[indices[i+2]])/3.0)
		var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.42,p-Vector3.UP*.3,1)
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
		tries+=1
		if hit.is_empty():
			continue
		var offset_mm:=absf(p.y-(hit.position as Vector3).y)*1000.0
		worst_abs_mm=maxf(worst_abs_mm,offset_mm)
		if hit.collider.is_in_group("rochester_sidewalk_surface") and offset_mm<=12.0:
			valid+=1
	_check("%s: %d/%d tactile triangles sit on real sidewalk collision (worst %.1f mm)" % [mesh.name,valid,tries,worst_abs_mm],tries>=16 and valid==tries)
	_check("no raised plate collider; UV is in real metres and plate material is shared",mesh.get_child_count()==0
		and uv.size()==positions.size() and mesh.material_override.shader==Ramps.TEXTURE)


func _capture(map:Node3D,mesh:MeshInstance3D,label:String)->void:
	if DisplayServer.get_name()=="headless":
		return
	var arrays:=mesh.mesh.surface_get_arrays(0)
	var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var indices:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	var coords:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var at:=mesh.to_global((vertices[indices[0]]+vertices[indices[1]]+vertices[indices[2]])/3.0)
	var a:=vertices[indices[0]]
	var b:=vertices[indices[1]]
	var c:=vertices[indices[2]]
	# Walkward tangent from the tactile pad UV instead of hard-coding geodetic heading.
	var backwards:=b-a if coords[indices[1]].x>=coords[indices[0]].x else a-b
	if absf(coords[indices[1]].x-coords[indices[0]].x)<.05:
		backwards=c-a if coords[indices[2]].x>=coords[indices[0]].x else a-c
	backwards.y=0.0
	backwards=backwards.normalized()
	var sideways:=Vector3(-backwards.z,0,backwards.x)
	var camera:=Camera3D.new()
	camera.fov=52
	map.add_child(camera)
	camera.global_position=at+backwards*2.4+sideways*2.8+Vector3.UP*3.0
	camera.look_at(at-backwards*1.15)
	camera.make_current()
	var clock:=get_tree().current_scene.get_node_or_null("Environment/DayNightCycle")
	if clock!=null:
		clock.skip_to_phase(&"noon")
	for i in 55:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/"+label)
	camera.queue_free()
