## Production-scene geometry gate plus optional isolated native evidence.
extends "res://tools/verify_festquest_rochester.gd"

const ARCH_A := Vector2(207.81,-187.01)
const ARCH_B := Vector2(340.9,-192.22)
const WEST_TIE := Vector2(195.60,-186.72)
const EAST_TIE := Vector2(364.61,-193.46)

func _exercise() -> void:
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
	var controller:=shell.get_node("OverworldController")
	var started:=Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		if Time.get_ticks_msec()-started>75_000:
			_check("production Rochester scene boots",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var mid:=ARCH_A.lerp(ARCH_B,0.5)
	player.hide()
	player.set_physics_process(false)
	player.global_position=Vector3(mid.x,162.0,mid.y)
	while not _tile_set_ready(map):
		if Time.get_ticks_msec()-started>90_000:
			_check("both real shoreline tiles stream in",false)
			tree.quit(1)
			return
		await tree.physics_frame
	# Let the static collision server publish both tiles.
	await tree.physics_frame
	await tree.physics_frame
	var west:Node3D=map._loaded[Vector2i(0,-1)]
	var east:Node3D=map._loaded[Vector2i(1,-1)]
	var span:=east.get_node_or_null("RochesterPilotErieAqueduct") as MeshInstance3D
	var approach_w:=west.get_node_or_null("RochesterAqueductApproachWest") as MeshInstance3D
	var approach_e:=east.get_node_or_null("RochesterAqueductApproachEast") as MeshInstance3D
	var span_tri:=_triangles(span)
	var west_tri:=_triangles(approach_w)
	var east_tri:=_triangles(approach_e)
	_check("seven-arch body is a closed, consistently wound mesh",_watertight(span_tri) and span.get_meta("span_count",0)==7)
	_check("both terrain-seated approaches are independently closed",_watertight(west_tri) and _watertight(east_tri))
	var along:=ARCH_A.direction_to(ARCH_B)
	var side:=Vector2(-along.y,along.x)
	var top_hits:=0
	var soffit_hits:=0
	var asphalt_hits:=0
	for arch in 7:
		var p:=ARCH_A.lerp(ARCH_B,(float(arch)+0.5)/7.0)
		for offset:float in [-5.15,5.15]:
			var cap:=_face_height(span_tri,p+side*offset,true)
			if is_finite(cap) and cap>159.7 and cap<160.5:
				top_hits+=1
		var ceiling:=_face_height(span_tri,p,false)
		if is_finite(ceiling) and absf(ceiling-155.5)<0.025:
			soffit_hits+=1
		var q:=PhysicsRayQueryParameters3D.create(Vector3(p.x,164,p.y),Vector3(p.x,159,p.y),1,[player.get_rid()])
		q.hit_back_faces=false
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
		var stone:=_face_height(span_tri,p,true)
		if not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface") and hit.position.y-stone>0.06 and hit.position.y-stone<0.32:
			asphalt_hits+=1
	_check("all seven stone caps are visible from above on both shoulders (%d/14)"%top_hits,top_hits==14)
	_check("all seven arches retain their exact inward-facing soffits (%d/7)"%soffit_hits,soffit_hits==7)
	_check("road alone receives physics rays and remains above its stone cap (%d/7)"%asphalt_hits,asphalt_hits==7)
	var matches:=0
	for bridge_end in 2:
		var p:=ARCH_A if bridge_end==0 else ARCH_B
		var approach:=west_tri if bridge_end==0 else east_tri
		var outside:Vector2=(WEST_TIE if bridge_end==0 else EAST_TIE)-p
		for offset:float in [-5.15,5.15]:
			var near:=p+side*offset
			var landed:=_face_height(approach,near+outside.normalized()*0.055,true)
			var on_span:=_face_height(span_tri,near+along*(0.055 if bridge_end==0 else -0.055),true)
			if is_finite(landed) and is_finite(on_span) and absf(landed-on_span)<0.025:
				matches+=1
	_check("the two approach caps meet their bridge shoulders without a change in level (%d/4)"%matches,matches==4)
	var piers:=east.get_node_or_null("RochesterPilotMasonryPiers")
	var seated:=0
	var unchanged:=0
	if piers!=null:
		for child:Node in piers.get_children():
			if child is MeshInstance3D and child.mesh is BoxMesh:
				var p:=Vector2(child.global_position.x,child.global_position.z)
				var top:float=child.global_position.y+child.mesh.size.y*0.5
				var before:=_face_height(span_tri,p-along*1.20,false)
				var after:=_face_height(span_tri,p+along*1.20,false)
				if is_finite(before) and is_finite(after) and top>maxf(before,after)+0.025:
					seated+=1
			elif child is CollisionShape3D and child.shape is BoxShape3D:
				if is_equal_approx(child.shape.size.y,8.0) and is_equal_approx(child.global_position.y,145.0):
					unchanged+=1
	_check("all six visible piers seat into masonry with original collision boxes (%d/6, %d/6)"%[seated,unchanged],
		seated==6 and unchanged==6)
	if DisplayServer.get_name()!="headless":
		await _capture_views(shell,map)
	tree.quit(0 if _fail==0 else 1)


func _tile_set_ready(map:Node3D)->bool:
	return map._center==Vector2i(1,-1) and map._loaded.has(Vector2i(0,-1)) and map._loaded.has(Vector2i(1,-1))


func _triangles(node:MeshInstance3D)->PackedVector3Array:
	var out:=PackedVector3Array()
	if node==null or node.mesh==null:
		return out
	var data:=node.mesh.surface_get_arrays(0)
	var vertices:PackedVector3Array=data[Mesh.ARRAY_VERTEX]
	var indexes:PackedInt32Array=data[Mesh.ARRAY_INDEX]
	for i:int in indexes:
		out.append(node.global_transform*vertices[i])
	return out


func _watertight(vertices:PackedVector3Array)->bool:
	if vertices.is_empty():
		return false
	var edges:Dictionary={}
	for i in range(0,vertices.size(),3):
		for j in 3:
			var a:=str(Vector3i((vertices[i+j]*10000.0).round()))
			var b:=str(Vector3i((vertices[i+(j+1)%3]*10000.0).round()))
			if a==b:
				return false
			var forward:=a<b
			var key:=[a,b] if forward else [b,a]
			edges[key]=edges.get(key,Vector2i.ZERO)+Vector2i(1,1 if forward else -1)
	for count:Vector2i in edges.values():
		if count!=Vector2i(2,0):
			return false
	return true


func _face_height(vertices:PackedVector3Array,p:Vector2,top:bool)->float:
	var found:=INF if top else -INF
	for i in range(0,vertices.size(),3):
		var a:=vertices[i]
		var b:=vertices[i+1]
		var c:=vertices[i+2]
		var n:Vector3=-(b-a).cross(c-a).normalized()
		if (n.y if top else -n.y)<0.3:
			continue
		var hit:Variant=Geometry3D.segment_intersects_triangle(Vector3(p.x,167,p.y),Vector3(p.x,142,p.y),a,b,c)
		if hit!=null:
			found=minf(found,hit.y) if top else maxf(found,hit.y)
	return found


func _capture_views(shell:Node,map:Node3D)->void:
	var camera:=Camera3D.new()
	camera.fov=56
	camera.near=0.10
	map.add_child(camera)
	var clock:=shell.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	var shots:=[
		["aqueduct-overhead",Vector3(273,268,-189),Vector3(273,160,-188.8)],
		["aqueduct-west-oblique",Vector3(215,184,-127),Vector3(263,156,-189)],
		["aqueduct-east-oblique",Vector3(349,180,-157),Vector3(303,157,-190)],
		["aqueduct-river",Vector3(260,150,-124),Vector3(264,158,-189)],
	]
	var scratch:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var saved:Array[String]=[]
	for shot:Array in shots:
		camera.global_position=shot[1]
		camera.look_at(shot[2])
		camera.make_current()
		for i in range(45):
			await RenderingServer.frame_post_draw
			if i>=12 and map._queue.is_empty():
				break
		var file:=scratch+"/"+str(shot[0])+".png"
		var okay:=get_viewport().get_texture().get_image().save_png(file)==OK
		_check("native image "+shot[0],okay)
		if okay:
			saved.append(file)
	var result:=FileAccess.open(scratch+"/result.json",FileAccess.WRITE)
	result.store_string(JSON.stringify({"images":saved,"resolution":str(get_viewport().get_visible_rect().size),"failures":_fail}, "  "))
	result.close()
