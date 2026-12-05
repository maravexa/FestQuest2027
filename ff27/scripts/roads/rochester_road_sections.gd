## Road surfaces in world metres. Render/collision consume the same vertex positions.
## Crown heights are representative, not design/survey data for an individual street.
extends RefCounted

const Horizontal = preload("res://ff27/scripts/roads/road_horizontal_reference.gd")
const TurnMarkings = preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const Junction = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const SpeedPolicy = preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const HighwayLanes = preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const MotorwayFork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const FinishKit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const RATE := 0.020
const MAX_BEND_SHIFT := 0.64
const PILOT_CROSSING_FLAT_M := 5.5

static func sample(row: Array, top: RefCounted, network: RefCounted, deck: Callable, sta: Vector2,
		pilot: Dictionary, with_shading: bool=true, horizontal:Dictionary={}) -> Array:
	var a := Vector2(row[0],row[1])
	var b := Vector2(row[2],row[3])
	var length := a.distance_to(b)
	if length <= 0.06:
		return []
	var dir := a.direction_to(b)
	var normal := Vector2(-dir.y,dir.x)
	var net_cuts: Dictionary = network.endpoints.get(row,{})
	var entry: Dictionary = net_cuts.get(true,{})
	var exit: Dictionary = net_cuts.get(false,{})
	var first := float(entry.get("t",0.0))
	var last := float(exit.get("t",1.0))
	if not pilot.is_empty():
		var t := clampf((pilot.point-a).dot(dir)/length,0.0,1.0)
		if pilot.from_center:
			first=t
		else:
			last=t
	var fork := MotorwayFork.get_spec(row)
	var reference:=horizontal if pilot.is_empty() and (fork.is_empty() or bool(fork.get("site",{}).get("preserve_reference",false))) else {}
	if not fork.is_empty():
		var trimmed := MotorwayFork.trim(row,fork,first,last)
		first=trimmed.x
		last=trimmed.y
	if (last-first)*length<0.05:
		return []
	var ends := [top.port(row,true),top.port(row,false)]
	var lat0: Vector2 = ends[0].lateral if ends[0].kind=="through" and first==0.0 else normal
	var lat1: Vector2 = ends[1].lateral if ends[1].kind=="through" and last==1.0 else normal
	var w := float(row[6])
	var w0 := float(ends[0].width) if ends[0].kind=="through" and first==0.0 else w
	var w1 := float(ends[1].width) if ends[1].kind=="through" and last==1.0 else w
	# A paired grade comes from one deterministic height at the shared terminal.
	# Both arms use the same height even if a named, hand-shaped bridge ends here.
	var start_y := _terminal_height(ends[0],deck) if first==0.0 and ends[0].kind=="through" else INF
	var end_y := _terminal_height(ends[1],deck) if last==1.0 and ends[1].kind=="through" else INF
	var correction_a:=start_y-float(deck.call(a,row[4],row[7])) if is_finite(start_y) else 0.0
	var correction_b:=end_y-float(deck.call(b,row[5],row[7])) if is_finite(end_y) else 0.0
	var n := maxi(1,ceili((last-first)*length/(2.0 if not pilot.is_empty() else 4.8)))
	var result: Array = []
	var inventory := HighwayLanes.has(row) and pilot.is_empty()
	var freeway := SpeedPolicy.road_class(row)=="freeway" and pilot.is_empty()
	var curve_a := _freeway_port(ends[0],row,dir,true,top) if freeway and first==0.0 else Vector2.ZERO
	var curve_b := _freeway_port(ends[1],row,dir,false,top) if freeway and last==1.0 else Vector2.ZERO
	var sample_stations:=PackedFloat64Array()
	for i in range(n+1):
		sample_stations.append(lerpf(first,last,float(i)/n))
	if inventory:
		sample_stations.append_array(HighwayLanes.seams_in(row,first,last))
	if not fork.is_empty():
		sample_stations.append_array(MotorwayFork.stations(row,fork,first,last))
	if not reference.is_empty():
		sample_stations.append_array(Horizontal.native_stations(reference,first,last))
	if inventory or not fork.is_empty() or not reference.is_empty():
		sample_stations.sort()
	var span := (last-first)*length
	var city := FinishKit.city_marking_clearance(row)
	var pilot_a := not pilot.is_empty() and bool(pilot.from_center)
	var pilot_b := not pilot.is_empty() and not bool(pilot.from_center)
	# Along-road, not per-fragment: a junction mouth can fall centimetres
	# before a tile seam. Recovering the whole crown on that sliver produces
	# a steep physical lip even with a perfectly smooth centerline profile.
	var crown_a := 0.0 if net_cuts.has(true) else _distance_to_flat_port(row,true,top,network,ends[0])
	var crown_b := 0.0 if net_cuts.has(false) else _distance_to_flat_port(row,false,top,network,ends[1])
	var buffer_a := maxf(_paint_buffer(pilot_a, city, net_cuts.has(true), ends[0], w),
		float(entry.get("active_transportation_paint_buffer_m",0.0)))
	var buffer_b := maxf(_paint_buffer(pilot_b, city, net_cuts.has(false), ends[1], w),
		float(exit.get("active_transportation_paint_buffer_m",0.0)))
	for k in range(sample_stations.size()):
		var t := sample_stations[k]
		if k>0 and absf(t-sample_stations[k-1])<0.000005:
			continue
		var u := (t-first)/(last-first)
		var at_a := t<=first+0.000005
		var at_b := t>=last-0.000005
		var p := a.lerp(b,t)
		var source_p:=p
		var frame:=Horizontal.at_native(reference,t)
		var from_a := span*u
		var from_b := span*(1.0-u)
		# Give long straights actual endpoint stations for width and crown transitions.
		# Small Hermite offsets smooth shallow GIS bends without crossing city setbacks.
		var bend0 := _bend(dir,lat0,from_a,minf(span*0.48,5.0),normal)
		var bend1 := _bend(dir,lat1,from_b,minf(span*0.48,5.0),normal)
		var bend := Vector2(bend0.x-bend1.x,bend0.y+bend1.y)
		if freeway:
			# Cubic tangent interpolation spans the chord, not a 5 m kink.
			# Saturate smoothly inside the existing pavement/terrain footprint.
			var delta := span*u*(1.0-u)*((1.0-u)*curve_a.x-u*curve_b.x)
			var offset := tanh(delta/.90)
			var deriv := curve_a.x*(1.0-4*u+3*u*u)+curve_b.x*(3*u*u-2*u)
			bend=Vector2(.90*offset,deriv*(1.0-offset*offset))
		p+=normal*bend.x
		var sloped_dir := (dir+normal*bend.y).normalized()
		if not frame.is_empty():
			p=frame.position
			sloped_dir=frame.tangent
		var lateral := Vector2(-sloped_dir.y,sloped_dir.x)
		var section_width := Junction.half_width_at(row,t)
		var blend_a := 1.0-smoothstep(0.0,minf(span*0.5,7.5),from_a)
		var blend_b := 1.0-smoothstep(0.0,minf(span*0.5,7.5),from_b)
		section_width=lerpf(lerpf(section_width,w0,blend_a),w1,blend_b)
		var side := lateral*lerpf(1.0,lat0.length(),blend_a)*lerpf(1.0,lat1.length(),blend_b)
		if at_a:
			side=lat0
		elif at_b:
			side=lat1
		if not frame.is_empty():
			# The certified tangent sets both paved edges at the same point.
			# Explicit authored junction mouths still win below.
			side=lateral
		var level := lerpf(row[4],row[5],t)
		var h := float(deck.call(source_p if not frame.is_empty() else p,level,row[7]))
		h+=correction_a*blend_a+correction_b*blend_b
		var lane_data:=HighwayLanes.sample(row,t,first,last) if inventory else {}
		var pos_width:=float(lane_data.get("pos_m",section_width))
		var neg_width:=float(lane_data.get("neg_m",section_width))
		if inventory:
			# Miter magnitude is shared by the existing exact-grade endpoint
			# topology; extents themselves come from the directional inventory.
			section_width=(pos_width+neg_width)*0.5
		var crown := RATE*section_width
		if pilot.is_empty():
			crown*=smoothstep(0.,5.5,minf(from_a+crown_a,from_b+crown_b))
		else:
			if net_cuts.has(true) or ends[0].kind=="junction" or ends[0].kind=="ambiguous" or pilot_a:
				var hold := PILOT_CROSSING_FLAT_M if pilot_a else 0.0
				var feather := hold+5.5
				if not net_cuts.has(false) and not pilot_b and ends[1].kind=="through":
					# Short trimmed GIS rows must restore the same crown as
					# the neighboring through edge by their shared endpoint.
					hold=minf(hold,span*0.7)
					feather=minf(feather,span)
				crown*=smoothstep(hold,feather,from_a)
			if net_cuts.has(false) or ends[1].kind=="junction" or ends[1].kind=="ambiguous" or pilot_b:
				var hold := PILOT_CROSSING_FLAT_M if pilot_b else 0.0
				var feather := hold+5.5
				if not net_cuts.has(true) and not pilot_a and ends[0].kind=="through":
					hold=minf(hold,span*0.7)
					feather=minf(feather,span)
				crown*=smoothstep(hold,feather,from_b)
		var center := Vector3(p.x,h,p.y)
		var off := Vector3(side.x,0.0,side.y)
		var left := center+off*pos_width
		var right := center-off*neg_width
		if freeway:
			# Rotate the cross-section without lifting the centerline. At shared
			# ports this is orientation invariant; merges approach flat.
			var bank := lerpf(curve_a.y,curve_b.y,smoothstep(0.0,1.0,u))
			left.y+=bank*pos_width
			right.y-=bank*neg_width
		if (pilot_a and at_a) or (pilot_b and at_b):
			left=pilot.right if pilot_a else pilot.left
			right=pilot.left if pilot_a else pilot.right
			center=(left+right)*0.5
		elif (at_a and entry.has("mouth_left")) or (at_b and exit.has("mouth_left")):
			var exact := entry if at_a else exit
			left=exact.mouth_left
			right=exact.mouth_right
			center=(left+right)*0.5
		var normals := PackedVector3Array()
		if with_shading and FinishKit.eligible_walk(row):
			var base := street_shading_normal(Vector2(center.x,center.z),float(level),str(row[7]),deck)
			var tilt := Vector3(side.x,0.0,side.y).normalized()*crown/maxf(0.1,section_width)
			normals = PackedVector3Array([(base+tilt).normalized(),base,(base-tilt).normalized()])
		if inventory:
			# Codes are constant within a triangle pair; only continuous
			# shoulder/crown coordinates are interpolated by the renderer.
			var next_i:=mini(k+1,sample_stations.size()-1)
			while next_i+1<sample_stations.size() and absf(sample_stations[next_i]-t)<0.000005:
				next_i+=1
			lane_data["strip_code"]=HighwayLanes.paint_code_at(row,(t+sample_stations[next_i])*0.5,t,sample_stations[next_i],first,last)
		var paint_station:float=float(frame.station_m) if not frame.is_empty() else lerpf(sta.x,sta.y,t)
		var station := {"left":left,"right":right,"mid":center+Vector3.UP*crown,"shading":normals,
			"lane_meta":lane_data,"paint_clearance":minf(_paint_clearance(from_a,buffer_a),_paint_clearance(from_b,buffer_b)),
			"width":section_width,"station":paint_station,"level":level,
			"trimmed_a":net_cuts.has(true),"trimmed_b":net_cuts.has(false),
			"opening_a":net_cuts.has(true) or ends[0].degree>=3 or ends[0].kind=="ambiguous",
			"opening_b":net_cuts.has(false) or ends[1].degree>=3 or ends[1].kind=="ambiguous"}
		if not fork.is_empty():
			MotorwayFork.section(row,fork,t,station,deck)
		result.append(station)
	if pilot.is_empty() and reference.is_empty() and fork.is_empty() and top.ordinary_edge_fit != null:
		top.ordinary_edge_fit.apply(row, result)
	return result

## Measure only the 5.5m crown feather, across reciprocal same-tier
## through-ports. Never borrow a neighboring parallel/overpassing road.
static func _distance_to_flat_port(row:Array, start:bool, top:RefCounted, network:RefCounted, initial:Dictionary)->float:
	var walked:=0.0
	var edge:=row
	var at_start:=start
	# Positive edge lengths normally terminate after one hop. Explicit
	# budget also bounds malformed/proposed mod loops at boot and runtime.
	for hop:int in 24:
		var port:Dictionary=initial if hop==0 else top.port(edge,at_start)
		if port.kind=="junction" or port.kind=="ambiguous":return walked
		if port.kind!="through":return INF
		var next:Array=[];var forward:=true
		for leg:Dictionary in port.legs:
			if leg.row!=edge:
				next=leg.row;forward=leg.start;break
		if next.is_empty():return INF
		var cuts:Dictionary=network.endpoints.get(next,{})
		if cuts.has(forward):return walked
		var length:=Vector2(next[0],next[1]).distance_to(Vector2(next[2],next[3]))
		if cuts.has(not forward):
			var t:=float(cuts[not forward].get("t",0.0))
			return walked+length*(t if forward else 1.-t)
		walked+=length
		if walked>=5.5:return INF
		edge=next;at_start=not forward
	return INF

static func _paint_buffer(pilot: bool, city: bool, trimmed: bool, terminal: Dictionary, width: float) -> float:
	if pilot:
		return TurnMarkings.WEST_MAIN_BAR_M # Keep lane stripes out of the whole skewed zebra.
	if not city:
		return 0.0
	if trimmed:
		return 0.55 # accepted junction has its own unmarked polygon and clear apron
	if terminal.degree >= 3:
		return width+1.0 # untrimmed fallback arm: avoid visible crossing stripes
	return 0.0


static func _paint_clearance(distance: float, buffer: float) -> float:
	if buffer <= 0.0:
		return 1.0
	# Shift the single interpolation threshold to the appropriate physical point.
	# Keep values linear across the first full 4.8 m section so the gap cannot
	# be shortened by vertex clamping before it reaches the shader.
	return clampf(0.4625+(distance-buffer)/32.0,0.0,1.0)


static func _bend(dir:Vector2,lateral:Vector2,d:float,extent:float,n:Vector2)->Vector2:
	if extent<0.1 or d>=extent:
		return Vector2.ZERO
	var tangent:=Vector2(lateral.y,-lateral.x).normalized()
	if tangent.dot(dir)<0.94:
		return Vector2.ZERO # explicit miter for sharp source bends
	var slope:=clampf(tangent.dot(n)/maxf(0.9,tangent.dot(dir)),-MAX_BEND_SHIFT/extent*4.0,MAX_BEND_SHIFT/extent*4.0)
	var u:=d/extent
	return Vector2(slope*d*(1.0-u)*(1.0-u),slope*(1.0-u)*(1.0-3.0*u))

## Return tangent slope in the chord frame and positive-lateral crossfall.
## Curvature uses actual neighbouring chord lengths, not a relative tier or
## posted speed. This is a game surface policy, not a DOT certification.
static func _freeway_port(port:Dictionary,row:Array,dir:Vector2,start:bool,top:RefCounted)->Vector2:
	if port.kind!="through" or port.legs.size()!=2:
		return Vector2.ZERO
	var other:Dictionary={};var own:Dictionary={}
	for leg:Dictionary in port.legs:
		if str(leg.route)!=str(row[7]):
			return Vector2.ZERO
		if leg.row!=row:
			other=leg
		else:
			own=leg
	if other.is_empty():
		return Vector2.ZERO
	var old := Vector2(other.direction)
	var incoming := -old if start else dir
	var outgoing := dir if start else old
	var angle := incoming.angle_to(outgoing)
	if absf(angle)>deg_to_rad(42.0):
		return Vector2.ZERO # a ramp merge, cusp or ambiguous source corner
	var own_len:=Vector2(row[0],row[1]).distance_to(Vector2(row[2],row[3]))
	var other_len:=float(other.length)
	var arc_len:=maxf(1.0,own_len+other_len)
	var curvature:=2.0*sin(angle)/maxf(1.0,(incoming*(other_len if start else own_len)+outgoing*(own_len if start else other_len)).length())
	# Tile splits are file boundaries, not physical banking stations. A
	# 1m chord between two supported carriageway chords used to reverse
	# the bank across just that metre. All ends in that short run use
	# the same two stable geometric arms, including from the next tile.
	if own_len<5.0 or other_len<5.0:
		var prior:=_stable_bank_arm(other if start else own,top,str(row[7]))
		var following:=_stable_bank_arm(own if start else other,top,str(row[7]))
		curvature=0.0
		if not prior.is_zero_approx() and not following.is_zero_approx():
			var turn:=(-prior).angle_to(following)
			if absf(turn)<=deg_to_rad(42.0):
				curvature=2.0*sin(turn)/maxf(1.0,(following-prior).length())
	var local_angle := angle*own_len/arc_len*(-1.0 if start else 1.0)
	# 0–4% representative roll, distinct from the NYSDOT maximum bound.
	var bank := -signf(curvature)*.04*smoothstep(.00055,.0035,absf(curvature))
	return Vector2(tan(local_angle),bank)


static func _stable_bank_arm(seed:Dictionary,top:RefCounted,route:String)->Vector2:
	var arm:=seed
	for hop:int in 12:
		if arm.is_empty():return Vector2.ZERO
		if float(arm.length)>=5.0:return Vector2(arm.direction)*float(arm.length)
		var edge:Array=arm.row;var p:Dictionary=top.port(edge,not bool(arm.start))
		if p.kind!="through":return Vector2.ZERO
		arm={}
		for candidate:Dictionary in p.legs:
			if candidate.row!=edge and str(candidate.route)==route:
				arm=candidate;break
	return Vector2.ZERO

static func _terminal_height(port:Dictionary,deck:Callable)->float:
	var h:=-INF
	for leg:Dictionary in port.legs:
		h=maxf(h,float(deck.call(port.point,port.grade,leg.route)))
	return h

# Lighting follows the continuous underlying alignment rather than each
# individual tessellation face. The shared up-axis at the crown softens its
# lighting break without modifying actual crown heights or wheel collision.
static func street_shading_normal(p: Vector2,level: float,route: String,deck: Callable) -> Vector3:
	const D := 2.0
	var dx := float(deck.call(p+Vector2(D,0),level,route))-float(deck.call(p-Vector2(D,0),level,route))
	var dz := float(deck.call(p+Vector2(0,D),level,route))-float(deck.call(p-Vector2(0,D),level,route))
	return Vector3(-dx,2.0*D,-dz).normalized()


static func for_strip(station: Dictionary, other: Dictionary) -> Dictionary:
	var before: Dictionary = station.get("fork_before_mouth",{})
	if not before.is_empty():
		var delta:Vector3 = other.mid-station.mid
		if Vector2(delta.x,delta.z).dot(station.fork_axis)<0.0:
			return before
	return station


static func emit_strip(tool:SurfaceTool,fascia:SurfaceTool,old:Dictionary,fresh:Dictionary,shift:Vector3,code:float,thick:float)->void:
	var a:Array[Vector3]=[old.left-shift,old.mid-shift,old.right-shift]
	var b:Array[Vector3]=[fresh.left-shift,fresh.mid-shift,fresh.right-shift]
	var inventory:Dictionary=old.get("lane_meta",{})
	var strip_code:=int(inventory.get("strip_code",int(code)))
	for band in range(2):
		# Actual crossfall and grade affect light instead of applying a uniform UP normal.
		var raw := (a[band+1]-a[band]).cross(b[band]-a[band])
		var normal := -raw.normalized()
		if normal.y<0.0: normal=-normal
		for idx in [0,1,2,1,3,2]:
			var at_b:bool = idx>=2
			var side_i:int = band+(idx%2)
			var section:Dictionary=fresh if at_b else old
			var lk:float=1.0-side_i
			var u:=lk*float(section.width)
			var paint_width:=float(section.width)
			var marking:Dictionary=section.get("lane_meta",{})
			if not marking.is_empty():
				# Geometry always publishes, even when an imported/editor
				# paint profile has no optional stripe coordinates.
				var base_width:=float(section.width)
				var positive:=float(marking.get("pos_m",base_width))
				var negative:=float(marking.get("neg_m",base_width))
				u=(positive if side_i==0 else (-negative if side_i==2 else 0.0))-float(marking.get("paint_shift",0.0))
				paint_width=HighwayLanes.paint_width(float(marking.get("paint_span",base_width)),strip_code)
			var ink := Color(float(section.get("paint_clearance",1.0)),1.0,1.0)
			if absi(strip_code)&MotorwayFork.PAINT!=0:
				ink.g=float(marking.get("merge_gore",0.0))/32.0
				ink.b=float(marking.get("merge_outer_paint",0.0))/32.0
				ink.a=float(marking.get("merge_paint_mix",0.0))
			tool.set_color(ink)
			tool.set_uv(Vector2(u,float(section.station)))
			tool.set_uv2(Vector2(paint_width,float(strip_code)))
			var shading: PackedVector3Array = section.get("shading",PackedVector3Array())
			tool.set_normal(shading[side_i] if shading.size()==3 else normal)
			tool.add_vertex(b[side_i] if at_b else a[side_i])
	var shoes_a := PackedVector3Array()
	var shoes_b := PackedVector3Array()
	for e in [0,2]:
		var na:Vector3=a[e]-a[1]
		var nb:Vector3=b[e]-b[1]
		na.y=0.0
		nb.y=0.0
		na=na.normalized()
		nb=nb.normalized()
		var bevel:=0.14 if thick>0.45 else 0.45
		var shoe_a:Vector3=a[e]+na*bevel-Vector3.UP*thick
		var shoe_b:Vector3=b[e]+nb*bevel-Vector3.UP*thick
		shoes_a.append(shoe_a)
		shoes_b.append(shoe_b)
		_wall(fascia,a[e],b[e],shoe_a,shoe_b,(na+nb).normalized())
	if thick>0.45:
		# Share the beveled shoes, not the vertical projection of the top edges;
		# the latter leaves a daylight slit between the wall and bridge soffit.
		_wall(fascia,shoes_a[1],shoes_b[1],shoes_a[0],shoes_b[0],Vector3.DOWN)

static func _wall(tool:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3)->void:
	# Culling and illumination both follow the true outward face; the untouched
	# terrain helper has different vertex conventions on opposite tile boundaries.
	var order := [a,b,c,c,b,d] if (b-a).cross(c-a).dot(n)<0.0 else [a,c,b,c,d,b]
	tool.set_normal(n)
	for v:Vector3 in order: tool.add_vertex(v)

