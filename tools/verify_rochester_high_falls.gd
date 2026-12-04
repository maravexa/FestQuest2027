## Boots the actual game and exercises its production landmark, physics and FX.
extends "res://tools/verify_festquest_rochester.gd"

const Falls = preload("res://ff27/scripts/rochester/rochester_high_falls.gd")
const LegacyLook = preload("res://tools/rochester_high_falls_legacy_look.gdshader")
const OldGrain = preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const LANDMARK_TILES := [Vector2i(-2,-4),Vector2i(-1,-4),Vector2i(-1,-5),Vector2i(0,-4)]


func _exercise()->void:
	var tree:=get_tree()
	var native:=DisplayServer.get_name()!="headless"
	if not native:
		Engine.physics_ticks_per_second=120
		Engine.time_scale=3.0
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var current:=tree.current_scene
	var router:=current.get_node("MapRouter") as MapRouter
	var controller:=current.get_node("OverworldController")
	var start:=Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		if Time.get_ticks_msec()-start>70_000:
			_check("normal Overworld boots with landmark",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var avatar:CharacterBody3D=MapContext.instance.player
	var center:=Falls.bridge_at(0.5)
	avatar.global_position=center+Vector3.UP*1.1
	await _await_tiles(map)
	if not _all_tiles(map):
		_check("all landmark tiles loaded",false)
		tree.quit(1)
		return
	_validate_visual_and_fx(map)
	await _validate_shading_quality(map)
	_validate_source(map)
	_verify_flow_in_front(map)
	_validate_deck(map,avatar)
	if native:
		if OS.get_environment("FQ_HIGH_FALLS_AB")=="1":
			await _material_proof(current,map,avatar)
		else:
			await _captures(current,map,avatar)
	else:
		await _walk(map,avatar)
	tree.quit(0 if _fail==0 else 1)


func _all_tiles(map:Node3D)->bool:
	for tile:Vector2i in LANDMARK_TILES:
		if not map._loaded.has(tile):
			return false
	return true


func _await_tiles(map:Node3D)->void:
	for i in 1200:
		await get_tree().physics_frame
		if i>=8 and _all_tiles(map):
			return


func _validate_visual_and_fx(map:Node3D)->void:
	var curtains:=0
	var shared_water:=0
	var spray_count:=0
	var particles:=0
	var spans:=0
	for tile:Vector2i in LANDMARK_TILES:
		var root:Node3D=map._loaded[tile]
		var runs:=root.get_node_or_null("RochesterHighFallsCurtain") as MeshInstance3D
		var body:=root.get_node_or_null("RochesterHighFallsWaterBody") as MeshInstance3D
		var truss:=root.get_node_or_null("RochesterPontDeRennesTruss") as MeshInstance3D
		var mist:=root.get_node_or_null("RochesterGeneseeVampiratesFoam")
		if runs!=null and runs.mesh!=null and runs.get_meta("water_span_m")==Vector2(Falls.LOWER,Falls.UPPER):
			curtains+=1
		if body!=null and body.material_override==WaterSurface.material():
			shared_water+=1
		if truss!=null and truss.mesh!=null and truss.get_meta("span_count",0)==6:
			spans+=1
		if mist!=null:
			for child:Node in mist.get_children():
				if child is CPUParticles3D and child.material_override.albedo_texture==OceanFog.soft_circle_texture():
					spray_count+=1
					particles+=child.amount
	_check("curtain covers both tiles, with shared water underneath and a bounded cascade height",curtains==2 and shared_water==2 and absf(Falls.UPPER-Falls.LOWER-28.70)<0.01)
	_check("uses the existing Vampirates foam sprite on four emitters (152 maximum particles)",spray_count==4 and particles==152)
	_check("six-span truss across all three deck tiles",spans==3)


func _validate_shading_quality(map:Node3D)->void:
	var prior:=VideoSettings.water_quality()
	var tile:Node3D=map._loaded[Vector2i(-1,-4)]
	var sheet:=tile.get_node("RochesterHighFallsCurtain") as MeshInstance3D
	var rock:=tile.get_node("RochesterHighFallsBedrock") as MeshInstance3D
	var body:=tile.get_node("RochesterHighFallsWaterBody") as MeshInstance3D
	var slate:ShaderMaterial=rock.material_override
	var flow:ShaderMaterial=sheet.material_override
	_check("both 1K cliff colors and tangent normal are actual imported PBR assets",
		slate.get_shader_parameter("slate_scan").resource_path==Falls.SHALE_SCAN
		and slate.get_shader_parameter("mineral_scan").resource_path==Falls.MINERAL_SCAN
		and slate.get_shader_parameter("slate_normal").resource_path==Falls.SHALE_NORMAL)
	var tiers:=0
	for quality in 3:
		VideoSettings.set_value(&"water_quality",quality)
		var timeout_at:=Time.get_ticks_msec()+3500
		while Time.get_ticks_msec()<timeout_at:
			await get_tree().process_frame
			if flow.get_shader_parameter("detail_tier")==quality and slate.get_shader_parameter("detail_tier")==quality and body.visible==(quality>0):
				tiers+=1
				break
	VideoSettings.set_value(&"water_quality",prior)
	map._high_falls.refresh_quality()
	_check("all three existing Water Quality settings select real material branches; Low drops the underlay (%d/3)"%tiers,tiers==3)


func _validate_source(map:Node3D)->void:
	var raw:=FileAccess.get_file_as_bytes(map.GIS_PATH).decompress_dynamic(map.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var pack:Dictionary=JSON.parse_string(raw)
	var scoped:=0
	var leftover:=0
	var kept:=0
	var model:=Falls.new()
	for rows:Array in pack.roads.values():
		for row:Array in rows:
			scoped+=int(model.replaces_road(row))
	for rows:Array in map._roads.values():
		for row:Array in rows:
			if model.replaces_road(row):
				leftover+=1
			elif str(row[7])=="Platt Street":
				kept+=1
	_check("all seven drive fragments that cross the footbridge are suppressed; other Platt Street roads remain",
		scoped==7 and leftover==0 and kept>5)


func _verify_flow_in_front(map:Node3D)->void:
	var clear:=0
	var comparable:=0
	var rock_in_front:=0
	for x:float in [-44.0,-31.0,-18.0,13.0,27.0,33.0]:
		var id:=Vector2i(-1 if x<0.0 else 0,-4)
		var tile:Node3D=map._loaded[id]
		var cliff:=tile.get_node("RochesterHighFallsBedrock") as MeshInstance3D
		var curtain:=tile.get_node("RochesterHighFallsCurtain") as MeshInstance3D
		var lip:=Falls.lip_z_at(x)
		for y:float in [130.0,136.0,141.0]:
			var a:=Vector3(x,y,lip-19.0)
			var b:=Vector3(x,y,lip+8.0)
			var water:=_first_on_mesh(curtain,a,b)
			var rock:=_first_on_mesh(cliff,a,b)
			comparable+=int(is_finite(rock))
			clear+=int(is_finite(water) and water<rock)
			rock_in_front+=int(is_finite(rock) and rock<=water)
	_check("all 18 main curtain probes reach water without occlusion (%d/18)"%clear,clear==18)
	_check("sampled bedrock does not poke through the waterfall (%d overlaps tested)"%comparable,
		comparable>=6 and rock_in_front==0)
	var dry:=0
	for x:float in [-197.0,-115.0,-75.0,-54.0,41.0,55.0]:
		var id:=Vector2i(-1 if x<0.0 else 0,-4)
		var tile:Node3D=map._loaded[id]
		var curtain:=tile.get_node("RochesterHighFallsCurtain") as MeshInstance3D
		var lip:=Falls.lip_z_at(x)
		var a:=Vector3(x,135.0,lip-19.0)
		var b:=Vector3(x,135.0,lip+8.0)
		dry+=int(not is_finite(_first_on_mesh(curtain,a,b)))
	_check("defined dry banks have no translucent sheet (%d/6)"%dry,dry==6)


func _first_on_mesh(instance:MeshInstance3D,a:Vector3,b:Vector3)->float:
	var arrays:=instance.mesh.surface_get_arrays(0)
	var pos:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var idx:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	var best:=INF
	for i in range(0,idx.size(),3):
		var hit:Variant=Geometry3D.segment_intersects_triangle(a,b,instance.to_global(pos[idx[i]]),
			instance.to_global(pos[idx[i+1]]),instance.to_global(pos[idx[i+2]]))
		if hit!=null:
			best=minf(best,a.distance_to(hit))
	return best


func _validate_deck(map:Node3D,avatar:CharacterBody3D)->void:
	var deck_hits:=0
	var pier_hits:=0
	var dry_path:=Falls.WEST.distance_to(Falls.EAST)-Falls.HEAD_M-Falls.TAIL_M
	for i in range(1,42):
		var p:=Falls.bridge_at(float(i)/42.0)
		var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*0.43,p-Vector3.UP*0.31,1,[avatar.get_rid()])
		q.hit_back_faces=false
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider.is_in_group("rochester_pont_de_rennes") and absf(hit.position.y-p.y)<0.025:
			deck_hits+=1
	for i in range(1,Falls.SPANS):
		var d:=lerpf(Falls.HEAD_M,Falls.HEAD_M+dry_path,float(i)/Falls.SPANS)
		var p:=Falls.bridge_at(d/Falls.WEST.distance_to(Falls.EAST))
		var q:=PhysicsRayQueryParameters3D.create(p-Vector3.UP*2.0,p-Vector3.UP*6.0,1,[avatar.get_rid()])
		q.hit_back_faces=false
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider.is_in_group("rochester_pont_de_rennes"):
			pier_hits+=1
	_check("actual walking surface stays contiguous over all tile and grade boundaries (%d/41)"%deck_hits,deck_hits==41)
	_check("the five physical pier tops support the six metal spans (%d/5)"%pier_hits,pier_hits==5)


func _walk(map:Node3D,avatar:CharacterBody3D)->void:
	var along:=Falls.WEST.direction_to(Falls.EAST)
	var side:=Vector2(-along.y,along.x)
	# Start on the imported street before the west deck tie, pass the car
	# bollards and continue onto the original road past the east deck tie.
	var arrival:=Falls.WEST-along*4.0
	avatar.global_position=Vector3(arrival.x,map._deck_height(arrival,0.0,"Platt Street")+0.8,arrival.y)
	avatar.velocity=Vector3.ZERO
	for i in 16:
		await get_tree().physics_frame
	avatar.camera_gimbal.global_rotation.y=atan2(-along.x,-along.y)
	Input.action_press("move_forward")
	var ticks:=0
	var grounded:=0
	var side_max:=0.0
	var distance:=-4.0
	var len:=Falls.WEST.distance_to(Falls.EAST)
	while ticks<20_000 and distance<len+3.0:
		await get_tree().physics_frame
		var xy:=Vector2(avatar.global_position.x,avatar.global_position.z)-Falls.WEST
		distance=xy.dot(along)
		side_max=maxf(side_max,absf(xy.dot(side)))
		grounded+=int(avatar.is_on_floor())
		ticks+=1
		if side_max>4.0 or avatar.global_position.y<143.0:
			break
	Input.action_release("move_forward")
	_check("real avatar walks Browns Race to Cataract Street (%.1f/%.1fm, %d/%d grounded, %.2fm sideways)"%
		[distance,len,grounded,ticks,side_max],ticks>0 and distance>=len+3.0 and grounded>=ticks*0.97 and side_max<1.0)


func _captures(current:Node,map:Node3D,avatar:CharacterBody3D)->void:
	var scratch:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var clock:=current.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	avatar.hide()
	avatar.set_physics_process(false)
	var camera:=Camera3D.new()
	camera.fov=62
	map.add_child(camera)
	var eye:=Falls.bridge_at(0.45)+Vector3.UP*2.45
	var shots:=[
		["high-falls-lookout",eye,Vector3(-38,137,-927)],
		["high-falls-gorge",Vector3(-163,178,-1275),Vector3(-111,137,-1036)],
		["high-falls-bank",Vector3(-16,128,-1007),Vector3(-55,137,-916)],
		["high-falls-truss-side",Vector3(-31,136,-1046),Vector3(-218,142,-1077)],
	]
	var images:Array[String]=[]
	var wanted:=OS.get_environment("FQ_HIGH_FALLS_VIEWS").split(",",false)
	for s:Array in shots:
		if not wanted.is_empty() and not wanted.has(str(s[0])):
			continue
		camera.global_position=s[1]
		camera.look_at(s[2])
		camera.make_current()
		for i in 70:
			await RenderingServer.frame_post_draw
			if i>18 and map._queue.is_empty():
				break
		var path:=scratch+"/"+str(s[0])+".png"
		var good:=get_viewport().get_texture().get_image().save_png(path)==OK
		if good:
			images.append(path)
		_check("native capture "+str(s[0]),good)
	_check("at least one requested native High Falls view rendered",not images.is_empty())
	var result:=FileAccess.open(scratch+"/result.json",FileAccess.WRITE)
	result.store_string(JSON.stringify({"images":images,"failures":_fail,"resolution":str(get_viewport().get_visible_rect().size)},"  "))
	result.close()


func _material_proof(current:Node,map:Node3D,avatar:CharacterBody3D)->void:
	var scratch:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var clock:=current.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	avatar.hide()
	avatar.set_physics_process(false)
	var camera:=Camera3D.new()
	camera.fov=58
	map.add_child(camera)
	camera.global_position=Vector3(-18,133,-995)
	camera.look_at(Vector3(-10,136,-922))
	camera.make_current()
	var sites:Array[Dictionary]=[]
	for id:Vector2i in [Vector2i(-1,-4),Vector2i(0,-4)]:
		var node:Node3D=map._loaded[id]
		var body:=node.get_node("RochesterHighFallsWaterBody") as MeshInstance3D
		var curtain:=node.get_node("RochesterHighFallsCurtain") as MeshInstance3D
		var rock:=node.get_node("RochesterHighFallsBedrock") as MeshInstance3D
		sites.append({"water":curtain,"body":body,"rock":rock,"water_material":curtain.material_override,
			"body_material":body.material_override,"rock_material":rock.material_override})
	var old_water:=ShaderMaterial.new()
	old_water.shader=LegacyLook
	var old_body:=ShaderMaterial.new()
	old_body.shader=LegacyLook
	old_body.set_shader_parameter("body",true)
	var old_rock:=StandardMaterial3D.new()
	old_rock.vertex_color_use_as_albedo=true
	old_rock.albedo_texture=OldGrain
	old_rock.uv1_triplanar=true
	old_rock.uv1_world_triplanar=true
	old_rock.uv1_scale=Vector3(0.36,0.36,0.36)
	old_rock.roughness=0.95
	var images:Array[String]=[]
	var profiles:Array[Dictionary]=[]
	var labels:Array[String]=["legacy","low","mid","high"]
	for mode in 4:
		var selected_tier:=maxi(0,mode-1) if mode>0 else 1
		VideoSettings.set_value(&"water_quality",selected_tier)
		map._high_falls.refresh_quality()
		for site:Dictionary in sites:
			site.water.material_override=old_water if mode==0 else site.water_material
			site.body.material_override=old_body if mode==0 else site.body_material
			site.rock.material_override=old_rock if mode==0 else site.rock_material
			site.water_material.set_shader_parameter("proof_time",14.75)
		for warm in 32:
			await RenderingServer.frame_post_draw
		var intervals:Array[float]=[]
		var before:=Time.get_ticks_usec()
		for frame in 65:
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			intervals.append((now-before)*0.001)
			before=now
		intervals.sort()
		var frame:=get_viewport().get_texture().get_image()
		var path:=scratch+"/high-falls-material-"+labels[mode]+".png"
		var saved:=frame.save_png(path)==OK
		_check("matched High Falls material "+labels[mode],saved)
		if saved:
			images.append(path)
		var levels:=_sample_falls_luma(frame,camera)
		profiles.append({"name":labels[mode],"whole_frame_present_p50_ms":intervals[32],
			"whole_frame_present_p95_ms":intervals[61],"image_probes":levels})
		if mode==3:
			for site:Dictionary in sites:
				site.water_material.set_shader_parameter("proof_time",15.30)
			for settle in 8:
				await RenderingServer.frame_post_draw
			var motion:=_projected_fall_motion(frame,get_viewport().get_texture().get_image(),camera)
			profiles[-1]["motion_fraction_over_4_of_255"]=motion
			_check("flow advects through the same fixed water geometry (%.1f%% of probes changed)"%(motion*100.0),motion>=0.05)
	# Photograph independent final overlook with actual High water quality.
	for site:Dictionary in sites:
		site.water_material.set_shader_parameter("proof_time",-1.0)
	camera.global_position=Falls.bridge_at(0.45)+Vector3.UP*2.45
	camera.look_at(Vector3(-38,137,-927))
	camera.make_current()
	for i in 36:
		await RenderingServer.frame_post_draw
	var look:=scratch+"/high-falls-material-lookout.png"
	var look_ok:=get_viewport().get_texture().get_image().save_png(look)==OK
	if look_ok:
		images.append(look)
	_check("upgraded waterfall still reads from Pont de Rennes",look_ok)
	var result:=FileAccess.open(scratch+"/result.json",FileAccess.WRITE)
	result.store_string(JSON.stringify({"images":images,"failures":_fail,
		"resolution":str(get_viewport().get_visible_rect().size),"profiles":profiles},"  "))
	result.close()


func _sample_falls_luma(frame:Image,camera:Camera3D)->Dictionary:
	var levels:Array[float]=[]
	for x in range(-43,33,2):
		for step in range(2,19):
			var pos:=Falls._water_point(x,step/20.0,0.11)
			if camera.is_position_behind(pos):
				continue
			var pixel:=Vector2i(camera.unproject_position(pos))
			if pixel.x<0 or pixel.x>=frame.get_width() or pixel.y<0 or pixel.y>=frame.get_height():
				continue
			levels.append(frame.get_pixel(pixel.x,pixel.y).get_luminance())
	if levels.is_empty():
		return {}
	levels.sort()
	var bright:=0
	for l in levels:
		bright+=int(l>0.80)
	return {"samples":levels.size(),"p10":levels[floori(levels.size()*0.10)],"median":levels[levels.size()/2],
		"p90":levels[floori(levels.size()*0.90)],"fraction_over_80pct":float(bright)/levels.size()}


func _projected_fall_motion(a:Image,b:Image,camera:Camera3D)->float:
	var valid:=0
	var changed:=0
	for x in range(-39,30,2):
		for y in range(4,16):
			var pos:=Falls._water_point(x,y/20.0,0.11)
			if camera.is_position_behind(pos):
				continue
			var pixel:=Vector2i(camera.unproject_position(pos))
			if pixel.x<0 or pixel.x>=a.get_width() or pixel.y<0 or pixel.y>=a.get_height():
				continue
			valid+=1
			var before:=a.get_pixel(pixel.x,pixel.y).get_luminance()
			var after:=b.get_pixel(pixel.x,pixel.y).get_luminance()
			changed+=int(absf(before-after)>4.0/255.0)
	return float(changed)/maxf(1,valid)
