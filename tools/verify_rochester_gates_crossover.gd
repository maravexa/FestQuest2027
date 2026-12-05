## Public topology and exact compiled median-pavement contract, no GPU.
extends Node3D

const Boot := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Crossover := preload("res://ff27/scripts/roads/rochester_restricted_crossovers.gd")
const Sections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Dividers := preload("res://ff27/scripts/roads/rochester_highway_dividers.gd")
const GSMAP := "-19,-3"
const ROUTE := "I-490"
const SERVICE_ID := "437630463"

var failures:=0


func _ready()->void:
	call_deferred("_run")


func _run()->void:
	var map:=Boot.new()
	map.prepare(false,null,2,[])
	if not _check(map.error.is_empty(),"production Rochester opens"):
		_finish()
		return
	var crossover:Dictionary={}
	for node:Dictionary in map.junctions.by_tile.get(GSMAP,[]):
		if node.get("source_id","")==SERVICE_ID:
			crossover=node
			break
	if not _check(not crossover.is_empty() and crossover.road_class==Crossover.CLASS and crossover.ports==0,
			"one real restricted and unpainted pad, not an ordinary crossroad"):
		_finish()
		return
	var spec:Dictionary=Crossover.REGISTRY[0]
	var bounds:Rect2=crossover.bounds
	var public:=PackedVector3Array()
	var selected:Dictionary={}
	var out:=PackedVector3Array()
	var width_seam:=0.0
	var no_cut:=0
	var counted:=0
	var mouths:=[]
	var painted:=0
	for group:int in range(2):
		var frames_at_mouth:=[]
		var anchor:Vector2=spec.anchors[group]
		var pair:Array=spec.arms[group]
		for row:Array in map.roads[GSMAP]:
			_check(str(row[9])!=SERVICE_ID,"service is absent from public sources")
			if not str(row[9]) in pair:
				continue
			var at_a:=Vector2(row[0],row[1]).distance_squared_to(anchor)<.0001
			if not at_a and Vector2(row[2],row[3]).distance_squared_to(anchor)>.0001:
				continue
			var port:Dictionary=map.topology.port(row,at_a)
			_check(port.degree==2 and port.kind=="through","ordinary crossover no longer makes a 3-leg highway port")
			if not map.junctions.endpoints.get(row,{}).has(at_a):
				no_cut+=1
			counted+=1
			var frames:=map._sample_sections(row,{},false)
			if frames.size()<2:
				continue
			selected[row]=frames
			var endpoint:Dictionary=frames[0] if at_a else frames[-1]
			frames_at_mouth.append(endpoint)
			var toward:Dictionary=frames[1] if at_a else frames[-2]
			var lanes:Dictionary=toward.lane_meta
			if lanes.get("inventory_lanes",0)>=2 and int(lanes.get("strip_code",0))!=0:
				painted+=1
			for k:int in range(1,frames.size()):
				var a:=Sections.for_strip(frames[k-1],frames[k])
				var b:=Sections.for_strip(frames[k],frames[k-1])
				public.append_array(PackedVector3Array([a.left,a.mid,b.left,a.mid,b.mid,b.left,
					a.mid,a.right,b.mid,a.right,b.right,b.mid]))
		_check(frames_at_mouth.size()==2,"both directions retain their source-bound section")
		if frames_at_mouth.size()==2:
			var a:Dictionary=frames_at_mouth[0]
			var b:Dictionary=frames_at_mouth[1]
			width_seam=maxf(width_seam,minf(maxf(a.left.distance_to(b.left),a.right.distance_to(b.right)),
				maxf(a.left.distance_to(b.right),a.right.distance_to(b.left))))
			mouths.append(a.mid)
	_check(counted==4 and no_cut==4,"no ordinary junction trims any through edge")
	_check(painted==4,"both source-backed directional stripe systems continue past the port")
	_check(width_seam<.04,"through road retains welded outer edges")
	out=crossover.faces
	_check(not out.is_empty(),"pad emits public-mesh-compatible front-facing triangles")
	var repeated:=_overlap(public,out,bounds)
	_check(repeated<.01,"no competing top surface on either highway shoulder")
	_add_faces("TestGatesThroughCollision",public)
	_add_faces("TestGatesRestrictedCollision",out)
	for i in 3:
		await get_tree().physics_frame
	var probed:=0
	var supported:=0
	var points:PackedVector2Array=crossover.polygon
	for x:int in range(floori(bounds.position.x),ceili(bounds.end.x)):
		for z:int in range(floori(bounds.position.y),ceili(bounds.end.y)):
			var p:=Vector2(float(x)+.31,float(z)+.47)
			if not Geometry2D.is_point_in_polygon(p,points):
				continue
			var y:float=crossover.center.y
			var q:=PhysicsRayQueryParameters3D.create(Vector3(p.x,y+4,p.y),Vector3(p.x,y-4,p.y))
			q.hit_back_faces=false
			probed+=1
			var hit:=get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and hit.collider.name=="TestGatesRestrictedCollision":
				supported+=1
	_check(probed>=200 and supported==probed,"native one-sided collision supports every pane of the restricted apron")
	var east:=_route(map,Vector2(-4850,-646),Vector2(-4695,-663))
	var west:=_route(map,Vector2(-4683,-693),Vector2(-4850,-700))
	var illegal:=_route(map,Vector2(-4741,-696),Vector2(-4744,-659))
	_check(east.status=="ok" and west.status=="ok" and SERVICE_ID not in east.source_ids and SERVICE_ID not in west.source_ids,
		"both legal directional through routes stay intact")
	_check(illegal.status!="ok" or (SERVICE_ID not in illegal.source_ids and float(illegal.length_m)>350.0),
		"public GPS refuses the local unauthorized U-turn")
	var blocker:=await _dividers(map,crossover)
	_check(int(blocker.inside)==0,"no inferred median barrier occupies the mapped opening")
	_check(int(blocker.east)+int(blocker.west)>0,"other evidence-backed divider geometry remains")
	_check_hash_gate(map,spec)
	print("FQ_GATES_CROSSOVER ",JSON.stringify({"restricted_ground_hits":supported,"ground_probes":probed,
		"mesh_overlap_m2":repeated,"through_weld_m":width_seam,"painted_approaches":painted,
		"east_m":east.get("length_m",0.0),"west_m":west.get("length_m",0.0),
		"valid_detour_m":illegal.get("length_m",0.0),"dividers":blocker,
		"crossable_m":crossover.gap_m,"nodes":mouths.size()}))
	_finish()


func _check_hash_gate(map:RefCounted,spec:Dictionary)->void:
	var roads:Dictionary={}
	for tile:String in ["-19,-3"]:
		roads[tile]=Array(map.roads[tile]).duplicate(true)
	var source:Array=spec.source.duplicate()
	source.append({"nys_fcc":"A73","nys_jurisdiction":"12","road_class":"service"})
	roads[GSMAP].append(source)
	_check(Crossover.extract(roads,"different snapshot").is_empty() and source in roads[GSMAP],
		"changed source hash refuses the private-access classification")
	var arm:Array=[]
	for row:Array in roads[GSMAP]:
		if str(row[9])=="437630237":
			arm=row
			break
	if not arm.is_empty():
		arm[4]=.5
	_check(Crossover.extract(roads,map.base_sha256).is_empty() and source in roads[GSMAP],
		"changed tier refuses to absorb a new crossing")


func _dividers(map:RefCounted,crossover:Dictionary)->Dictionary:
	var nearby:Dictionary={}
	for row:Array in map.roads[GSMAP]:
		if row[7]==ROUTE and Dividers.needs_sections(row):
			var frames:Array=map._sample_sections(row)
			if frames.size()>1:
				nearby[row]=frames
	var sampled:=func(row:Array,_edit:Dictionary)->Array:return map._sample_sections(row)
	# Optional polygon input is necessary only when the generic positive
	# median inventory has no surveyed opening. The helper is empty when
	# tested on a tile where no positive hardware originally fits.
	var plan:Array=await Dividers.plan_tile(Vector2(-19,-3)*256.0,nearby,map.roads,sampled)
	var inside:=0
	var west:=0
	var east:=0
	for run:Dictionary in plan:
		for i:int in range(1,run.frames.size()):
			var a:Vector3=run.frames[i-1].p
			var b:Vector3=run.frames[i].p
			var at:=Vector2((a.x+b.x)*.5,(a.z+b.z)*.5)
			if Geometry2D.is_point_in_polygon(at,crossover.polygon):
				inside+=1
			if at.x<crossover.bounds.position.x-4.0:
				west+=1
			if at.x>crossover.bounds.end.x+4.0:
				east+=1
	return {"inside":inside,"east":east,"west":west}


func _route(map:RefCounted,a:Vector2,b:Vector2)->Dictionary:
	var h:float=map._deck_height(a,0.0,ROUTE)
	return map.road_router.route(Vector3(a.x,h,a.y),b,map._deck_height(b,0.0,ROUTE))


func _add_faces(label:String,faces:PackedVector3Array)->void:
	var body:=StaticBody3D.new()
	body.name=label
	var child:=CollisionShape3D.new()
	var shape:=ConcavePolygonShape3D.new()
	shape.backface_collision=false
	shape.set_faces(faces)
	child.shape=shape
	body.add_child(child)
	add_child(body)


func _overlap(a:PackedVector3Array,b:PackedVector3Array,scope:Rect2)->float:
	var result:=0.0
	var placed:=[]
	for i:int in range(0,b.size(),3):
		var triangle:=_triangle(b,i)
		placed.append([_bbox(triangle),triangle])
	for i:int in range(0,a.size(),3):
		var x:=_triangle(a,i)
		var bound:=_bbox(x)
		if not bound.intersects(scope):
			continue
		for part:Array in placed:
			if not bound.intersects(part[0]):
				continue
			for section:PackedVector2Array in Geometry2D.intersect_polygons(x,part[1]):
				for k:int in range(1,section.size()-1):
					result+=absf((section[k]-section[0]).cross(section[k+1]-section[0]))*.5
	return result


func _bbox(points:PackedVector2Array)->Rect2:
	var low:=points[0].min(points[1]).min(points[2])
	var high:=points[0].max(points[1]).max(points[2])
	return Rect2(low,high-low)


func _triangle(points:PackedVector3Array,i:int)->PackedVector2Array:
	return PackedVector2Array([Vector2(points[i].x,points[i].z),
		Vector2(points[i+1].x,points[i+1].z),Vector2(points[i+2].x,points[i+2].z)])


func _check(ok:bool,message:String)->bool:
	if not ok:
		push_error(message)
		failures+=1
	return ok


func _finish()->void:
	print("FQ_GATES_CONTRACT failures=",failures)
	get_tree().quit(0 if failures==0 else 1)
