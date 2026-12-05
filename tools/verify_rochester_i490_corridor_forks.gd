## Exact production pavement tests for the former double deck areas.
extends Node

const Boot = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Fork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const EXPECTED := [
	"goodman_wb_entry","goodman_eb_exit","goodman_eb_entry","monroe_eb_exit",
	"goodman_wb_exit","monroe_wb_entry","south_sh940t_entry","south_avenue_eb_entry",
]
const OVERLAP_LIMIT_M2 := .05
var failed:=0


func _ready()->void:
	var boot:=Boot.new()
	boot.prepare(false,null,2,[])
	if not boot.error.is_empty():
		push_error(boot.error)
		get_tree().quit(2)
		return
	var groups:={}
	for raw:Array in boot.roads.values():
		for row:Array in raw:
			var spec:=Fork.get_spec(row)
			if not spec.has("corridor"):
				continue
			var c:Dictionary=spec.corridor
			var g:Dictionary=groups.get_or_add(c.id,{"spec":c,"main":[],"ramp":{},"meshes":{},"same_lane":[]})
			var arm_id:String=c.arm.id if c.role=="ramp" else "main"
			if c.role=="ramp":
				g.ramp.get_or_add(arm_id,[]).append(row)
			else:
				g.main.append(row)
			var stations:Array=boot._sample_sections(row,{},false)
			if stations.size()>=2:
				var asph:=SurfaceTool.new()
				var fascia:=SurfaceTool.new()
				asph.begin(Mesh.PRIMITIVE_TRIANGLES)
				fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
				for x:int in range(1,stations.size()):
					var a:=Sections.for_strip(stations[x-1],stations[x])
					var b:=Sections.for_strip(stations[x],stations[x-1])
					Sections.emit_strip(asph,fascia,a,b,Vector3.ZERO,21.0,.38)
				var rendered:=asph.commit()
				var vertices:PackedVector3Array=rendered.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				_check(vertices.size()==(stations.size()-1)*12,str(row[9])+": every source strip outputs all faces")
				for x:int in range(0,vertices.size(),3):
					var mesh:=_triangle([vertices[x],vertices[x+1],vertices[x+2]])
					if not mesh.is_empty():
						g.meshes.get_or_add(arm_id,[]).append(mesh)
			if c.role=="main":
				for v:Dictionary in stations:
					if v.lane_meta.has("inventory_lanes"):
						g.same_lane.append(v.lane_meta)
	var actual:=[]
	for g:Dictionary in groups.values():
		for arm:Dictionary in g.spec.regional:
			actual.append(arm.id)
			_check(g.ramp.has(arm.id),arm.id+": ramp kept in graph")
			var trunk:=_at_mouth(boot,g.main,g.spec.axis,arm.at)
			var branch:=_at_mouth(boot,g.ramp.get(arm.id,[]),g.spec.axis,arm.at)
			var has_both:=not trunk.is_empty() and not branch.is_empty() and trunk.has("fork_before_mouth")
			_check(has_both,arm.id+": three complementary mesh frames")
			if not has_both:
				continue
			var side:Vector2=g.spec.cross*float(arm.side)
			var inside:=_edge(trunk.fork_before_mouth,side).distance_to(_edge(branch,-side))
			var outside:=_edge(trunk,side).distance_to(_edge(branch,side))
			_check(maxf(inside,outside)<.028,arm.id+": both seam edges weld in world XYZ")
			var repeated:float=_overlap(g.meshes.main,g.meshes.get(arm.id,[]))
			_check(repeated<OVERLAP_LIMIT_M2,
				arm.id+": %.3f m² competing same-level surface" % repeated)
			print("FQ_CORRIDOR_FORK ",JSON.stringify(
				{"arm":arm.id,"same_level_overlap_m2":repeated,"inner_seam_m":inside,"outer_seam_m":outside}))
		var inventory_credit:={}
		for metadata:Dictionary in g.same_lane:
			var count:=int(metadata.inventory_lanes)
			_check(count>=1 and float(metadata.paint_span)>0.15,
				str(g.spec.id)+": real lane mark remains within road envelope")
			if metadata.get("corridor_inventory",false):
				var id:=int(metadata.inventory_record)
				inventory_credit[id]=int(inventory_credit.get(id,0))+1
				var width:=float(metadata.paint_span)*2.0/float(count)
				_check(width>=3.65 and width<=3.82,str(g.spec.id)+": official lane width not narrowed")
		_check(not inventory_credit.is_empty(),str(g.spec.id)+": official paint restored at full width")
		print("FQ_CORRIDOR_STRIPES ",g.spec.id," ",JSON.stringify(inventory_credit))
	actual.sort()
	var targets:=EXPECTED.duplicate()
	targets.sort()
	_check(actual==targets,"all eight distinct intended junctions activate")
	_verify_paint_fallback()
	print("FQ_CORRIDOR_ROAD_CHECK total=",actual.size()," failures=",failed)
	get_tree().quit(0 if failed==0 else 1)


func _verify_paint_fallback()->void:
	# A partially authored stripe dictionary cannot drop real tile triangles.
	var asph:=SurfaceTool.new()
	asph.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fascia:=SurfaceTool.new()
	fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a:Dictionary={"left":Vector3(-5,0,0),"mid":Vector3(0,.08,0),
		"right":Vector3(5,0,0),"width":5.0,"station":0.0,"lane_meta":{"fixture_missing_widths":true}}
	var b:Dictionary=a.duplicate()
	for key:String in ["left","mid","right"]:
		b[key]+=Vector3(0,0,5)
	b["station"]=5.0
	Sections.emit_strip(asph,fascia,a,b,Vector3.ZERO,21.0,.38)
	var arrays:=asph.commit().surface_get_arrays(0)
	var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	_check(vertices.size()==12 and uv.size()==12 and absf(uv[0].x-5.0)<.001,
		"incomplete optional paint metadata retains full-width output geometry")


func _at_mouth(boot:RefCounted,rows:Array,axis:Vector2,mouth:float)->Dictionary:
	for row:Array in rows:
		for section:Dictionary in boot._sample_sections(row,{},false):
			var p:Vector3=section.mid
			if absf(Vector2(p.x,p.z).dot(axis)-mouth)<.005:
				return section
	return {}


func _edge(frame:Dictionary,side:Vector2)->Vector3:
	var a:Vector3=frame.left
	var b:Vector3=frame.right
	return a if Vector2(a.x-b.x,a.z-b.z).dot(side)>0.0 else b


func _triangle(verts:Array)->Dictionary:
	var points:=PackedVector2Array()
	var y:=0.0
	var lo:=Vector2(INF,INF)
	var hi:=Vector2(-INF,-INF)
	for v:Vector3 in verts:
		var at:=Vector2(v.x,v.z)
		points.append(at)
		y+=v.y/3.0
		lo=lo.min(at)
		hi=hi.max(at)
	if absf(_area(points))<.000001:
		return {}
	return {"y":y,"points":points,"bounds":Rect2(lo,hi-lo)}


func _overlap(main:Array,branch:Array)->float:
	var sqm:=0.0
	for a:Dictionary in main:
		for b:Dictionary in branch:
			if absf(float(a.y)-float(b.y))>1.70 or not Rect2(a.bounds).intersects(Rect2(b.bounds)):
				continue
			for shape:PackedVector2Array in Geometry2D.intersect_polygons(a.points,b.points):
				sqm+=absf(_area(shape))
	return sqm


func _area(p:PackedVector2Array)->float:
	if p.size()<3:
		return 0.0
	var sum:=0.0
	var origin:=p[0]
	for i:int in range(1,p.size()-1):
		sum+=(p[i]-origin).cross(p[i+1]-origin)
	return sum*.5


func _check(ok:bool,message:String)->void:
	if not ok:
		failed+=1
		push_error(message)
