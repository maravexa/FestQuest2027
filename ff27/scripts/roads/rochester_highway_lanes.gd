## Official directional lane inventory, compiled by exact road identity.
## Each existing GIS centerline remains the grade and routing reference.
extends RefCounted

const BayRecords = preload("res://ff27/data/rochester/rochester_bay_lane_records.gd")
const Records = preload("res://ff27/data/rochester/rochester_highway_lane_records.gd")
const TABLE_FIELD := "highway_lane_inventory"
const EPS := 0.000015
const ROUTES := ["I-390","I-490","I-590","S-390","S-590","S-104"]
const TAPER_M := 34.0
const BASIC_EDGE_M := 0.68
const FULL_WIDTH_MARKINGS := 32 # Quality flag on bounded verified inventory rows.


static func apply(roads: Dictionary) -> Dictionary:
	var catalog := {}
	for src: Array in Records.ROWS+BayRecords.ROWS:
		var a:=Vector2(src[0],src[1])
		var b:=Vector2(src[2],src[3])
		catalog[_edge(a,b,src[4],src[5],str(src[6]),str(src[7]),str(src[8]))]=src[9]
	var matched := {}
	var tracked_ports := {}
	var port_tiles := {}
	var tally := {}
	var distance := 0.0
	for rows: Array in roads.values():
		for row: Array in rows:
			if row.size()<10 or row[7] not in ROUTES:
				continue
			if row.size()>10:
				continue # An authored row/profile always wins; apply is idempotent.
			var a:=Vector2(row[0],row[1])
			var b:=Vector2(row[2],row[3])
			var length:=a.distance_to(b)
			var key:=_edge(a,b,row[4],row[5],str(row[7]),str(row[8]),str(row[9]))
			if not catalog.has(key):
				continue
			var old_width:=float(row[6])
			var source:Array=catalog[key]
			var w:=old_width
			var coverage:=0.0
			for band:Array in source:
				var raw:=_dims(band)
				w=maxf(w,maxf(raw.x,raw.y))
				coverage+=float(band[1])-float(band[0])
			var mid:Array=_band(source,0.5)
			var hinted:=int(mid[2]) if not mid.is_empty() else 2
			var f:=hinted if row[8]=="FT" else 0
			var r:=hinted if row[8]=="TF" else 0
			var spec:Dictionary = {TABLE_FIELD:source,
				"inventory_length":length,"inventory_legacy_half":old_width,
				"inventory_half_ends":Vector2(old_width,old_width),
				"inventory_seam_a":_fallback(old_width),"inventory_seam_b":_fallback(old_width),
				"lanes_forward":f,"lanes_reverse":r,"paint_mode":"lane_and_edge_lines","kind":"highway",
				"inventory_source":"NYSDOT RIS"}
			row[6]=w
			row.append(spec)
			tracked_ports[_port(a,row[4])]=[]
			tracked_ports[_port(b,row[5])]=[]
			_track_tiles(port_tiles,a)
			_track_tiles(port_tiles,b)
			matched[key]=true
			tally[row[7]]=float(tally.get(row[7],0.0))+length*coverage
			distance+=length*coverage
	# Same XYZ topology port and yaw, not just proximity. Feed identical
	# cross-section clearance to both tiles. Any third leg keeps its older
	# symmetric junction mouth (rather than trying to widen through a ramp).
	for tile: String in port_tiles:
		for row: Array in roads.get(tile,[]):
			if row.size()<10:
				continue
			for part in [0,2]:
				var tag:float=row[4 if part==0 else 5]
				var here:=Vector2(row[part],row[part+1])
				var key:=_port(here,tag)
				if not tracked_ports.has(key):
					continue
				tracked_ports[key].append([row,part==0,here])
	for ends: Array in tracked_ports.values():
		if ends.size()!=2:
			continue
		var first: Array=ends[0][0]
		var second: Array=ends[1][0]
		if first[7]!=second[7] or not has(first) or not has(second):
			continue
		var tail1:bool=ends[0][1]
		var tail2:bool=ends[1][1]
		var exit1:bool=tail1 if first[8]=="TF" else not tail1
		var exit2:bool=tail2 if second[8]=="TF" else not tail2
		if exit1==exit2:
			continue # opposing traffic or duplicate course, never weld them.
		var h1:=_heading(first)
		var h2:=_heading(second)
		if h1.dot(h2)<0.65:
			continue
		var s1:Array=_band(first[10][TABLE_FIELD],0.000001 if tail1 else 0.999999)
		var s2:Array=_band(second[10][TABLE_FIELD],0.000001 if tail2 else 0.999999)
		if s1.is_empty() or s2.is_empty():
			continue
		var d1:=_dims(s1)
		var d2:=_dims(s2)
		var seam:=Vector4(minf(d1.x,d2.x),minf(d1.y,d2.y),
			minf(d1.z,d2.z),minf(d1.w,d2.w))
		_set_seam(first,tail1,seam)
		_set_seam(second,tail2,seam)
	return {"matched_rows":matched.size(),"centreline_m":distance,"routes":tally}


static func has(row: Array) -> bool:
	return row.size()>10 and row[10] is Dictionary and row[10].has(TABLE_FIELD)


static func endpoint_half(row: Array, at_a: bool) -> float:
	var v:=Vector2(row[10]["inventory_half_ends"])
	return v.x if at_a else v.y


static func sample(row: Array,t: float,trim_a: float=0.0,trim_b: float=1.0) -> Dictionary:
	var spec:Dictionary=row[10]
	var source:Array=spec[TABLE_FIELD]
	var length:=float(spec.inventory_length)
	var legacy:=float(spec.inventory_legacy_half)
	var at:=clampf(t,0.0,1.0)
	var b:=_band(source,at)
	var current:=_fallback(legacy) if b.is_empty() else _dims(b)
	var n:=2 if b.is_empty() else int(b[2])
	var ll:=maxf(0.25,length*(trim_b-trim_a))
	var sa:=Vector4(spec.inventory_seam_a) if trim_a<EPS else _fallback(legacy)
	var sb:=Vector4(spec.inventory_seam_b) if trim_b>1.0-EPS else _fallback(legacy)
	var cut_a:=maxf(0.0,(at-trim_a)*length)
	var cut_b:=maxf(0.0,(trim_b-at)*length)
	var ta:=minf(TAPER_M,ll*0.5) if sa.distance_to(current)>0.02 else 0.0
	var tb:=minf(TAPER_M,ll*0.5) if sb.distance_to(current)>0.02 else 0.0
	if ta>0.0:
		current=sa.lerp(current,smoothstep(0.0,ta,cut_a))
	if tb>0.0:
		current=sb.lerp(current,smoothstep(0.0,tb,cut_b))
	# Avoid a lateral step at change points inside the same intact GIS row.
	if not b.is_empty():
		var i:=source.find(b)
		for side:int in [-1,1]:
			var neighbor:=i+side
			var boundary:=float(b[0 if side<0 else 1])
			if boundary<=EPS or boundary>=1.0-EPS:
				continue # Cross-row seams were already welded above.
			var other:Array=source[neighbor] if neighbor>=0 and neighbor<source.size() else []
			var contiguous:=not other.is_empty() and absf(boundary-float(other[1 if side<0 else 0]))<=EPS
			var neighbor_len:=float(other[1])-float(other[0]) if contiguous else 1.0
			var distance:=absf(at-boundary)*length
			var radius:=minf(18.0,0.49*minf(float(b[1])-float(b[0]),neighbor_len)*length)
			if radius>0.01 and distance<radius:
				var on_other := _dims(other) if contiguous else _fallback(legacy)
				var median := Vector4(minf(current.x,on_other.x),minf(current.y,on_other.y),
					minf(current.z,on_other.z),minf(current.w,on_other.w)) if contiguous else on_other
				current=median.lerp(current,smoothstep(0.0,radius,distance))
	# Never paint beyond the welded physical band when a merge approaches.
	var inner:=maxf(0.2,current.x+current.w)
	var outer:=maxf(0.2,current.y-current.w)
	var stripes_half:=maxf(0.2,minf(current.z,minf(inner,outer)))
	var signway:=1.0 if row[8]=="FT" else -1.0
	var meta:Dictionary={
		"source_quality":int(b[8]) if not b.is_empty() else 0,
		"pos_m":current.y if signway>0.0 else current.x,
		"neg_m":current.x if signway>0.0 else current.y,
		"paint_shift":current.w*signway,"paint_span":stripes_half,
		"paint_code":int(signway)*(8*n+5),
		"inventory_lanes":n,"inventory_station":at,
		"allow_credit":not b.is_empty(),"inventory_record":int(b[7]) if not b.is_empty() else -1,
	}
	return meta


static func seams_in(row: Array,lo:float,hi:float) -> PackedFloat64Array:
	var result := PackedFloat64Array()
	if not has(row):
		return result
	var bands:Array=row[10][TABLE_FIELD]
	for i in range(bands.size()):
		var b:Array=bands[i]
		var left:=float(b[0])
		var right:=float(b[1])
		var prev:Array=bands[i-1] if i>0 else []
		var next:Array=bands[i+1] if i+1<bands.size() else []
		if left>lo+EPS and left<hi-EPS \
				and (prev.is_empty() or b[2]!=prev[2] or absf(left-float(prev[1]))>EPS):
			result.append(left)
		if right>lo+EPS and right<hi-EPS \
				and (next.is_empty() or absf(right-float(next[0]))>EPS):
			result.append(right)
	return result



static func paint_code_at(row:Array,t:float,a:float=-1.,z:float=-1.,trim_a:float=0.,trim_b:float=1.)->int:
	var b:=_band(row[10][TABLE_FIELD],t)
	var lanes:=2 if b.is_empty() else int(b[2])
	if not b.is_empty() and int(b[8])&FULL_WIDTH_MARKINGS!=0:
		# The physical transition fades into the narrower unverified road.
		# Paint only full-width travel lanes; do not squeeze three marks
		# onto it or transition in the middle of a rendered strip.
		var minimum:=lanes*float(b[3])*.5-.08
		var lo:=float(sample(row,a if a>=0. else t,trim_a,trim_b).paint_span)
		var hi:=float(sample(row,z if z>=0. else t,trim_a,trim_b).paint_span)
		if minf(lo,hi)<minimum:return 0
	return (1 if row[8]=="FT" else -1)*(8*lanes+5)


static func paint_width(span: float,code: int) -> float:
	# The existing shader computes span = width - min(width*.16, shoulder).
	# Supply its inverse, so lane widths are precise without shader changes
	# or extra markings meshes. Real roadway shoulders are rendered outside.
	var n:=(absi(code)>>3)&7
	var cap:=BASIC_EDGE_M if n>=2 else 0.32
	return span+cap if (span+cap)*0.16>=cap else span/0.84


static func _set_seam(row: Array,at_a:bool,seam:Vector4) -> void:
	var meta:Dictionary=row[10]
	meta["inventory_seam_a" if at_a else "inventory_seam_b"]=seam
	var half:=Vector2(meta.inventory_half_ends)
	if at_a:
		half.x=minf(seam.x,seam.y)
	else:
		half.y=minf(seam.x,seam.y)
	meta.inventory_half_ends=half


static func _dims(band: Array) -> Vector4:
	var half:=float(band[2])*float(band[3])*0.5
	var shift:=float(band[6])
	return Vector4(half+float(band[4])-shift,half+float(band[5])+shift,half,shift)


static func _fallback(w:float) -> Vector4:
	return Vector4(w,w,w-minf(w*0.16,BASIC_EDGE_M),0.0)


static func _band(bands:Array,at:float) -> Array:
	for b:Array in bands:
		if at>=float(b[0])-EPS and at<float(b[1])-EPS:
			return b
	if not bands.is_empty() and is_equal_approx(float(bands[-1][1]),at):
		return bands[-1]
	return []


static func _heading(row:Array) -> Vector2:
	var v:=Vector2(row[0],row[1]).direction_to(Vector2(row[2],row[3]))
	return v if row[8]=="FT" else -v



static func _track_tiles(keys:Dictionary,p:Vector2) -> void:
	const EDGE_PAD:=0.03
	const TILE:=256.0
	for x in range(floori((p.x-EDGE_PAD)/TILE),floori((p.x+EDGE_PAD)/TILE)+1):
		for z in range(floori((p.y-EDGE_PAD)/TILE),floori((p.y+EDGE_PAD)/TILE)+1):
			keys["%d,%d"%[x,z]]=true


static func _port(p:Vector2,grade:float) -> Vector3i:
	return Vector3i(roundi(p.x*100.0),roundi(p.y*100.0),roundi(grade*100.0))


static func _edge(a:Vector2,b:Vector2,ga:float,gb:float,route:String,dir:String,id:String) -> String:
	return "%s:%s:%s:%s:%s"%[id,route,dir,str(_port(a,ga)),str(_port(b,gb))]
