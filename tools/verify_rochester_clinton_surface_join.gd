## Final assembled road triangles, native trimesh collision, and footway
## polygon on the exact registered Byron Street / South Clinton site.
extends Node3D

const Boot:=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Junctions:=preload("res://ff27/scripts/roads/rochester_network_junctions.gd")
const Sections:=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Walks:=preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const Paint:=preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const Ramp:=preload("res://ff27/scripts/roads/rochester_curb_ramps.gd")
const CENTER := Vector2(708.30,494.80)
const SOURCES := ["437633563","441656495","437633818","448371080"]

var failures:=0


func _ready()->void:
	call_deferred("_run")


func _run()->void:
	var data:=Boot.new()
	data.prepare(false,null,2,[])
	if not data.error.is_empty():
		push_error(data.error)
		get_tree().quit(2)
		return
	var chosen:Array=[]
	for item:Dictionary in data.junctions.by_tile.get("2,1",[]):
		if Vector2(item.center.x,item.center.z).distance_squared_to(CENTER)<.0001:
			chosen.append(item)
	if not _check(chosen.size()==1 and chosen[0].ports==4,"one source-owned four-arm surface"):
		_finish()
		return
	var patch:Dictionary=chosen[0]
	var faces:PackedVector3Array=patch.faces
	_check(_max_grade(faces)<.046,"skinny polygon ears remain on the 4.5%-limited road plane")
	var groups:={}
	for rowset:Array in data.roads.values():
		for row:Array in rowset:
			var id:=str(row[9])
			if id not in SOURCES or Vector2(row[0],row[1]).distance_to(CENTER)>80.0 					and Vector2(row[2],row[3]).distance_to(CENTER)>80.0:
				continue
			var stations:Array=data._sample_sections(row,{},false)
			if stations.size()<2:
				continue
			var render:=SurfaceTool.new()
			render.begin(Mesh.PRIMITIVE_TRIANGLES)
			var fascia:=SurfaceTool.new()
			fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
			for i:int in range(1,stations.size()):
				Sections.emit_strip(render,fascia,Sections.for_strip(stations[i-1],stations[i]),
					Sections.for_strip(stations[i],stations[i-1]),Vector3.ZERO,21.0,.38)
			var mesh:=render.commit()
			var out:PackedVector3Array=groups.get(id,PackedVector3Array())
			out.append_array(mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
			groups[id]=out
	groups["patch"]=faces
	var samples:=[]
	var keys:=groups.keys()
	var repeated:=0.0
	for i:int in keys.size():
		var a:PackedVector3Array=groups[keys[i]]
		for j:int in range(i+1,keys.size()):
			repeated+=_overlap(a,groups[keys[j]])
		var body:=StaticBody3D.new()
		body.name="Pavement_"+str(keys[i])
		var node:=CollisionShape3D.new()
		var shape:=ConcavePolygonShape3D.new()
		shape.backface_collision=false
		shape.set_faces(a)
		node.shape=shape
		body.add_child(node)
		add_child(body)
	_check(repeated<.005,"no duplicate asphalt top faces, including along the cuts")
	var exact:=0.0
	var actual:=[]
	for i:int in patch.corners.size():
		var one:Dictionary=patch.corners[i]
		var before:Dictionary=patch.corners[posmod(i-1,patch.corners.size())]
		var row:Array=one.start_row
		actual.append(str(row[9]))
		var a:Vector3=before.edge[-1]
		var b:Vector3=one.edge[0]
		var midpoint:=(a+b)*.5
		var direction:=Vector2(one.start_out.y,-one.start_out.x)
		var at_a:=Vector2(row[0],row[1]).direction_to(Vector2(row[2],row[3])).dot(direction)>0.0
		var approach:Array=data._sample_sections(row,{},false)
		if not _check(not approach.is_empty(),"all four arms retain physical pavement"):
			continue
		var at:Dictionary=approach[0] if at_a else approach[-1]
		exact=maxf(exact,minf(maxf(at.left.distance_to(a),at.right.distance_to(b)),
			maxf(at.left.distance_to(b),at.right.distance_to(a))))
		var wider:Vector3=(b-a).normalized()
		var inward:Vector3=Vector3(-direction.x,0.0,-direction.y)
		for width:float in [-1.4,0.0,1.4]:
			for k:int in range(37):
				samples.append(midpoint+wider*width+inward*(float(k)*.17-2.47))
		if str(row[9])=="437633818":
			var arm:Dictionary=Paint._approach(approach,at_a)
			var draw:=PackedVector3Array()
			# Compare stamped zebra and tactile origins using the live mouth
			# shape, without activating an unbound traffic-control record.
			var crossing:=Ramp.stamp_crossing(draw,arm,Vector2.ONE*1.96,1.0,
				str(row[9]),"validation_only")
			_check(not crossing.is_empty() and not draw.is_empty() and float(Ramp.range_at(crossing.centers.x).x)<1.96 and float(Ramp.range_at(crossing.centers.x).y)>1.96,
				"south curb mouth retains feasible flush tactile/crossing placement")
	_check(exact<.004,"rendered approach outer vertices weld exactly to their patch")
	actual.sort()
	var wanted:=SOURCES.duplicate()
	wanted.sort()
	_check(actual==wanted,"four exact roads, no nearby bridge or unrelated arm claimed")
	var room:=Walks.plan(patch,data.roads)
	_check(room.size()>=1,"ordinary curb and footway generator can join the street corners")
	for n in 4:
		await get_tree().physics_frame
	var hits:=0
	for p:Vector3 in samples:
		var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.85,p-Vector3.UP*.85,1)
		q.hit_back_faces=false
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			hits+=1
	_check(hits==samples.size(),"production front-facing trimesh stays solid through every approach")
	var port:Dictionary=data.topology.port(patch.corners[0].start_row,
		Vector2(patch.corners[0].start_row[0],patch.corners[0].start_row[1]).distance_to(CENTER)<.01)
	# Use a known source row at the exact graph (cut arm may be farther up).
	if port.degree!=4:
		for rows:Array in data.roads.values():
			for row:Array in rows:
				if str(row[9])=="437633818" and Vector2(row[0],row[1]).distance_squared_to(CENTER)<.0001:
					port=data.topology.port(row,true)
	var legs:Array=port.legs.duplicate(true)
	_check(Junctions._matches_clinton_profile(CENTER,0.0,legs),"real source profile recognised")
	legs[0].point+=Vector2(.9,0.0)
	_check(not Junctions._matches_clinton_profile(CENTER,0.0,legs),"stale arm refused")
	_check(not Junctions._matches_clinton_profile(CENTER,1.0,port.legs),"different tier refused")
	print("FQ_CLINTON_SURFACE_MESH ",JSON.stringify({"mouths":actual,"overlap_m2":repeated,
		"weld_m":exact,"pavement_hits":hits,"pavement_probes":samples.size(),
		"max_slope_pct":100.0*_max_grade(faces),"footway_corners":room.size()}))
	_finish()


func _triangle(points:PackedVector3Array,i:int)->PackedVector2Array:
	var p:=PackedVector2Array()
	for n in range(i,i+3):
		p.append(Vector2(points[n].x,points[n].z))
	return p


func _overlap(a:PackedVector3Array,b:PackedVector3Array)->float:
	var total:=0.0
	for i:int in range(0,a.size(),3):
		var x:=_triangle(a,i)
		var lo:=x[0].min(x[1]).min(x[2])
		var hi:=x[0].max(x[1]).max(x[2])
		var bounds:=Rect2(lo,hi-lo)
		for j:int in range(0,b.size(),3):
			var y:=_triangle(b,j)
			var lower:=y[0].min(y[1]).min(y[2])
			var higher:=y[0].max(y[1]).max(y[2])
			if not bounds.intersects(Rect2(lower,higher-lower)):
				continue
			for polygon:PackedVector2Array in Geometry2D.intersect_polygons(x,y):
				var area:=0.0
				for k:int in range(1,polygon.size()-1):
					area+=(polygon[k]-polygon[0]).cross(polygon[k+1]-polygon[0])
				total+=absf(area)*.5
	return total


func _max_grade(v:PackedVector3Array)->float:
	var largest:=0.0
	for i:int in range(0,v.size(),3):
		var normal:Vector3=(v[i+1]-v[i]).cross(v[i+2]-v[i])
		if absf(normal.y)>.0001:
			largest=maxf(largest,Vector2(normal.x,normal.z).length()/absf(normal.y))
	return largest


func _check(ok:bool,what:String)->bool:
	if not ok:
		failures+=1
		push_error(what)
	return ok


func _finish()->void:
	print("FQ_CLINTON_SURFACE_CONTRACT failures=",failures)
	get_tree().quit(0 if failures==0 else 1)
