## Production tile sampler fixture. Keeps road CAD checks independent of
## vehicle and GPS smoke tests, including alternate frames at a shared mouth.
extends Node

const LoadData = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Fork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const ROAD_PRESETS := ["culver_wb_exit","culver_eb_entry","culver_wb_entry","monroe_wb_exit",
	"monroe_eb_entry","culver_eb_exit","clinton_wb_exit"]
const EDGE_STEP_M := .32
const SURVEY_TERRAIN_LIMIT_M := .055

var _failures := 0

func _ready() -> void:
	var data := LoadData.new()
	data.prepare(false,null,2,[])
	if not data.error.is_empty():
		push_error(data.error)
		get_tree().quit(2)
		return
	var sites := {}
	for rows: Array in data.roads.values():
		for row: Array in rows:
			var rule: Dictionary = Fork.get_spec(row)
			if rule.is_empty() or rule.site.id not in ROAD_PRESETS:
				continue
			var record: Dictionary=sites.get_or_add(rule.site.id,{"site":rule.site,"main":[],"ramp":[]})
			record[rule.role].append(row)
	for id: String in ROAD_PRESETS:
		_expect(sites.has(id),"Missing live recipes for "+id)
		if sites.has(id):
			_check(data,sites[id])
	if sites.has("culver_wb_exit"):
		_check_grade_guards(data,sites["culver_wb_exit"])
	if sites.has("culver_wb_entry") and sites.has("monroe_wb_exit"):
		_check_link(data,sites["culver_wb_entry"],sites["monroe_wb_exit"],2594.03)
	if sites.has("monroe_eb_entry") and sites.has("culver_eb_exit"):
		_check_link(data,sites["monroe_eb_entry"],sites["culver_eb_exit"],2560.0)
	print("ROCHESTER_MOTORWAY_FORK ", "PASS" if _failures==0 else "FAIL (%d)" % _failures)
	get_tree().quit(1 if _failures!=0 else 0)


func _check(data:RefCounted, record:Dictionary) -> void:
	var site: Dictionary=record.site
	var axis: Vector2=Vector2(site.get("axis",Vector2.RIGHT)).normalized()
	var normal:=Vector2(-axis.y,axis.x)
	var right:=normal*float(site.direction)
	var mouth:=float(site.mouth)
	var shared:=float(site.get("shared_side",1.0))
	var main_mouth:Dictionary={}
	var branch_mouth:Dictionary={}
	var triangles: Array[PackedVector3Array]=[]
	var covered:=0
	var overlapped:=0
	var empty:=0
	var max_terrain:=-INF
	var max_mesh:=-INF
	var mesh_point:=Vector2.ZERO
	var all_rows: Array=record.main+record.ramp
	for row: Array in all_rows:
		var spec: Dictionary=Fork.get_spec(row)
		var section_list: Array=data._sample_sections(row,{},false)
		var asph:=SurfaceTool.new()
		var fascia:=SurfaceTool.new()
		asph.begin(Mesh.PRIMITIVE_TRIANGLES)
		fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i: int in section_list.size():
			var sec: Dictionary=section_list[i]
			var v:Vector3=sec.mid
			var station:=Vector2(v.x,v.z).dot(axis)
			if absf(station-mouth)<.003:
				if spec.role==Fork.MAIN:
					main_mouth=sec
				else:
					branch_mouth=sec
			if i==0:
				continue
			var a:=Sections.for_strip(section_list[i-1],sec)
			var b:=Sections.for_strip(sec,section_list[i-1])
			Sections.emit_strip(asph,fascia,a,b,Vector3.ZERO,0.0,.38)
		if section_list.size()>=2:
			var verts: PackedVector3Array=asph.commit().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for i in range(0,verts.size(),3):
				triangles.append(PackedVector3Array([verts[i],verts[i+1],verts[i+2]]))
	_expect(not main_mouth.is_empty() and not branch_mouth.is_empty(),site.id+": missing exact complementary seam")
	if main_mouth.is_empty() or branch_mouth.is_empty():
		return
	_expect(main_mouth.has("fork_before_mouth"),site.id+": missing independent approach seam")
	if not main_mouth.has("fork_before_mouth"):
		return
	var trunk:Dictionary=main_mouth.fork_before_mouth
	var trunk_edge:=_edge_in_direction(trunk,right)
	var branch_near:=_edge_in_direction(branch_mouth,-right)
	var branch_outer:=_edge_in_direction(branch_mouth,right)
	var joined_outer:=_edge_in_direction(main_mouth,right)
	var seam_inner:=trunk_edge.distance_to(branch_near)
	var seam_outer:=joined_outer.distance_to(branch_outer)
	_expect(seam_inner<.025 and seam_outer<.025,site.id+": weld discontinuity")
	var meta:Dictionary=main_mouth.lane_meta
	_expect(int(meta.inventory_lanes)==int(site.through),site.id+": through-lane count")
	_expect(absf(float(meta.paint_span)*2.0-float(site.lane_m)*float(site.through))<.02,site.id+": through-lane width")
	var aux_lanes := int(site.get("aux_lane_count",1))
	_expect(int(meta.merge_aux_count)==aux_lanes and float(meta.merge_gore)>=0.0
		and absf(float(meta.merge_outer_paint)-float(meta.merge_gore)-aux_lanes*float(site.get("aux_lane_m",site.lane_m)))<.025,
		site.id+": independent auxiliary paint outside through lanes")
	var join_station:=Vector2(site.join).dot(axis)
	for x: float in [mouth-.5*shared,mouth+.5*shared,mouth+5.*shared,mouth+15.*shared,
			join_station-.37,join_station+.41]:
		var crossing := _crossing(triangles,x,axis,normal)
		if crossing.x==crossing.y:
			_expect(false,site.id+": no mesh at transverse slice %.2f" % x)
			continue
		for y_index in range(1,ceili((crossing.y-crossing.x)/EDGE_STEP_M)):
			var z:=crossing.x+float(y_index)*EDGE_STEP_M
			if z>=crossing.y or z-crossing.x<.18 or crossing.y-z<.18:
				continue
			var at:=axis*x+normal*z
			var hits:=_hits(triangles,at)
			if hits.is_empty():
				if (x-mouth)*shared>0.0:
					empty+=1
				continue
			covered+=1
			if hits.size()>1:
				overlapped+=1
			var crown := hits[hits.size()-1]
			max_terrain=maxf(max_terrain,float(data.grade.sample(at))-crown)
			var terrain_collision := _terrain_triangle(data.grade,at)-crown
			if terrain_collision>max_mesh:
				max_mesh=terrain_collision
				mesh_point=at
	_expect(covered>=200,site.id+": under-sampled junction")
	_expect(overlapped==0,site.id+": double road collision on transverse slice")
	_expect(empty==0,site.id+": hole in shared carriageway")
	_expect(max_terrain<SURVEY_TERRAIN_LIMIT_M,site.id+": ground blocks a pavement slice")
	_expect(max_mesh<SURVEY_TERRAIN_LIMIT_M,site.id+": interpolated terrain blocks runtime mesh at %s" % mesh_point)
	print("FORK_SITE ",JSON.stringify({"id":site.id,"sampled_pavement":covered,"gaps":empty,
		"duplicate_deck":overlapped,"inside_seam_m":seam_inner,"outside_seam_m":seam_outer,
		"through_m":float(meta.paint_span)*2.0,"max_ground_over_deck_m":max_terrain,"max_mesh_over_deck_m":max_mesh,"max_mesh_point":str(mesh_point)}))


func _check_link(data:RefCounted, a:Dictionary,b:Dictionary, station:float)->void:
	var one := _find_link(data,a.main,station)
	var two := _find_link(data,b.main,station)
	_expect(not one.is_empty() and not two.is_empty(),"Missing continuous auxiliary lane seam")
	if one.is_empty() or two.is_empty():
		return
	var left := Vector2.DOWN
	var outer_m := _edge_in_direction(one,-left).distance_to(_edge_in_direction(two,-left))
	var inner_m := _edge_in_direction(one,left).distance_to(_edge_in_direction(two,left))
	_expect(outer_m<.025 and inner_m<.025 and one.mid.distance_to(two.mid)<.025,
		"Widened roadway narrows or drifts at continuous window seam")
	var lane_a:Dictionary=one.lane_meta
	var lane_b:Dictionary=two.lane_meta
	_expect(lane_a.merge_aux and lane_b.merge_aux and absf(lane_a.merge_outer_paint-lane_b.merge_outer_paint)<.02
		and float(lane_a.merge_outer_paint)>3.0, "Missing continuous auxiliary boundary at shared site seam")
	print("FORK_LINK ",JSON.stringify({"station":station,"inner_m":inner_m,"outer_m":outer_m,
		"aux_m":lane_a.merge_outer_paint}))


func _find_link(data:RefCounted,rows:Array,x:float)->Dictionary:
	for row:Array in rows:
		if absf(float(row[0])-x)>.01 and absf(float(row[2])-x)>.01:
			continue
		for sec:Dictionary in data._sample_sections(row,{},false):
			if absf(float(sec.mid.x)-x)<.01:
				return sec
	return {}


func _check_grade_guards(data:RefCounted, recipe:Dictionary)->void:
	var scope := {}
	var affected: Array=recipe.main+recipe.ramp
	for tile: String in data.roads:
		for row: Array in data.roads[tile]:
			if affected.has(row):
				scope.get_or_add(tile,[]).append(row.slice(0,10))
	var join:Vector2=recipe.site.join
	var key:="%d,%d" % [floori(join.x/256.0),floori(join.y/256.0)]
	var foreign := [join.x,join.y,join.x+31.0,join.y+16.0,1.0,1.0,
		4.0,"Fixture separate tier", "FT","fixture_other_deck"]
	var raised := scope.duplicate(true)
	raised[key].append(foreign.duplicate())
	_expect(Fork.apply(raised)==1 and Fork.get_spec(raised[key][-1]).is_empty(),
		"Other grade at the same XY port was incorrectly claimed")
	var extra := scope.duplicate(true)
	foreign[4]=0.0
	foreign[5]=0.0
	extra[key].append(foreign.duplicate())
	_expect(Fork.apply(extra)==0 and Fork.get_spec(extra[key][0]).is_empty(),
		"An unexpected leg at the same grade was suppressed instead of rejecting the site")
	var bad_tag := scope.duplicate(true)
	var changed:=false
	for row: Array in bad_tag[key]:
		if row[7]!="I-490":
			row[4]=1.0
			changed=true
			break
	_expect(changed and Fork.apply(bad_tag)==0 and Fork.get_spec(bad_tag[key][0]).is_empty(),
		"Mismatched fork grade did not fail closed")


func _terrain_triangle(terrain:RefCounted,p:Vector2)->float:
	var tile:=Vector2i((p/256.0).floor())
	var div:int=terrain.divisions_at(tile)
	var g:Vector2=(p-Vector2(tile)*256.0)*(float(div)/256.0)
	var ix:=clampi(floori(g.x),0,div-1)
	var iz:=clampi(floori(g.y),0,div-1)
	var x:=g.x-ix
	var z:=g.y-iz
	var b:float=terrain.sample_vertex(tile,ix+1,iz,div)
	var c:float=terrain.sample_vertex(tile,ix,iz+1,div)
	if x+z<=1.0:
		return float(terrain.sample_vertex(tile,ix,iz,div))*(1.0-x-z)+b*x+c*z
	return float(terrain.sample_vertex(tile,ix+1,iz+1,div))*(x+z-1.0)+b*(1.0-z)+c*(1.0-x)


func _edge_in_direction(section:Dictionary, right:Vector2)->Vector3:
	var a:Vector3=section.left
	var b:Vector3=section.right
	return a if Vector2(a.x-b.x,a.z-b.z).dot(right)>0.0 else b


func _crossing(faces:Array[PackedVector3Array],station:float,axis:Vector2,normal:Vector2)->Vector2:
	var minimum:=INF
	var maximum:=-INF
	for tri: PackedVector3Array in faces:
		for j in range(3):
			var a:=Vector2(tri[j].x,tri[j].z)
			var k:=(j+1)%3
			var b:=Vector2(tri[k].x,tri[k].z)
			var i:=a.dot(axis)
			var f:=b.dot(axis)
			if station<=minf(i,f) or station>=maxf(i,f):
				continue
			var side:=a.lerp(b,(station-i)/(f-i)).dot(normal)
			minimum=minf(minimum,side)
			maximum=maxf(maximum,side)
	return Vector2(minimum,maximum) if is_finite(minimum) else Vector2.ZERO


func _hits(faces:Array[PackedVector3Array],p:Vector2)->PackedFloat64Array:
	var values:=PackedFloat64Array()
	for tri: PackedVector3Array in faces:
		var a:=Vector2(tri[0].x,tri[0].z)
		var b:=Vector2(tri[1].x,tri[1].z)-a
		var c:=Vector2(tri[2].x,tri[2].z)-a
		var v:=p-a
		var den:=b.cross(c)
		if absf(den)<.00001:
			continue
		var u:=v.cross(c)/den
		var w:=b.cross(v)/den
		if u<=.000003 or w<=.000003 or u+w>=.999997:
			continue
		values.append(tri[0].y*(1.0-u-w)+tri[1].y*u+tri[2].y*w)
	values.sort()
	return values


func _expect(ok:bool, message:String)->void:
	if not ok:
		_failures+=1
		push_error(message)
