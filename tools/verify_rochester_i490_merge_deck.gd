## Non-default physical check. It deliberately preserves native deck mismatch.
extends SceneTree

const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const EXPECTED_WIDTH := 3.6576


func _initialize()->void:
	call_deferred("_run")


func _vec(x:Array)->Vector3:
	return Vector3(x[0],x[1],x[2])


func _frame(row:Dictionary, arm:String, origin:Vector3)->Dictionary:
	var pts:Array=row[arm]
	# The production emitter uses [positive lateral, centre, negative lateral].
	var left:=_vec(pts.back())-origin
	var right:=_vec(pts.front())-origin
	var mid:=_vec(pts[1])-origin if arm=="main" else left.lerp(right,0.5)
	return {"left":left,"right":right,"mid":mid,"width":Vector2(left.x-right.x,left.z-right.z).length()*0.5,
			"station":row.station}


func _attach(rows:Array, arm:String, origin:Vector3, layer:int)->int:
	var deck:=SurfaceTool.new()
	var fascia:=SurfaceTool.new()
	deck.begin(Mesh.PRIMITIVE_TRIANGLES)
	fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i:int in range(1, rows.size()):
		var a:=_frame(rows[i-1],arm,origin)
		var b:=_frame(rows[i],arm,origin)
		Sections.emit_strip(deck,fascia,Sections.for_strip(a,b),Sections.for_strip(b,a),Vector3.ZERO,21.0,.38)
	var mesh:=deck.commit()
	var view:=MeshInstance3D.new()
	view.mesh=mesh
	root.add_child(view)
	var body:=StaticBody3D.new()
	body.collision_layer=layer
	view.add_child(body)
	var shape:=CollisionShape3D.new()
	shape.shape=mesh.create_trimesh_shape()
	body.add_child(shape)
	return mesh.surface_get_array_len(0)/3


func _ray(world:PhysicsDirectSpaceState3D, point:Vector3, mask:int)->Dictionary:
	return world.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(point.x,20.,point.z),Vector3(point.x,-20.,point.z),mask))


func _run()->void:
	var args:=OS.get_cmdline_user_args()
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0])) if not args.is_empty() else null
	if not data is Dictionary or data.get("schema")!="fq-i490-merge-deck-preview-1" or data.get("default_authority")!=false:
		push_error("expected review-only 3-D merge data")
		quit(2)
		return
	var rows:Array=data.sections
	var origin:=_vec(rows[0].main[1])
	var facets:=_attach(rows,"main",origin,1)+_attach(rows,"ramp",origin,2)
	await physics_frame
	await physics_frame
	var world:=root.world_3d.direct_space_state
	var errors:=0
	var samples:=0
	var max_width_error:=0.
	var max_collision_y_error:=0.
	var edge_gap:=0.
	var seam_probes:=0
	for i:int in range(1,rows.size()-1):
		var row:Dictionary=rows[i]
		for arm:String in ["main","ramp"]:
			var pts:Array=row[arm]
			var mask:=1 if arm=="main" else 2
			for k:int in range(1,pts.size()):
				var a:=_vec(pts[k-1])-origin
				var b:=_vec(pts[k])-origin
				var width:=Vector2(a.x-b.x,a.z-b.z).length()
				max_width_error=maxf(max_width_error,absf(width-EXPECTED_WIDTH))
				for t:float in [0.02,0.25,0.5,0.75,0.98]:
					var mid:=a.lerp(b,t)
					var hit:=_ray(world,mid,mask)
					var other:=_ray(world,mid,3-mask)
					samples+=1
					if hit.is_empty() or not other.is_empty():
						errors+=1
					else:
						max_collision_y_error=maxf(max_collision_y_error,absf(hit.position.y-mid.y))
		if float(row.station)>=float(data.contact_station_m):
			# Independent rays just inside either arm, not at the shared triangle boundary.
			var in_left:=(_vec(row.main[2]).lerp(_vec(row.main[1]),.012)-origin)
			var in_right:=(_vec(row.ramp[0]).lerp(_vec(row.ramp[1]),.012)-origin)
			var a:=_ray(world,in_left,1)
			var b:=_ray(world,in_right,2)
			if a.is_empty() or b.is_empty():
				errors+=1
			else:
				seam_probes+=1
				edge_gap=maxf(edge_gap,absf(a.position.y-b.position.y))
	var expected_gap:=0.0 if bool(data.prototype_edges_welded) else float(data.maximum_native_lip_m)
	var passed:=errors==0 and seam_probes>0 and max_width_error<.003 and max_collision_y_error<.015 and absf(edge_gap-expected_gap)<.035
	print("FQ_I490_PHYSICAL_PREVIEW ",JSON.stringify({
		"collision_probe_checks":samples,"failures":errors,"pavement_facets":facets,
		"max_lane_width_error_m":max_width_error,"max_collision_y_error_m":max_collision_y_error,
		"ray_measured_max_lip_m":edge_gap,"seam_probe_pairs":seam_probes,"render_collision_matches_preview":passed,
		"native_weld_quality_pass":data.native_alignment_within_weld_tolerance, "prototype_edges_welded":data.prototype_edges_welded}))
	quit(0 if passed else 1)
