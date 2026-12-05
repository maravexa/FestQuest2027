## Population/continuity audit of actual I-490 mesh strips; optional JSON path after --.
extends Node
const Data = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Fork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")

var roads: Array[Dictionary] = []
var ports: Dictionary = {}
var totals: Dictionary = {}
const GATES_IDS := ["800071254","437630462","437630237","800071255"]
var gates: Array[Dictionary] = []

func _ready() -> void:
	var data := Data.new()
	data.prepare(false,null,2,[])
	if not data.error.is_empty():
		push_error(data.error)
		get_tree().quit(2)
		return
	var name_pattern := RegEx.create_from_string("(?i)(^|[^0-9A-Za-z])(?:interstate[ -]+490|i[ -]*490|490[ ]+(?:eastbound|westbound))($|[^0-9A-Za-z])")
	var seen := {}
	for tile: String in data.roads:
		for row: Array in data.roads[tile]:
			var a := Vector2(row[0],row[1])
			var b := Vector2(row[2],row[3])
			if a.distance_to(b)<=.06:
				continue
			var main: bool = row[7]=="I-490"
			var fork: bool = not Fork.get_spec(row).is_empty()
			if not main and name_pattern.search(str(row[7]))==null and not fork:
				continue
			var u := Vector3i(roundi(a.x*100),roundi(a.y*100),roundi(float(row[4])*100))
			var v := Vector3i(roundi(b.x*100),roundi(b.y*100),roundi(float(row[5])*100))
			var edge_key := str(row[9])+":"+str(u)+":"+str(v)
			if seen.has(edge_key):
				continue
			seen[edge_key]=true
			var kind := "ramp"
			if main:
				kind = "main"
				if row[8] not in ["FT","TF"]:
					kind = "main_nondirectional"
			var road := {"name":str(row[7]),"source_id":str(row[9]),"tile":tile,"kind":kind,
				"dir":str(row[8]),"a":a,"b":b,"u":u,"v":v,"length":a.distance_to(b),"fork":fork,
				"strips":_strips(data._sample_sections(row,{},false))}
			if str(row[9]) in GATES_IDS and maxf(a.x,b.x)>=-4920.0 and minf(a.x,b.x)<=-4620.0:
				var net: Dictionary = data.junctions.endpoints.get(row,{})
				var joints: Array[Dictionary] = []
				for endpoint: bool in [true,false]:
					var t: Dictionary = data.topology.port(row,endpoint)
					var cut: Dictionary = net.get(endpoint,{})
					joints.append({"point":_xz(t.point),"kind":t.kind,"degree":t.degree,
						"cut":not cut.is_empty(),"cut_t":float(cut.get("t",-1.0)),
						"legs":t.legs.map(func(leg:Dictionary)->Array: return [leg.id,leg.route])})
				gates.append({"id":row[9],"from":_xz(a),"to":_xz(b),"level_a":float(row[4]),"level_b":float(row[5]),
					"legacy_half":row[10].get("inventory_legacy_half",row[6]),
					"inventory":row[10].get("highway_lane_inventory",[]),"ports":joints,
					"strips":road.strips.map(_serialized_strip)})
			ports.get_or_add(u, []).append([roads.size(),true])
			ports.get_or_add(v, []).append([roads.size(),false])
			roads.append(road)
	var main_components := _classify_mainline()
	for road: Dictionary in roads:
		_count_road(road)
	var joins := {"main":[],"ramp":[]}
	var forks: Array = []
	for key: Vector3i in ports:
		var ends: Array = ports[key]
		if ends.size()!=2:
			if ends.size()>2:
				forks.append(_fork(key,ends))
			continue
		var left: Dictionary = roads[ends[0][0]]
		var right: Dictionary = roads[ends[1][0]]
		var main: bool = left.kind.begins_with("main_") and right.kind.begins_with("main_")
		if not main and (left.kind!="ramp" or right.kind!="ramp"):
			continue
		if not _legal(left,bool(ends[0][1]),right,bool(ends[1][1])):
			continue
		joins["main" if main else "ramp"].append(_join(left,bool(ends[0][1]),right,bool(ends[1][1])))
	var worst: Dictionary = {}
	for kind: String in joins:
		var rows: Array = joins[kind]
		var raw: Array = []
		var drawn: Array = []
		var edge_gap := 0
		for row: Dictionary in rows:
			raw.append(row.source_turn_deg)
			if not row.authored_fork and row.has("mesh_turn_deg"):
				drawn.append(row.mesh_turn_deg)
				edge_gap+=int(row.edge_port_gap_m>.025)
		rows.sort_custom(func(a:Dictionary,b:Dictionary)->bool: return float(a.get("mesh_turn_deg",-1.0))>float(b.get("mesh_turn_deg",-1.0)))
		worst[kind]={"all_source":_angles(raw),"ordinary_drawn":_angles(drawn),"fork_or_unmeasurable":raw.size()-drawn.size(),
			"ordinary_edge_seam_over_25mm":edge_gap,"top_drawn_joins":rows.filter(func(s:Dictionary)->bool: return not s.authored_fork).slice(0,5)}
	for kind: String in totals:
		var agg: Dictionary = totals[kind]
		for key: String in ["ids","tiles","names"]:
			agg[key+"_count"] = agg[key].size()
			agg.erase(key)
		agg.interior_turn = _angles(agg.interior_turn)
		for field: String in ["source_m","meshed_center_m","max_center_chord_m","max_width_change_fork_m","max_width_change_ordinary_m"]:
			agg[field]=snappedf(float(agg[field]),.001)
	var gps := _gps(data)
	var report := {"road_totals":totals,"main_components":main_components,"seam_joins":worst,"routing_control":gps,
		"same_tier_multiport_count":forks.size(),"same_tier_fork_count":forks.filter(func(f:Dictionary)->bool: return f.ramp_ends>0 and f.main_ends>0).size()}
	print("I490_CURVATURE ",JSON.stringify(report))
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var out := FileAccess.open(args[0],FileAccess.WRITE)
		if out==null:
			push_error("Cannot export JSON to "+args[0])
			get_tree().quit(2)
			return
		report["all_multiports"]=forks
		report["all_joins"]=joins
		report["gates"]=gates
		out.store_string(JSON.stringify(report,"\t"))
	get_tree().quit(0 if gps.ok and joins.main.size()>0 and joins.ramp.size()>0 else 1)

# Classify whole directed carriageway traces by net course, not individual
# chords: I-490 briefly heads almost north and has legitimate local reversals.
func _classify_mainline() -> Array[Dictionary]:
	var seen := {}
	var components: Array[Dictionary] = []
	for i in range(roads.size()):
		if roads[i].kind!="main" or seen.has(i):
			continue
		var pending: Array[int] = [i]
		var net_x := 0.0
		var length := 0.0
		seen[i]=true
		var at := 0
		while at<pending.size():
			var row: Dictionary = roads[pending[at]]
			at+=1
			net_x+=(row.b.x-row.a.x)*(1.0 if row.dir=="FT" else -1.0)
			length+=float(row.length)
			for endpoint: Vector3i in [row.u,row.v]:
				for other: Array in ports[endpoint]:
					var j := int(other[0])
					if not seen.has(j) and roads[j].kind=="main":
						seen[j]=true
						pending.append(j)
		var kind := "main_eb" if net_x>=0.0 else "main_wb"
		for j: int in pending:
			roads[j].kind=kind
		components.append({"kind":kind,"rows":pending.size(),"source_m":snappedf(length,.01),
			"net_east_m":snappedf(net_x,.01)})
	return components

func _count_road(road: Dictionary) -> void:
	var count: Dictionary = totals.get_or_add(road.kind,{"rows":0,"ids":{},"tiles":{},"names":{},
		"source_m":0.0,"meshed_center_m":0.0,"strips":0,"suppressed_rows":0,"authored_fork_rows":0,
		"interior_turn":[],"max_center_chord_m":0.0,"max_width_change_fork_m":0.0,"max_width_change_ordinary_m":0.0})
	count.rows+=1
	count.source_m+=road.length
	count.ids[road.source_id]=true
	count.tiles[road.tile]=true
	count.names[road.name]=true
	count.authored_fork_rows+=int(road.fork)
	var strips: Array = road.strips
	count.suppressed_rows+=int(strips.is_empty())
	count.strips+=strips.size()
	var last := Vector2.ZERO
	for strip: Dictionary in strips:
		var a: Dictionary = strip.a
		var b: Dictionary = strip.b
		var diff: Vector2 = b.c-a.c
		var width_change: float = absf(float(b.w)-float(a.w))
		var width_key := "max_width_change_fork_m" if road.fork else "max_width_change_ordinary_m"
		if width_change>float(count[width_key]):
			count[width_key]=width_change
			if not road.fork:
				count["top_ordinary_width_step"]={"source_id":road.source_id,"road":road.name,"at":_xz(a.c),
					"before_m":a.w,"after_m":b.w,"chord_m":diff.length(),"lanes_before":a.lanes,"lanes_after":b.lanes}
		count.meshed_center_m+=diff.length()
		count.max_center_chord_m=maxf(count.max_center_chord_m,diff.length())
		if not road.fork and diff.length()>=.25:
			if last.length()>=.25:
				count.interior_turn.append(absf(rad_to_deg(last.angle_to(diff))))
			last=diff

func _strips(frames: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(1,frames.size()):
		var a: Dictionary = frames[i-1]
		var b: Dictionary = frames[i]
		out.append({"a":_frame(Sections.for_strip(a,b)),"b":_frame(Sections.for_strip(b,a))})
	return out

func _frame(frame: Dictionary) -> Dictionary:
	var l := _flat(frame.left)
	var r := _flat(frame.right)
	var meta: Dictionary = frame.get("lane_meta",{})
	return {"c":_flat(frame.mid),"l":l,"r":r,"w":l.distance_to(r),"y":float(frame.mid.y),
		"lanes":int(meta.get("inventory_lanes",-1)),"paint_span_m":2.0*float(meta.get("paint_span",0.0)),
		"paint_shift":float(meta.get("paint_shift",0.0)),"mark_code":int(meta.get("strip_code",0)),
		"station":float(frame.station),"paint_clearance":float(frame.paint_clearance)}

func _serialized_strip(strip: Dictionary) -> Dictionary:
	var result := strip.duplicate(true)
	for part: String in ["a","b"]:
		for field: String in ["c","l","r"]:
			result[part][field]=_xz(strip[part][field])
	return result

func _join(a:Dictionary,a_start:bool,b:Dictionary,b_start:bool) -> Dictionary:
	var at: Vector2 = a.a if a_start else a.b
	var ra: Vector2 = (a.b if a_start else a.a)-at
	var rb: Vector2 = (b.b if b_start else b.a)-at
	var stats := {"at":_xz(at),"source_a":a.source_id,"source_b":b.source_id,"tile_a":a.tile,"tile_b":b.tile,
		"road_a":a.name,"road_b":b.name,"source_turn_deg":absf(rad_to_deg((-ra).angle_to(rb))),
		"source_leg_a_m":ra.length(),"source_leg_b_m":rb.length(),"authored_fork":a.fork or b.fork}
	var ha := _outbearing(a,a_start)
	var hb := _outbearing(b,b_start)
	if ha.is_empty() or hb.is_empty():
		return stats
	var fa: Dictionary = ha.frame
	var fb: Dictionary = hb.frame
	var ma: Vector2 = ha.bearing
	var mb: Vector2 = hb.bearing
	stats["mesh_turn_deg"]=absf(rad_to_deg((-ma).angle_to(mb)))
	stats["mesh_leg_a_m"]=ma.length()
	stats["mesh_leg_b_m"]=mb.length()
	stats["center_gap_m"]=fa.c.distance_to(fb.c)
	stats["deck_gap_m"]=absf(float(fa.y)-float(fb.y))
	stats["width_step_m"]=absf(float(fa.w)-float(fb.w))
	stats["edge_port_gap_m"]=minf(maxf(fa.l.distance_to(fb.l),fa.r.distance_to(fb.r)),
		maxf(fa.l.distance_to(fb.r),fa.r.distance_to(fb.l)))
	return stats

func _outbearing(row: Dictionary, start: bool) -> Dictionary:
	var strips: Array = row.strips
	if strips.is_empty():
		return {}
	var frame: Dictionary = strips[0].a if start else strips[-1].b
	for i in range(strips.size()):
		var strip: Dictionary = strips[i] if start else strips[-1-i]
		var opposite: Dictionary = strip.b if start else strip.a
		var vector: Vector2 = opposite.c-frame.c
		if vector.length()>=.25:
			return {"bearing":vector,"frame":frame}
	return {}

func _angles(values: Array) -> Dictionary:
	values.sort()
	var nums := {"n":values.size(),"gt_5_deg":0,"gt_10_deg":0,"gt_20_deg":0,"p95_deg":0.0,"max_deg":0.0}
	for deg: float in values:
		nums.gt_5_deg+=int(deg>5.0)
		nums.gt_10_deg+=int(deg>10.0)
		nums.gt_20_deg+=int(deg>20.0)
	if not values.is_empty():
		nums.p95_deg=snappedf(values[maxi(0,ceili(values.size()*.95)-1)],.01)
		nums.max_deg=snappedf(values[-1],.01)
	return nums

func _fork(key: Vector3i, ends: Array) -> Dictionary:
	var main := 0
	var ramp := 0
	var authored := false
	var ids := {}
	for end: Array in ends:
		var road: Dictionary = roads[end[0]]
		main+=int(road.kind.begins_with("main_"))
		ramp+=int(road.kind=="ramp")
		authored=authored or road.fork
		ids[road.source_id]=true
	return {"at":[key.x/100.0,key.y/100.0],"tier":key.z/100.0,"main_ends":main,"ramp_ends":ramp,
		"has_any_authored_span":authored,"source_ids":ids.keys()}

func _legal(a:Dictionary,a_start:bool,b:Dictionary,b_start:bool) -> bool:
	var in_a: bool = a.dir not in ["FT","TF"] or (a.dir=="TF")==a_start
	var in_b: bool = b.dir not in ["FT","TF"] or (b.dir=="TF")==b_start
	var out_a: bool = a.dir not in ["FT","TF"] or (a.dir=="FT")==a_start
	var out_b: bool = b.dir not in ["FT","TF"] or (b.dir=="FT")==b_start
	return (in_a and out_b) or (in_b and out_a)

func _gps(data: RefCounted) -> Dictionary:
	var a := Vector2(3460.0,1114.07)
	var b := Vector2(974.99,768.0)
	var src := Vector3(a.x,data._deck_height(a,0.0,"I-490"),a.y)
	var res: Dictionary = data.road_router.route(src,b,data._deck_height(b,0.0,"I-490"))
	var names: PackedStringArray = res.get("road_names",PackedStringArray())
	var length: float = res.get("length_m",0.0)
	var target := 2733.3193716
	return {"length_m":length,"reference_m":target,"route_legs":names.size(),"ok":res.get("status")=="ok"
		and names.size()>30 and names.count("I-490")==names.size() and absf(length-target)<1.0}

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)

static func _xz(p: Vector2) -> Array[float]:
	return [snappedf(p.x,.01),snappedf(p.y,.01)]
