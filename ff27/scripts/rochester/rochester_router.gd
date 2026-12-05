## Directed street routing over the actual loaded, authored Rochester network.
## A grade tag identifies a port; it is not a physical deck elevation.
extends RefCounted

const Topology = preload("res://ff27/scripts/roads/rochester_road_topology.gd")
const SurfaceKit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Horizontal = preload("res://ff27/scripts/roads/road_horizontal_reference.gd")
const HighwayLanes = preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const BUCKET_M := 128.0
const START_SNAP_M := 45.0
const DESTINATION_SNAP_M := 72.0
# Released regional network is about 76k directed source spans before
# virtual route endpoints. Leave bounded headroom for local authored edits.
const MAX_SEGMENTS := 90000
const MAX_FRAGMENT_M := 1024.0
const GRADE_WEIGHT := 4.0
const END_EPSILON_M := 0.005

var _graph := AStar2D.new()
var _ports: Dictionary = {}
var _segments: Array[Dictionary] = []
var _spatial: Dictionary = {}
var _arcs: Dictionary = {}
var _height: Callable
var _horizontal: RefCounted
var _deck_spacing_m := 0.0
var _ready := false


## Build once after map/editor overrides. Rebuild only when that network changes.
## When provided, height(point, grade_tag, route) resolves the actual deck for snaps.
func build(tile_rows: Dictionary, height: Callable = Callable(), deck_spacing_m: float = 0.0, horizontal: RefCounted = null) -> bool:
	_graph.clear()
	_ports.clear()
	_segments.clear()
	_spatial.clear()
	_arcs.clear()
	_height = height
	_horizontal=horizontal
	_deck_spacing_m = maxf(deck_spacing_m,8.0) if deck_spacing_m>0.0 else 0.0
	_ready = false
	for tile: Variant in tile_rows:
		if not tile_rows[tile] is Array:
			continue
		for row: Variant in tile_rows[tile]:
			if not row is Array or row.size() < 10:
				continue
			if _segments.size() >= MAX_SEGMENTS:
				_graph.clear()
				_ports.clear()
				_segments.clear()
				_spatial.clear()
				_arcs.clear()
				return false
			_add_segment(row)
	_ready = not _segments.is_empty()
	return _ready


func route(start: Vector3, waypoint: Vector2, waypoint_y: float = INF) -> Dictionary:
	if not _ready:
		return _failure("no_network")
	if not start.is_finite() or not waypoint.is_finite():
		return _failure("off_network")
	var origin := Vector2(start.x,start.z)
	var from := _nearest(origin,start.y,START_SNAP_M)
	var to := _nearest(waypoint,waypoint_y,DESTINATION_SNAP_M)
	if from.is_empty() or to.is_empty():
		var why := "start" if from.is_empty() else "destination"
		var off_network := _failure("off_network")
		off_network["off_network_end"] = why
		return off_network

	# Temporary points are real projections onto the selected segments. Their
	# access arcs only face legal travel directions. AStar2D uses Euclidean
	# cost/heuristic; graph size is capped and no map streaming runs in search.
	var source := _ports.size()
	var target := source+1
	_graph.add_point(source,from.point)
	_graph.add_point(target,to.point)
	_connect_start(source,from)
	_connect_destination(target,to)
	if from.segment == to.segment:
		var segment := _segments[int(from.segment)]
		if is_equal_approx(float(from.t),float(to.t)) 				or (bool(segment.forward) and float(from.t)<float(to.t)) 				or (bool(segment.reverse) and float(from.t)>float(to.t)):
			_graph.connect_points(source,target,false)

	var path := _graph.get_id_path(source,target)
	var result: Dictionary
	if path.is_empty():
		result = _failure("no_route")
		result["start_snap"] = from.point
		result["end_snap"] = to.point
	else:
		result = _route_result(path,from,to,source,target)
	_graph.remove_point(source)
	_graph.remove_point(target)
	return result


func _route_result(path: PackedInt64Array, from: Dictionary, to: Dictionary,
		source: int, target: int) -> Dictionary:
	var points := PackedVector2Array([from.point])
	var heights := PackedFloat32Array([_segment_height(_segments[int(from.segment)],from.point,float(from.t))])
	var names := PackedStringArray()
	var source_ids := PackedStringArray()
	var lane_offsets := PackedFloat32Array()
	var route_segments := PackedInt32Array()
	var length := 0.0
	for i in range(1,path.size()):
		var u := path[i-1]
		var v := path[i]
		var here := _graph.get_point_position(u)
		var there := _graph.get_point_position(v)
		var metres := here.distance_to(there)
		if metres<=0.0001:
			continue # Exact endpoint snap requires a zero-cost virtual arc.
		var segment_id: int
		if u==source:
			segment_id=int(from.segment)
		elif v==target:
			segment_id=int(to.segment)
		else:
			segment_id=int(_arcs[Vector2i(u,v)])
		var segment := _segments[segment_id]
		var reference:Dictionary=segment.get("horizontal",{})
		if not reference.is_empty():
			var t0:float=from.t if u==source else (0.0 if u==segment.u else 1.0)
			var t1:float=to.t if v==target else (0.0 if v==segment.u else 1.0)
			var knots:=Horizontal.native_stations(reference,minf(t0,t1),maxf(t0,t1))
			if t0>t1:
				knots.reverse()
			knots.append(t1)
			for at:float in knots:
				var f:=Horizontal.at_native(reference,at)
				points.append(f.position)
				heights.append(_segment_height(segment,f.position,at))
				names.append(str(segment.name))
				source_ids.append(str(segment.row[9]))
				route_segments.append(segment_id)
				lane_offsets.append(_lane_offset(segment.row,t1>=t0,at,0))
			length+=absf(float(Horizontal.at_native(reference,t1).station_m)-float(Horizontal.at_native(reference,t0).station_m))
			continue
		# For live progress, retain measurements inside long sloping spans.
		# This changes neither the legal graph nor the route's distance.
		var samples:=maxi(1,ceili(metres/_deck_spacing_m)) if _deck_spacing_m>0.0 else 1
		for j in range(1,samples+1):
			var sample:=here.lerp(there,float(j)/samples)
			points.append(sample)
			heights.append(_segment_height(segment,sample))
			names.append(str(segment.name))
			source_ids.append(str(segment.row[9]))
			route_segments.append(segment_id)
			var src_t := clampf((sample-Vector2(segment.a)).dot(Vector2(segment.b)-Vector2(segment.a)) / pow(float(segment.length),2),0.0,1.0)
			lane_offsets.append(_lane_offset(segment.row,(there-here).dot(Vector2(segment.b)-Vector2(segment.a))>0.0,src_t,0))
		length += metres
	return {"status":"ok","points":points,"heights":heights,"road_names":names,
		"source_ids":source_ids,"lane_offsets_m":lane_offsets,"route_segments":route_segments,
		"length_m":length,"start_snap":from.point,"end_snap":to.point}


func _segment_height(seg: Dictionary, point: Vector2, exact_t := INF) -> float:
	if not _height.is_valid():
		return INF
	var ab := Vector2(seg.b)-Vector2(seg.a)
	var t := exact_t if is_finite(exact_t) else clampf((point-Vector2(seg.a)).dot(ab)/ab.length_squared(),0.0,1.0)
	var height_point := Vector2(seg.a)+ab*t if not seg.get("horizontal",{}).is_empty() else point
	var y := float(_height.call(height_point,lerpf(float(seg.za),float(seg.zb),t),seg.name))
	return y if is_finite(y) else INF


func _add_segment(row: Array) -> void:
	var a := Vector2(float(row[0]),float(row[1]))
	var b := Vector2(float(row[2]),float(row[3]))
	var za := float(row[4])
	var zb := float(row[5])
	var length := a.distance_to(b)
	if not a.is_finite() or not b.is_finite() or not is_finite(za) or not is_finite(zb) 			or maxf(a.abs().length(),b.abs().length())>1_000_000.0 			or absf(za)>100.0 or absf(zb)>100.0 or length<=Topology.MIN_LEG_M or length>MAX_FRAGMENT_M:
		return

	var direction := str(row[8]).strip_edges().to_upper()
	var forward := direction in ["","FT"]
	var reverse := direction in ["","TF"]
	if row.size()>10 and row[10] is Dictionary:
		var spec: Dictionary = row[10]
		forward = int(spec.get("lanes_forward",int(forward)))>0
		reverse = int(spec.get("lanes_reverse",int(reverse)))>0
	if not forward and not reverse:
		return

	var u := _port(a,za)
	var v := _port(b,zb)
	if u==v:
		return
	var segment_id := _segments.size()
	if forward:
		_link(u,v,segment_id)
	if reverse:
		_link(v,u,segment_id)
	var spec:Dictionary=_horizontal.row_spec(row) if _horizontal!=null else {}
	_segments.append({"a":a,"b":b,"za":za,"zb":zb,"length":length,"u":u,"v":v,
		"forward":forward,"reverse":reverse,"name":str(row[7]),"row":row,"horizontal":spec})
	var lo := _bucket(a.min(b))
	var hi := _bucket(a.max(b))
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			var bin: PackedInt32Array = _spatial.get_or_add(Vector2i(x,y),PackedInt32Array())
			bin.append(segment_id)
			_spatial[Vector2i(x,y)]=bin


func _link(u: int, v: int, segment_id: int) -> void:
	var pair := Vector2i(u,v)
	if not _arcs.has(pair):
		_graph.connect_points(u,v,false)
		_arcs[pair]=segment_id


func _port(point: Vector2, grade: float) -> int:
	# Same quantized XY/grade contract as the welded pavement endpoints;
	# never infer connectivity solely from crossings, names or height.
	var key := Topology._key(point,grade)
	if _ports.has(key):
		return int(_ports[key])
	var id := _ports.size()
	_ports[key] = id
	_graph.add_point(id,point)
	return id


func _nearest(point: Vector2, deck_y: float, max_distance: float) -> Dictionary:
	var lo := _bucket(point-Vector2.ONE*max_distance)
	var hi := _bucket(point+Vector2.ONE*max_distance)
	var seen := {}
	var best := {}
	var score := INF
	var best_grade := INF
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			var ids: PackedInt32Array = _spatial.get(Vector2i(x,y),PackedInt32Array())
			for id: int in ids:
				if seen.has(id):
					continue
				seen[id]=true
				var seg := _segments[id]
				var a: Vector2 = seg.a
				var ab := Vector2(seg.b)-a
				var t := clampf((point-a).dot(ab)/ab.length_squared(),0.0,1.0)
				var projected := a+ab*t
				if not seg.horizontal.is_empty():
					var hit:=Horizontal.nearest_native(seg.horizontal,point)
					if not hit.is_empty():
						projected=hit.position
						t=hit.t
				var distance := point.distance_squared_to(projected)
				if distance>max_distance*max_distance:
					continue
				var grade := lerpf(float(seg.za),float(seg.zb),t)
				var candidate := distance
				if is_finite(deck_y) and _height.is_valid():
					var surface := _segment_height(seg,projected,t)
					if is_finite(surface):
						var gap := surface-deck_y
						candidate += gap*gap*GRADE_WEIGHT
				# At an exact tie with no height hint, prefer the ground-tag
				# segment. Otherwise never guess an overpass connection.
				if candidate<score-0.0001 or (absf(candidate-score)<0.0001 and absf(grade)<best_grade):
					best={"segment":id,"point":projected,"t":t}
					score=candidate
					best_grade=absf(grade)
	return best


func _connect_start(id: int, snap: Dictionary) -> void:
	var seg := _segments[int(snap.segment)]
	var distance_from_a := float(snap.t)*float(seg.length)
	var distance_from_b := (1.0-float(snap.t))*float(seg.length)
	# At an actual junction one may choose any legal outgoing road. A snap
	# in the interior can't run against the selected street's direction.
	if bool(seg.reverse) or distance_from_a<END_EPSILON_M:
		_graph.connect_points(id,int(seg.u),false)
	if bool(seg.forward) or distance_from_b<END_EPSILON_M:
		_graph.connect_points(id,int(seg.v),false)


func _connect_destination(id: int, snap: Dictionary) -> void:
	var seg := _segments[int(snap.segment)]
	var distance_from_a := float(snap.t)*float(seg.length)
	var distance_from_b := (1.0-float(snap.t))*float(seg.length)
	if bool(seg.forward) or distance_from_a<END_EPSILON_M:
		_graph.connect_points(int(seg.u),id,false)
	if bool(seg.reverse) or distance_from_b<END_EPSILON_M:
		_graph.connect_points(int(seg.v),id,false)


## Shared read-only row view for speed projections on GPS legs.
func route_segment_row(segment_id:int)->Array:
	return _segments[segment_id].row if segment_id>=0 and segment_id<_segments.size() else []


## Read-only traffic graph views. The directional ID includes the legal arc
## orientation, and junction selection uses the same grade-aware ports as GPS.
func traffic_arcs_near(point: Vector2, min_m: float, max_m: float) -> PackedInt32Array:
	var lo := _bucket(point-Vector2.ONE*max_m)
	var hi := _bucket(point+Vector2.ONE*max_m)
	var seen: Dictionary = {}
	var result := PackedInt32Array()
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			for id: int in _spatial.get(Vector2i(x,z),PackedInt32Array()):
				if seen.has(id):
					continue
				seen[id]=true
				var seg: Dictionary=_segments[id]
				var dist:=point.distance_to((Vector2(seg.a)+Vector2(seg.b))*0.5)
				if dist<min_m or dist>max_m:
					continue
				if seg.forward:
					result.append(id*2)
				if seg.reverse:
					result.append(id*2+1)
	return result


func traffic_arc(id: int) -> Dictionary:
	if id<0 or (id>>1) >= _segments.size():
		return {}
	var seg: Dictionary=_segments[id>>1]
	var forward := (id&1)==0
	if (forward and not seg.forward) or (not forward and not seg.reverse):
		return {}
	var a: Vector2=seg.a if forward else seg.b
	var b: Vector2=seg.b if forward else seg.a
	var spec:Dictionary=seg.horizontal
	var t:=0.0 if forward else 1.0
	var h:=Vector2(Horizontal.at_native(spec,t).tangent)*(1.0 if forward else -1.0) if not spec.is_empty() else a.direction_to(b)
	var length:float=float(spec.hi)-float(spec.lo) if not spec.is_empty() else float(seg.length)
	return {"id":id,"a":a,"b":b,"heading":h,"length":length,"horizontal":spec,
		"grade_from":seg.za if forward else seg.zb,"grade_to":seg.zb if forward else seg.za,
		"port":seg.v if forward else seg.u,"row":seg.row,"source_id":str(seg.row[9]),"name":seg.name}


func traffic_successors(id: int) -> PackedInt32Array:
	var arc := traffic_arc(id)
	var result:=PackedInt32Array()
	if arc.is_empty():
		return result
	for adjacent: int in _graph.get_point_connections(int(arc.port)):
		var pair:=Vector2i(int(arc.port),adjacent)
		if not _arcs.has(pair):
			continue # GPS temporary source/target are not traffic routes.
		var seg_id:=int(_arcs[pair])
		var seg:=_segments[seg_id]
		var next_id:=seg_id*2+int(int(seg.u)!=int(arc.port))
		if next_id!=(id^1):
			result.append(next_id)
	return result


func traffic_pose(arc: Dictionary, station_m: float, lane: int = 0) -> Vector3:
	var t:=clampf(station_m/maxf(0.01,float(arc.length)),0.0,1.0)
	var a: Vector2=arc.a
	var b: Vector2=arc.b
	var heading: Vector2=arc.heading
	var src_forward: bool=(int(arc.id)&1)==0
	var u:=t if src_forward else 1.0-t
	var center:=a.lerp(b,t)
	var ref:Dictionary=arc.get("horizontal",{})
	if not ref.is_empty():
		u=Horizontal.native_t_at_distance(ref,station_m if src_forward else float(arc.length)-station_m)
		var frame:=Horizontal.at_native(ref,u)
		center=frame.position
		heading=Vector2(frame.tangent)*(1.0 if src_forward else -1.0)
	var lateral:=Vector2(-heading.y,heading.x)*_lane_offset(arc.row,src_forward,u,lane)
	var h:=_segment_height(_segments[int(arc.id)>>1],center,u)
	return Vector3(center.x+lateral.x,h if is_finite(h) else 0.0,center.y+lateral.y)


func traffic_heading(arc:Dictionary,station_m:float)->Vector2:
	var ref:Dictionary=arc.get("horizontal",{})
	if ref.is_empty():
		return arc.heading
	var forward:bool=(int(arc.id)&1)==0
	var u:=Horizontal.native_t_at_distance(ref,station_m if forward else float(arc.length)-station_m)
	return Vector2(Horizontal.at_native(ref,u).tangent)*(1.0 if forward else -1.0)


## Positive is right of travel; the first through lane (nearest the road
## center) is deliberate on motorway fork bands to avoid later exit-only lanes.
static func _lane_offset(row: Array, forward: bool, t: float, lane: int) -> float:
	if HighwayLanes.has(row):
		var sample := HighwayLanes.sample(row,t)
		var lane_count := maxi(1,int(sample.inventory_lanes))
		var span:=float(sample.paint_span)
		return float(sample.paint_shift)*(1.0 if forward else -1.0) - span \
			+ (float(clampi(lane,0,lane_count-1))+0.5)*2.0*span/float(lane_count)
	var lanes:=SurfaceKit.inbound_lane_spans(row,not forward,float(row[6]))
	if lanes.is_empty():
		return 0.0
	var band:Vector2=lanes[clampi(lane,0,lanes.size()-1)]
	return (band.x+band.y)*0.5*(1.0 if forward else -1.0)


static func _bucket(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x/BUCKET_M),floori(point.y/BUCKET_M))


static func _failure(status: String) -> Dictionary:
	return {"status":status,"points":PackedVector2Array(),"heights":PackedFloat32Array(),
		"road_names":PackedStringArray(),"source_ids":PackedStringArray(),
		"lane_offsets_m":PackedFloat32Array(),"route_segments":PackedInt32Array(),"length_m":0.0,"start_snap":Vector2.INF,"end_snap":Vector2.INF}
