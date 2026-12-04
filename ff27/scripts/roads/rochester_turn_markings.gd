## Road paint drawn on the same crowned mesh facets as vehicle collision.
## No layers on bridges or arbitrary crossroads, no decals/count per lane.
extends RefCounted

const Layout = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Profiles = preload("res://ff27/scripts/roads/rochester_turn_marking_profiles.gd")
const Finish = preload("res://ff27/scripts/roads/rochester_turn_marking_paint.gdshader")
const WEST_MAIN_BAR_M := 4.72
const SOUTH_BAR_M := 5.15
const BAR_DEPTH_M := 0.45
const SURFACE_LIFT_M := 0.013
const ARROW_SIZE_M := Vector2(1.55,4.10)
const WEST_MAIN_CROSSWALK_END_M := 3.25
const SOUTH_ARROW_STATIONS_M := [11.25,28.3]
static var _paint: ShaderMaterial


static func mount(root: Node3D, rows: Array, cuts: Dictionary, sample_sections: Callable,
		topology: RefCounted) -> void:
	var output := plan(rows,cuts,sample_sections,topology)
	if output.faces.is_empty():
		return
	var ts := SurfaceTool.new()
	ts.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0,output.faces.size(),3):
		var a: Vector3 = output.faces[i]
		var b: Vector3 = output.faces[i+1]
		var c: Vector3 = output.faces[i+2]
		var normal := -(b-a).cross(c-a).normalized()
		for p: Vector3 in [a,b,c]:
			ts.set_normal(normal)
			ts.add_vertex(p-root.position)
	ts.index()
	var node := MeshInstance3D.new()
	node.name = "RochesterTurnMarkings"
	node.mesh = ts.commit()
	if _paint == null:
		_paint = ShaderMaterial.new()
		_paint.shader = Finish
		_paint.set_shader_parameter("aggregate", Layout.Aggregate)
	node.material_override = _paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.set_meta("marking_approaches",output.approaches)
	root.add_child(node)


## Preserve the ordinary pavement material and clip its dash mask at the
## authored stop line. The shader's current physical fade crosses 0.4625.
## There is no extra draw/shader variant across the rest of the city.
static func limit_stripes(row: Array, sections: Array, topology: RefCounted) -> void:
	if sections.size()<2 or not Profiles.south_junction(row,topology):
		return
	var approach := _approach(sections,false)
	for entry: Dictionary in approach.elements:
		var gate := clampf(0.4625+(float(entry.s)-SOUTH_BAR_M-0.04)/32.0,0.0,1.0)
		entry.section.paint_clearance = minf(gate,float(entry.section.get("paint_clearance",1.0)))


static func plan(rows: Array, cuts: Dictionary, sample_sections: Callable, topology: RefCounted) -> Dictionary:
	var output := {"faces":PackedVector3Array(),"approaches":[]}
	for i in rows.size():
		var row: Array = rows[i]
		var is_south := Profiles.south_junction(row,topology)
		var west_cut: Dictionary = cuts.get(i,{})
		if west_cut.is_empty() and not is_south:
			continue
		if absf(float(row[4]))>0.01 or absf(float(row[5]))>0.01 				or (row.size()>10 and row[10] is Dictionary and row[10].get("control_markings",true)==false):
			continue
		var at_a: bool = west_cut.get("from_center",false)
		var raw_sections: Array = sample_sections.call(row,west_cut)
		if raw_sections.size()<2:
			continue
		var sampled := _approach(raw_sections,at_a)
		var bar := SOUTH_BAR_M if is_south else WEST_MAIN_BAR_M
		if float(sampled.length)<bar+0.5:
			continue
		var mid := _frame_at(sampled,bar)
		var spans := Layout.inbound_lane_spans(row,at_a,float(mid.width))
		if spans.size()!=(2 if is_south else 1):
			continue
		var marks := {"source_id":str(row[9]), "approach":"south_east_broad" if is_south else "west_main",
			"bar_station":bar, "marked_lanes":spans.size(), "travel":-mid.out,
			"left_turn":[], "straight_right":[], "bars":[], "mouth":sampled.elements[0].section.mid}
		for lane in spans.size():
			var span := spans[lane]
			# Same-direction lanes share a single stop bar through their seam.
			# Allow a small gap to the curb/centerline, not to the neighboring
			# approach lane. Never cross the crown onto opposing traffic.
			var lo := span.x if lane>0 else lerpf(span.x,span.y,0.045)
			var hi := span.y if lane+1<spans.size() else lerpf(span.y,span.x,0.045)
			var box := PackedVector2Array([
				Vector2(lo,bar-BAR_DEPTH_M*0.5),Vector2(hi,bar-BAR_DEPTH_M*0.5),
				Vector2(hi,bar+BAR_DEPTH_M*0.5),Vector2(lo,bar+BAR_DEPTH_M*0.5)
			])
			if _stamp(output.faces,sampled,box):
				marks.bars.append(_point_at(sampled,Vector2((lo+hi)*0.5,bar)))
			if not is_south:
				continue
			var kind: String = Profiles.SOUTH_TURNS[lane]
			for anchor: float in SOUTH_ARROW_STATIONS_M:
				if float(sampled.length) < anchor+ARROW_SIZE_M.y*0.52:
					continue
				var local_width: float = _frame_at(sampled,anchor).width
				var range_: Vector2 = Layout.inbound_lane_spans(row,at_a,local_width)[lane]
				var within := (range_.x+range_.y)*0.5
				var arrow := PackedVector2Array()
				# Lateral texture coordinates always follow the original source
				# row; mirror x when entering the source's first endpoint.
				for point: Vector2 in _outline(kind):
					arrow.append(Vector2(within+point.x*ARROW_SIZE_M.x*(-1.0 if at_a else 1.0),
						anchor-point.y*ARROW_SIZE_M.y))
				if _stamp(output.faces,sampled,arrow):
					marks["left_turn" if kind=="left" else "straight_right"].append(_point_at(sampled,Vector2(within,anchor)))
		if not marks.bars.is_empty():
			output.approaches.append(marks)
	return output


static func _outline(kind: String) -> PackedVector2Array:
	var straight := PackedVector2Array([Vector2(-0.10,-0.48),Vector2(0.10,-0.48),Vector2(0.10,0.19),
		Vector2(0.29,0.19),Vector2(0.0,0.49),Vector2(-0.29,0.19),Vector2(-0.10,0.19)])
	var left := PackedVector2Array([Vector2(-0.10,-0.48),Vector2(0.10,-0.48),Vector2(0.10,0.06),
		Vector2(0.04,0.23),Vector2(-0.24,0.32),Vector2(-0.24,0.47),Vector2(-0.53,0.24),
		Vector2(-0.24,0.01),Vector2(-0.24,0.16),Vector2(-0.11,0.12),Vector2(-0.10,0.04)])
	if kind=="left":
		return left
	if kind=="through_right":
		var mirrored := PackedVector2Array()
		for p in left:
			mirrored.append(Vector2(-p.x,p.y-0.08))
		var union := Geometry2D.merge_polygons(straight,mirrored)
		return union[0] if union.size()==1 else straight
	return straight


static func _approach(sections: Array, at_a: bool) -> Dictionary:
	var order := sections.duplicate()
	if not at_a:
		order.reverse()
	var elements: Array[Dictionary] = []
	var length := 0.0
	for i in order.size():
		if i>0:
			length += _xz(order[i-1].mid).distance_to(_xz(order[i].mid))
		elements.append({"section":order[i],"s":length})
	return {"elements":elements,"length":length,"reversed":not at_a}


static func _frame_at(sampled: Dictionary, station: float) -> Dictionary:
	var items: Array = sampled.elements
	for i in range(1,items.size()):
		if station<=float(items[i].s)+0.0001:
			var a: Dictionary = items[i-1].section
			var b: Dictionary = items[i].section
			var f := clampf(inverse_lerp(float(items[i-1].s),float(items[i].s),station),0.0,1.0)
			return {"a":a,"b":b,"t":f,"width":lerpf(a.width,b.width,f),"out":_xz(a.mid).direction_to(_xz(b.mid))}
	return {}


static func _point_at(sampled: Dictionary, local: Vector2) -> Vector3:
	var frame := _frame_at(sampled,local.y)
	if frame.is_empty() or local.y<0.0 or absf(local.x)>float(frame.width)+0.0002:
		return Vector3.INF
	var a: Dictionary = frame.a
	var b: Dictionary = frame.b
	var interpolation: float = frame.t
	var half := maxf(0.1,float(frame.width))
	var x := clampf(absf(local.x)/half,0.0,1.0)
	# Same diagonal as emit_strip: half on positive UV -> edge->center and
	# half on negative UV -> center->edge. Test barycentric in world X/Z.
	var start_edge: Vector3 = a.left if local.x>=0.0 else a.right
	var end_edge: Vector3 = b.left if local.x>=0.0 else b.right
	var start_mid: Vector3 = a.mid
	var end_mid: Vector3 = b.mid
	var at: Vector3 = start_mid.lerp(end_mid,interpolation).lerp(start_edge.lerp(end_edge,interpolation),x)
	var original_reversed: bool = sampled.reversed
	var diagonal_mid_a: bool = (local.x>=0.0) != original_reversed
	var corners := [start_mid,start_edge,end_edge,end_mid] if diagonal_mid_a else [start_edge,start_mid,end_mid,end_edge]
	for tri: Array in [[corners[0],corners[1],corners[2]],[corners[0],corners[2],corners[3]]]:
		var p0: Vector2 = _xz(tri[0])
		var p1: Vector2 = _xz(tri[1])
		var p2: Vector2 = _xz(tri[2])
		var area := (p1-p0).cross(p2-p0)
		if absf(area)<0.0001:
			continue
		var q := _xz(at)-p0
		var t := q.cross(p2-p0)/area
		var u := (p1-p0).cross(q)/area
		if t>=-0.0001 and u>=-0.0001 and t+u<=1.0001:
			at.y=float(tri[0].y)*(1.0-t-u)+float(tri[1].y)*t+float(tri[2].y)*u
			return at+Vector3.UP*SURFACE_LIFT_M
	return Vector3.INF


static func _stamp(out: PackedVector3Array, sampled: Dictionary, poly: PackedVector2Array) -> bool:
	var ids := Geometry2D.triangulate_polygon(poly)
	if ids.is_empty():
		return false
	var previous := out.size()
	for i in range(0,ids.size(),3):
		if not _triangle(out,sampled,poly[ids[i]],poly[ids[i+1]],poly[ids[i+2]],0):
			out.resize(previous)
			return false
	return out.size()>previous


static func _triangle(out: PackedVector3Array,sampled: Dictionary,a: Vector2,b: Vector2,c: Vector2,depth: int) -> bool:
	var longest := maxf(a.distance_squared_to(b),maxf(b.distance_squared_to(c),c.distance_squared_to(a)))
	if depth<4 and longest>0.75*0.75:
		var ab := (a+b)*0.5
		var bc := (b+c)*0.5
		var ca := (c+a)*0.5
		return _triangle(out,sampled,a,ab,ca,depth+1) and _triangle(out,sampled,ab,b,bc,depth+1) 			and _triangle(out,sampled,ca,bc,c,depth+1) and _triangle(out,sampled,ab,bc,ca,depth+1)
	var p := _point_at(sampled,a)
	var q := _point_at(sampled,b)
	var r := _point_at(sampled,c)
	if p==Vector3.INF or q==Vector3.INF or r==Vector3.INF:
		return false
	var winding := (q-p).cross(r-p).y
	if absf(winding)>0.000001:
		out.append_array(PackedVector3Array([p,q,r] if winding<0.0 else [p,r,q]))
	return true


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)
