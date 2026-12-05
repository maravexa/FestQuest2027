## The West Main / Fitzhugh block only. Widths are illustrative local profiles,
## not a claim about municipal survey dimensions. All points are map meters.
extends RefCounted

const Paint := preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const CurbRamps := preload("res://ff27/scripts/roads/rochester_curb_ramps.gd")
const SourceBinding = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const SIDEWALK_M := 2.1
const CURB_WIDTH_M := 0.17
const CURB_HEIGHT_M := 0.15
const BEVEL_M := 0.38
const GroundFit = preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
const VEHICLE_HALF_WIDTH_M := 4.2
const ROAD_STEP_M := 2.0
const SIDEWALK_STEP_M := 2.15
const END_TAPER_M := 2.6

static func bake(rows: Array, patch: Dictionary, deck_at: Callable, terrain_at: Callable,
		sample_sections:Callable) -> Dictionary:
	if patch.get("cuts",{}).size() != 4:
		return {}
	var arms: Array[Dictionary] = []
	for index: int in patch.cuts:
		var row: Array = rows[index]
		var cut: Dictionary = patch.cuts[index]
		var end := Vector2(float(row[2]),float(row[3])) if cut.from_center else Vector2(float(row[0]),float(row[1]))
		var point: Vector2 = cut.point
		var dir := point.direction_to(end)
		if dir.length_squared() < 0.95 or point.distance_to(end) < 10.0:
			return {}
		arms.append({
			"row": row, "cut":cut, "end_is_b": cut.from_center, "source_length": Vector2(row[0],row[1]).distance_to(Vector2(row[2],row[3])),
			"point": point,"dir": dir,"right": Vector2(-dir.y,dir.x),"length": point.distance_to(end),
			"route": str(row[7]),"angle": fposmod(dir.angle(),TAU),"a_left": cut.left,"a_right": cut.right,
			"corner_left": 0.0,"corner_right": 0.0
		})
	arms.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.angle < b.angle)
	var walks := PackedVector3Array()
	var curb := PackedVector3Array()
	var shoulders := PackedVector3Array()
	var curb_grades := PackedVector3Array()
	var scoring := PackedVector3Array()
	var crossings := PackedVector3Array()
	var tactile:Array[Dictionary]=[]
	var crossing_layouts:Array[Dictionary]=[]
	var corner_count := 0
	for i in range(arms.size()):
		var a: Dictionary = arms[i]
		var b: Dictionary = arms[(i+1)%arms.size()]
		var va := _xz(a.a_right)
		var vb := _xz(b.a_left)
		# Solve from the actual swept walk edge, not a translation of the
		# older asphalt mouth. The width and bevel of each joining ribbon
		# can vary along the cut, especially on authored profiles.
		var sa:=0.0
		var sb:=0.0
		var outer:Variant
		for iteration:int in range(5):
			var edge_a:Vector2=a.point+a.right*(_half_width(a,sa)+SIDEWALK_M)
			var edge_b:Vector2=b.point-b.right*(_half_width(b,sb)+SIDEWALK_M)
			outer=Geometry2D.line_intersects_line(edge_a,a.dir,edge_b,b.dir)
			if outer==null:
				return {}
			sa=a.dir.dot(outer-va)
			sb=b.dir.dot(outer-vb)
			if sa<0.0 or sa>5.5 or sb<0.0 or sb>5.5:
				return {}
		a.corner_right=sa
		b.corner_left=sb
		var ha:=_height(a,sa,deck_at)+CURB_HEIGHT_M
		var hb:=_height(b,sb,deck_at)+CURB_HEIGHT_M
		# Share the exact two outer/inner ribbon vertices. Using the paved
		# edge for this top fan instead overlapped the curb's sloped bevel.
		a.right_outer_height=(ha+hb)*0.5
		b.left_outer_height=(ha+hb)*0.5
		var port_a:=_section(a,sa,sa,a.length-0.12,1.0,deck_at,terrain_at)
		var port_b:=_section(b,sb,sb,b.length-0.12,-1.0,deck_at,terrain_at)
		var inner_a:=a.a_right as Vector3
		var inner_b:=b.a_left as Vector3
		var ring:=PackedVector3Array([
			inner_a+Vector3.UP*0.025,port_a[0],port_a[1],port_b[1],port_b[0],inner_b+Vector3.UP*0.025
		])
		# The two outer vertices converge to one exact corner. Avoid a
		# zero-width duplicate polygon edge in the triangulator.
		if ring[2].distance_to(ring[3])<0.003:
			ring.remove_at(3)
		var flat := PackedVector2Array()
		for p in ring:
			flat.append(_xz(p))
		var triangles := Geometry2D.triangulate_polygon(flat)
		if triangles.size() != (ring.size()-2)*3:
			return {}
		for j in range(0,triangles.size(),3):
			_top(walks,ring[triangles[j]],ring[triangles[j+1]],ring[triangles[j+2]])
		# Join the exposed curb to the same face the approaching strip uses.
		# These triangles are physical, unlike a patch of extra paint.
		_quad(curb_grades,inner_a,port_a[3],port_a[0],ring[0])
		_quad(curb_grades,inner_b,port_b[3],port_b[0],ring[-1])
		_quad(curb,inner_a,port_a[3],port_a[0],ring[0])
		_quad(curb,inner_b,port_b[3],port_b[0],ring[-1])
		_wall(curb,ring[0],ring[-1],0.08)
		corner_count += 1
	for arm:Dictionary in arms:
		var sections:Array=sample_sections.call(arm.row,arm.cut)
		var layout:Dictionary={}
		if sections.size()>=2:
			var at_a:bool=arm.end_is_b
			var sampled:=Paint._approach(sections,at_a)
			var left:=ramp_plateau(arm.corner_left)
			var right:=ramp_plateau(arm.corner_right)
			var centers:=Vector2((left.x+left.y)*0.5,(right.x+right.y)*0.5)
			if not at_a:
				centers=Vector2(centers.y,centers.x)
			# The existing corner control points force different setbacks.
			# Skew the painted corridor toward both pavers; keep it clear of
			# the separately controlled stop line even after a profile edit.
			var half_depth:=minf(0.95,Paint.WEST_MAIN_BAR_M-Paint.BAR_DEPTH_M*0.5-0.10-maxf(centers.x,centers.y))
			layout=CurbRamps.stamp_crossing(crossings,sampled,centers,half_depth,str(arm.row[9]),"authored_west_main")
			if not layout.is_empty():
				crossing_layouts.append(layout)
		_strip(walks,curb,shoulders,curb_grades,scoring,tactile,arm,-1.0,deck_at,terrain_at,not layout.is_empty())
		_strip(walks,curb,shoulders,curb_grades,scoring,tactile,arm,1.0,deck_at,terrain_at,not layout.is_empty())
	return {"walks": walks,"curbs": curb,"shoulders": shoulders,"scoring": scoring,
		"crossings":crossings,"crossing_layouts":crossing_layouts,"tactile":tactile,
		"curb_grades":curb_grades,"corners": corner_count,"arms": arms}



static func _strip(walk: PackedVector3Array, curb: PackedVector3Array, shoulders: PackedVector3Array,
		curb_grades: PackedVector3Array, scoring: PackedVector3Array, tactile:Array[Dictionary],arm: Dictionary, side: float, deck_at: Callable, terrain_at: Callable, has_crossing:bool) -> void:
	var first: float = arm.corner_left if side < 0.0 else arm.corner_right
	var end: float = arm.length-0.12
	var n := maxi(1,ceili((end-first)/SIDEWALK_STEP_M))
	var plateau:=ramp_plateau(first)
	var cuts:Array[float]=[first,end]
	for i in range(1,n):
		cuts.append(lerpf(first,end,float(i)/float(n)))
	for point:float in CurbRamps.split(first,end,plateau) if has_crossing else []:
		if not cuts.has(point):
			cuts.append(point)
	cuts.sort()
	var old := _section(arm,first,first,end,side,deck_at,terrain_at)
	for i in range(1,cuts.size()):
		var station:=cuts[i]
		var previous:=cuts[i-1]
		if station-previous<.001:
			continue
		var lip:=ramp_lip(station,first) if has_crossing else CURB_HEIGHT_M
		var next := _section(arm,station,first,end,side,deck_at,terrain_at,lip)
		if has_crossing and CurbRamps.on_plateau((station+previous)*.5,plateau):
			tactile.append({"quad":CurbRamps.pad(old[0],old[1],next[0],next[1]),"from":previous-plateau.x,
				"to":station-plateau.x,"source_id":str(arm.row[9]),"side":side})
		_quad(walk,old[0],next[0],next[1],old[1])
		_quad(shoulders,old[1],next[1],next[2],old[2])
		# Concrete at the curb bevel and collision come from the same faces.
		_quad(curb_grades,old[3],next[3],next[0],old[0])
		_quad(curb,old[3],next[3],next[0],old[0])
		# Color and a narrow raised edge cap keep the boundary distinct from
		# the road and poured-concrete slabs without introducing wheel collision.
		var band_a: Vector3 = old[0].move_toward(old[1],CURB_WIDTH_M)+Vector3.UP*0.006
		var band_b: Vector3 = next[0].move_toward(next[1],CURB_WIDTH_M)+Vector3.UP*0.006
		_quad(curb,old[0]+Vector3.UP*0.006,next[0]+Vector3.UP*0.006,band_b,band_a)
		if i < cuts.size()-1 and not CurbRamps.on_plateau(station,plateau):
			var lo: Vector3 = band_b+(next[1]-next[0]).normalized()*0.08
			var hi: Vector3 = next[1]+Vector3.UP*0.008
			var along := _xyz(arm.dir*0.037,0.0)
			_quad(scoring,lo-along,lo+along,hi+along,hi-along)
		old = next


static func ramp_plateau(first:float)->Vector2:
	var start:=maxf(first+.85,CurbRamps.range_for(1.1,3.25).x)
	return Vector2(start,start+CurbRamps.PAD_WIDTH_M)


static func ramp_lip(station:float,first:float)->float:
	return lerpf(CURB_HEIGHT_M,CurbRamps.lip_at(station,ramp_plateau(first),CURB_HEIGHT_M),smoothstep(first,first+.85,station))


static func _section(arm: Dictionary, at: float, start: float, end: float, side: float,
		deck_at: Callable, terrain_at: Callable,nominal_lip:float=CURB_HEIGHT_M) -> Array[Vector3]:
	var outer_side: Vector2 = arm.right*side
	var inner: Vector2 = arm.point+arm.dir*at+outer_side*_half_width(arm,at)
	var factor := smoothstep(0.0,END_TAPER_M,end-at)
	var lip := nominal_lip*factor
	var base := _height(arm,at,deck_at)
	var width := SIDEWALK_M*factor
	var rim := inner+outer_side*width
	var outer_y := base+lip
	if is_equal_approx(at,start):
		outer_y = arm.left_outer_height if side < 0.0 else arm.right_outer_height
	var back := _xyz(rim,outer_y)
	var fade := factor*smoothstep(0.0,1.1,at-start)
	var toe := GroundFit.fitted_edge(back,outer_side,terrain_at,fade)[1] if fade>0.03 else back
	return [_xyz(inner+outer_side*BEVEL_M*factor,base+lip),back,toe,_xyz(inner,base)]


## Keep the actual in-game path clear where an authored lamp predates its ramp.
## A returned point is supported by the same top triangles as the sidewalk.
static func clear_fixture(streetscape:Dictionary,base:Vector3)->Vector3:
	var pads:Array=streetscape.get("tactile",[])
	var position:=_xz(base)
	var impacted:=PackedVector3Array()
	for p:Dictionary in pads:
		if _pad_distance(position,p.quad)<.36:
			impacted=p.quad
			break
	if impacted.is_empty():
		return base
	var along:=_xz(impacted[3]-impacted[0]).normalized()
	var back:=_xz(impacted[1]-impacted[0]).normalized()
	var walks:PackedVector3Array=streetscape.walks
	for displacement:float in [.8,1.05,1.35,1.7,2.05,2.45]:
		# Prefer a sidewalk shoulder along the curb rather than pushing a
		# post sideways into the width pedestrians use for the crossing.
		for offset:Vector2 in [along*displacement,-along*displacement,
				-along*displacement+back*.18,along*displacement+back*.18]:
			var p:=position+offset
			if pads.any(func(other:Dictionary)->bool: return _pad_distance(p,other.quad)<.38):
				continue
			var height:=_walk_height(walks,p)
			if not is_finite(height):
				continue
			if [along*.19,-along*.19,back*.19,-back*.19].all(
					func(delta:Vector2)->bool: return is_finite(_walk_height(walks,p+delta))):
				return _xyz(p,height)
	return base


static func _pad_distance(p:Vector2,points:PackedVector3Array)->float:
	var poly:=PackedVector2Array()
	for corner:Vector3 in points:
		poly.append(_xz(corner))
	if Geometry2D.is_point_in_polygon(p,poly):
		return 0.0
	var nearest:=INF
	for i in poly.size():
		nearest=minf(nearest,p.distance_to(Geometry2D.get_closest_point_to_segment(p,poly[i],poly[(i+1)%poly.size()])))
	return nearest


static func _walk_height(surface:PackedVector3Array,p:Vector2)->float:
	for i in range(0,surface.size(),3):
		var a:=surface[i]
		var b:=surface[i+1]
		var c:=surface[i+2]
		var edge1:=_xz(b-a)
		var edge2:=_xz(c-a)
		var v:=p-_xz(a)
		var area:=edge1.cross(edge2)
		if absf(area)<0.001: continue
		var beta:=v.cross(edge2)/area
		var gamma:=edge1.cross(v)/area
		if minf(beta,gamma)>=-.001 and beta+gamma<=1.001:
			return a.y+(b.y-a.y)*beta+(c.y-a.y)*gamma
	return NAN


static func _half_width(arm: Dictionary, station: float) -> float:
	var to_end: float = (arm.length - station) / arm.source_length
	return SourceBinding.half_width_at(arm.row, 1.0-to_end if arm.end_is_b else to_end)


static func _height(arm: Dictionary, station: float, deck_at: Callable) -> float:
	return deck_at.call(arm.point+arm.dir*station,0.0,arm.route)


static func _quad(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_top(out,a,b,c)
	_top(out,a,c,d)


static func _top(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	var y := (b-a).cross(c-a).y
	if absf(y) < 0.00001:
		return
	out.append_array(PackedVector3Array([a,b,c] if y < 0.0 else [a,c,b]))


static func _wall(out: PackedVector3Array, a: Vector3, b: Vector3, drop: float) -> void:
	var off := Vector3.UP*drop
	out.append_array(PackedVector3Array([a,b,a-off,b,b-off,a-off]))


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)


static func _xyz(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x,y,p.y)
