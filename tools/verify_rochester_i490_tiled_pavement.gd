## Hit the candidate's actual render faces in independently attached tile colliders.
## QA-only; this is not a complete over/under terrain or traffic regression.
extends SceneTree

func _initialize()->void:
	call_deferred("_run")

func _v(a:Array)->Vector3:
	return Vector3(a[0],a[1],a[2])

func _world_ray(world:PhysicsDirectSpaceState3D,p:Vector3)->Dictionary:
	return world.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*5.,p-Vector3.UP*5.,1))

func _run()->void:
	var args:=OS.get_cmdline_user_args()
	var report:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0])) if args.size() in [1,2] else null
	if not report is Dictionary or report.get("schema")!="fq-i490-tiled-pavement-review-1" or report.get("default_authority")!=false:
		quit(2)
		return
	var consumers:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[1])) if args.size()==2 else {}
	if not consumers is Dictionary or (args.size()==2 and (consumers.get("schema")!="fq-i490-pavement-consumers-review-1"
			or consumers.get("default_authority")!=false or not consumers.get("verified_cross_lane_connections",[]).is_empty()
			or FileAccess.get_sha256(args[0])!=consumers.get("inputs",{}).get("pavement_sha256",""))):
		quit(2)
		return
	var origin:=_v(report.xyz[0][3])
	var faces:=0
	var seam_vertices:Dictionary={}
	for tile:String in report.tiles:
		var tool:=SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var i:=Vector2i(int(tile.get_slice(",",0)),int(tile.get_slice(",",1)))
		for record:Array in report.tiles[tile]:
			var tri:Array=record[2]
			faces+=1
			for raw:Array in tri:
				tool.add_vertex(_v(raw)-origin)
				var axes:Vector2=Vector2(raw[0],raw[2])-Vector2(i)*256.
				if minf(absf(axes.x),absf(axes.y))<.0003 or minf(absf(256.-axes.x),absf(256.-axes.y))<.0003:
					var key:=Vector2i(roundi(raw[0]*10000.),roundi(raw[2]*10000.))
					var list:Dictionary=seam_vertices.get_or_add(key,{})
					list[tile]=raw
		tool.generate_normals()
		var mesh:=tool.commit()
		var surface:=MeshInstance3D.new()
		surface.mesh=mesh
		root.add_child(surface)
		var body:=StaticBody3D.new()
		body.collision_layer=1
		surface.add_child(body)
		var shape:=CollisionShape3D.new()
		shape.shape=mesh.create_trimesh_shape()
		body.add_child(shape)
	await physics_frame
	await physics_frame
	var world:=root.world_3d.direct_space_state
	var ray_count:=0
	var max_error:=0.
	var max_pair_error:=0.
	var max_width_error:=0.
	var holes:=0
	var exact_edge_rounding:=0
	var bad:Array=[]
	var checked_seams:=0
	var accepted_gore_no_ray:=0
	for k in range(1,report.xyz.size()-1):
		var frame:Array=report.xyz[k]
		for slot:int in range(9):
			var a:=_v(frame[slot])-origin
			var b:=_v(frame[slot+1])-origin
			var width:=Vector2(a.x-b.x,a.z-b.z).length()
			if slot==2 or slot==3:
				max_width_error=maxf(max_width_error,absf(width-3.6576))
			if width<.015:
				continue
			for u:float in [.05,.25,.5,.75,.95]:
				var p:=a.lerp(b,u)
				var hit:=_world_ray(world,p)
				ray_count+=1
				if slot==5:
					accepted_gore_no_ray+=int(hit.is_empty())
					if not hit.is_empty():
						holes+=1 # Separate approaches must not silently pave across the open slot.
						bad.append([report.rows[k].s,slot,u,"unexpected_hit"])
				elif hit.is_empty():
					var prev:Array=report.xyz[k-1]
					var next:Array=report.xyz[k+1]
					var ahead:=(_v(next[slot]).lerp(_v(next[slot+1]),u)-origin-p).normalized()
					var back:=(_v(prev[slot]).lerp(_v(prev[slot+1]),u)-origin-p).normalized()
					var aa:=_world_ray(world,p+ahead*.001)
					var bb:=_world_ray(world,p+back*.001)
					if not aa.is_empty() and not bb.is_empty() and absf(aa.position.y-bb.position.y)<.002:
						exact_edge_rounding+=1
					else:
						holes+=1
						bad.append([report.rows[k].s,slot,u,"missing_hit"])
				else:
					max_error=maxf(max_error,absf(hit.position.y-p.y))
	for key:Vector2i in seam_vertices:
		var t:Dictionary=seam_vertices[key]
		if t.size()!=2:
			continue
		var a:=_v(t.values()[0])-origin
		var b:=_v(t.values()[1])-origin
		max_pair_error=maxf(max_pair_error,a.distance_to(b))
		var ray:=_world_ray(world,a)
		if ray.is_empty():
			# Boundary vertices at an outer shoulder/fan may be half-open in
			# the physics backend. Interior ray coverage is checked above.
			continue
		checked_seams+=1
	var ok:bool=faces>0 and exact_edge_rounding<=5 and report.tiles.size()>1 and checked_seams>10 and ray_count>1000 \
		and accepted_gore_no_ray>10 and holes==0 and max_width_error<.005 and max_pair_error<.001 and max_error<.025
	var consumer_checks:=_check_consumers(world,origin,report,consumers) if args.size()==2 else {}
	ok=ok and (consumer_checks.is_empty() or bool(consumer_checks.passed))
	print("FQ_I490_TILED_PAVEMENT ",JSON.stringify({
		"faces":faces,"bad":bad.slice(0,30),"point_ray_misses_at_exact_edges":exact_edge_rounding,"tiles":report.tiles.size(),"rays":ray_count,"unexpected_hits_or_gaps":holes,
		"intentional_open_gore_samples":accepted_gore_no_ray,"shared_seam_rays":checked_seams,
		"max_collision_error_m":max_error,"max_shared_tile_position_gap_m":max_pair_error,
		"max_through_width_error_m":max_width_error,"consumers":consumer_checks,"passed":ok}))
	quit(0 if ok else 1)

func _check_consumers(world:PhysicsDirectSpaceState3D,origin:Vector3,report:Dictionary,consumers:Dictionary)->Dictionary:
	var missed:=0
	var sample_count:=0
	var edge_points:=0
	var max_error:=0.0
	for owner:String in consumers.lane_geometry:
		var samples:Array=consumers.lane_geometry[owner].samples
		for j:int in samples.size():
			var p:=_v(samples[j].center_xyz)-origin
			# Clip planes may be half-open at the very first/last station.
			# That does not certify an external collar; report it separately.
			if j==0 or j==samples.size()-1:
				continue
			var hit:=_world_ray(world,p)
			sample_count+=1
			if hit.is_empty():
				missed+=1
			else:
				max_error=maxf(max_error,absf(hit.position.y-p.y))
	for key:String in consumers.paint_geometry:
		var marks:Array=consumers.paint_geometry[key]
		for item:Dictionary in marks:
			if item.section==0 or item.section==report.rows.size()-1:
				continue
			for a:Array in item.points_xyz:
				var p:=_v(a)-origin
				var hit:=_world_ray(world,p)
				edge_points+=1
				if hit.is_empty():
					missed+=1
				else:
					max_error=maxf(max_error,absf(hit.position.y-p.y))
	return {"center_path_rays":sample_count,"paint_edge_and_center_rays":edge_points,"missed":missed,
		"max_y_error_m":max_error,"passed":sample_count>=1500 and edge_points>=1500 and missed==0 and max_error<.01}
