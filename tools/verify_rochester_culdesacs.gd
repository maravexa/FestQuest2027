extends Node
## Compile the actual map's road network, not a synthetic disk used as a test double.
const Boot = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Corner = preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const Records = preload("res://ff27/data/rochester/rochester_turnaround_records.gd")
const Ribbons = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		get_tree().quit(2)
		return
	var d := Boot.new()
	d.prepare(true,null,2,[],false,true,true)
	if not d.error.is_empty():
		_check(false,d.error)
		get_tree().quit(1)
		return
	print("FQ_CULDESACS ",d.junctions.stats)
	var found := {}
	for tile: String in d.junctions.by_tile:
		for patch: Dictionary in d.junctions.by_tile[tile]:
			if not patch.has("turnaround_id"):
				continue
			var id: String = patch.turnaround_id
			_check(not found.has(id),id+" unique patch across streaming tiles")
			found[id] = true
			var data: Array = Records.SITES[id]
			var pos: Vector2 = data[2]
			var faces: PackedVector3Array = patch.faces
			var edge: PackedVector3Array = patch.corners[0].edge
			_check(patch.ports==1 and faces.size()>=42,id+" compiled one dense one-mouth deck")
			var max_step := 0.0
			for i:int in range(1,edge.size()):
				max_step=maxf(max_step,edge[i-1].distance_to(edge[i]))
			_check(max_step<.79,id+" continuous sub-metre curb/sidewalk subdivision")
			var checks := 0
			for dx:int in range(-3,4):
				for dz:int in range(-3,4):
					var p := pos + Vector2(dx,dz)
					var covered := 0
					for i:int in range(0,faces.size(),3):
						var coords := PackedVector2Array()
						for v:Vector3 in [faces[i],faces[i+1],faces[i+2]]:
							coords.append(Vector2(v.x,v.z))
						if Geometry2D.is_point_in_polygon(p,coords):
							covered += 1
					if covered>0:
						checks += 1
			_check(checks==49,id+" entirely paved center")
			var mouth := false
			for row: Array in d.junctions.endpoints:
				if str(row[9])!=id:
					continue
				for at_start: bool in d.junctions.endpoints[row]:
					var cut: Dictionary=d.junctions.endpoints[row][at_start]
					if not cut.has("mouth_left") or cut.get("corners",{})!={1:true,-1:true}:
						continue
					var samples: Array = d._sample_sections(row,{},false)
					if samples.is_empty():
						continue
					var port: Dictionary = samples[0 if at_start else -1]
					mouth = absf(port.left.distance_to(port.right)-edge[0].distance_to(edge[-1]))<.001 \
						and (port.left==edge[0] or port.left==edge[-1]) and (port.right==edge[0] or port.right==edge[-1])
			_check(mouth,id+" approach and bulb use identical curb mouth edges")
			var plan := Corner.plan(patch,d.roads)
			_check(plan.size()==1 and plan[0].size()==edge.size(),id+" sidewalk remains continuous around the full cap")
			var tile_xy:=tile.split(",")
			var origin:=Vector2(float(tile_xy[0]),float(tile_xy[1]))*256.0
			var result := await Ribbons.bake([],origin,[patch],null,null,Callable(),{},d.roads)
			_check(not result.is_empty() and result.walk.get_surface_count()==1 and result.curb.get_surface_count()==1,
				id+" walk/curb emitted by production ribbon meshes")
	_check(found.size()==Records.SITES.size(),"all verified sites emitted; unlisted ends not inferred")
	get_tree().quit(0 if failures==0 else 1)


func _check(ok:bool,detail:String) -> void:
	print(("PASS " if ok else "FAIL ")+detail)
	if not ok:
		failures += 1
