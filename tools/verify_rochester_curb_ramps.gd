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
		var street:Dictionary=map._west_main_streetscape
		var layouts:Array=street.crossing_layouts
		await _crossing_contract(map,layouts,street.crossings,[pilot],"West Main/Fitzhugh")
		if not layouts.is_empty():
			await _capture_crossing(map,layouts[0],"west-main-crosswalk-fit.png")
		var lighting:=map.get_node_or_null("RoadLightingPilot")
		if is_instance_valid(lighting):
			var fixture_deadline:=Time.get_ticks_msec()+55000
			while not lighting._city_ready and Time.get_ticks_msec()<fixture_deadline:
				await tree.process_frame
			_check("full City streetlight inventory mounted before measuring pad clearance",lighting._city_ready)
			var pads:Array=map._west_main_streetscape.tactile
			var nearest:=INF
			var pole_count:=0
			lighting._refresh(MapContext.instance.player.global_position)
			for id:int in lighting._fitted_lamp_bases:
				var f:Dictionary=lighting._fixtures[id]
				var base:Vector3=lighting._fitted_lamp_bases[id]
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
			var net:Node=map._signal_network
			var site_id:=str(selected.plan.id).trim_prefix("mc_")
			var pads:Array[MeshInstance3D]=[]
			for pos:Vector2i in map._loaded:
				var warning:MeshInstance3D=map._loaded[pos].get_node_or_null("RochesterDetectableWarnings")
				if is_instance_valid(warning):
					pads.append(warning)
			await _crossing_contract(map,selected.plan.crossings,selected.faces,pads,"streamed signal site")
			net.refresh(selected.center)
			var active:Dictionary=net.controllers.get(site_id,{})
			var heads:Node3D=active.visual.get_node_or_null("PedestrianSignalHeads") if active.has("visual") else null
			var facets:=_tactile_facets(pads)
			var min_clear:=INF
			if heads!=null:
				for info:Dictionary in heads.get_meta("head_aims",[]):
					min_clear=minf(min_clear,_distance_to_tactile(info.base,facets))
			_check("network WALK signal posts stay off the warning plates (nearest %.2f m)"%min_clear,
				heads!=null and is_finite(min_clear) and min_clear>0.22)
			var mast_clear:=INF
			if active.has("visual") and is_instance_valid(active.visual):
				for info:Dictionary in active.visual.get_meta("heads",[]):
					mast_clear=minf(mast_clear,_distance_to_tactile(info.pole,facets))
			_check("network vehicle signal flanges clear the real warning plates (nearest center %.2f m)"%mast_clear,
				is_finite(mast_clear) and mast_clear>=0.34)
			await _capture_crossing(map,selected.plan.crossings[0],"network-crosswalk-fit.png")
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


func _crossing_contract(map:Node3D,layouts:Array,faces:PackedVector3Array,pads:Array,label:String)->void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var facets:=_tactile_facets(pads)
	var entries_ok:=0
	var samples:=0
	var supported:=0
	var worst_delta:=0.0
	for crossing:Dictionary in layouts:
		for pair:Array in [[crossing.a,crossing.b,crossing.out_a],[crossing.b,crossing.a,crossing.out_b]]:
			var direction:Vector3=pair[0]-pair[1]
			var outward:=Vector3(direction.x,0,direction.z).normalized()
			var tangent:Vector2=pair[2]
			var entry:Vector3=pair[0]+outward*0.60
			var near:=true
			for shift:float in [-0.53,0.0,0.53]:
				near=near and _distance_to_tactile(entry+Vector3(tangent.x*shift,0.0,tangent.y*shift),facets)<0.11
			if near:
				entries_ok+=1
			else:
				print("FQ_TACTILE misaligned crossing=",crossing.source_id," endpoint=",pair[0])
		var ids:Vector2i=crossing.paint_face_range
		for i in range(ids.x,ids.y,15):
			var point:Vector3=(faces[i]+faces[i+1]+faces[i+2])/3.0
			var ray:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*0.28,point-Vector3.UP*0.16,1)
			var hit:=map.get_world_3d().direct_space_state.intersect_ray(ray)
			samples+=1
			if not hit.is_empty():
				var vertical:=point.y-float(hit.position.y)
				worst_delta=maxf(worst_delta,absf(vertical))
				if hit.collider.is_in_group("rochester_road_surface") and vertical>=-.002 and vertical<.035:
					supported+=1
	_check("%s: %d/%d orange ramp mouths align with zebra center/edges"%
		[label,entries_ok,layouts.size()*2],layouts.size()>=3 and entries_ok==layouts.size()*2)
	_check("%s: %d/%d zebra probes stay on real pavement (largest offset %.1f mm)"%
		[label,supported,samples,worst_delta*1000.0],samples>=30 and supported==samples)


func _tactile_facets(pads:Array)->Array[PackedVector3Array]:
	var facets:Array[PackedVector3Array]=[]
	for mesh:MeshInstance3D in pads:
		var arrays:=mesh.mesh.surface_get_arrays(0)
		var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var indices:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
		for i in range(0,indices.size(),3):
			facets.append(PackedVector3Array([
				mesh.to_global(vertices[indices[i]]),mesh.to_global(vertices[indices[i+1]]),mesh.to_global(vertices[indices[i+2]])]))
	return facets


func _distance_to_tactile(p:Vector3,facets:Array[PackedVector3Array])->float:
	var best:=INF
	for facet:PackedVector3Array in facets:
		best=minf(best,Walk._pad_distance(Vector2(p.x,p.z),facet))
	return best


func _capture_crossing(map:Node3D,crossing:Dictionary,label:String)->void:
	if DisplayServer.get_name()=="headless":
		return
	var a:Vector3=crossing.a
	var b:Vector3=crossing.b
	var across:=(a-b).normalized()
	var outward:Vector2=crossing.out_a
	var look:=(a+b)*0.5
	var camera:=Camera3D.new()
	camera.fov=48.0
	map.add_child(camera)
	camera.global_position=look+across*5.6+Vector3(outward.x*5.5,8.0,outward.y*5.5)
	camera.look_at(look)
	camera.make_current()
	var clock:=get_tree().current_scene.get_node_or_null("Environment/DayNightCycle")
	if clock!=null:
		clock.skip_to_phase(&"noon")
	for i in 56:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/"+label)
	camera.queue_free()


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
