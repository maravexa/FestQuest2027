## Deterministic authoring compiler for small, versioned road graphs. This owns
## derived data only. It cannot edit Core, activate a mod, or touch a SceneTree.
## Output positions are signed integer millimetres, in map space, including
## triangles used by BOTH rendering and collision. Division into resident
## chunks never creates endpoint IDs or routing connectivity.
extends RefCounted

const Codec := preload("res://ff27/scripts/roads/road_graph_document.gd")
const Baker := preload("res://ff27/scripts/roads/road_graph_baker.gd")
const VERSION := 1
const UNIT_MM := 1000
const TILE_M := 256
const MAX_CHUNKS := 4096
const MAX_TILE_EDGES := 8192
const MAX_PARKING := 128
const MAX_TURNS := 32768
const WORLD_LIMIT_M := 100_000.0
const PAINT_HALF_M := .06
const PAINT_STEP_M := 9.0
const PAINT_DASH_M := 3.0
const MAX_SEGMENT_M := 2500.0
const LIMITS := {"local":25,"collector":30,"highway":55,"ramp":25,"parking_access":10}
const CHANNELS := ["pavement", "markings", "parking"]


## Options: base_sha256 (binding), source_revision (already validated layer
## selection), parking ({id:{segment,polygon,access}}), and the previous cook
## for digest-checked reuse. sample_port_height is trusted caller code only
## (e.g. surveyed Rochester junction approach); it never comes from a pack.
static func compile(graph: Dictionary, options: Dictionary = {}) -> Dictionary:
	var map_id: Variant = graph.get("map_id")
	if not Codec.valid_id(map_id):
		return _error("Invalid map ID.")
	var base: Variant = options.get("base_sha256", ("blank-world:v1:"+map_id).sha256_text())
	if not Codec.valid_sha256(base):
		return _error("Invalid base source revision.")
	var supplied: Variant = options.get("source_revision", "")
	if supplied != "" and not Codec.valid_sha256(supplied):
		return _error("Invalid effective source revision.")
	var doc := Codec.encode(map_id, base, graph)
	if not doc.ok:
		return _error(doc.message)
	var sample: Callable = options.get("sample_port_height", Callable())
	var baked: Dictionary = Baker.bake(doc.graph, sample) if sample.is_valid() else doc.baked
	if not baked.ok:
		return _error(baked.error)
	var parking: Variant = options.get("parking", doc.graph.get("parking", {}))
	if not parking is Dictionary or parking.size()>MAX_PARKING:
		return _error("Invalid parking table or exceeds parking budget.")
	for parking_id: Variant in parking:
		if not Codec.valid_id(parking_id):
			return _error("Invalid parking ID.")
	var tiles: Dictionary = {}
	var lanes: Dictionary = {}
	var ports: Dictionary = {}
	var turns: Dictionary = {}
	var lots: Dictionary = {}
	for id: String in _keys(baked.segments):
		var span: Dictionary = baked.segments[id]
		var profile: Dictionary = baked.profiles[span.profile_id]
		var owner := "%s/road/%s" % [map_id,id]
		if not _tile_faces(tiles,span.faces,"pavement",owner,profile.surface):
			return _error("Pavement out of world or tile budget: "+id)
		if float(span.stations_m[-1])>MAX_SEGMENT_M:
			return _error("Subdivide authored segments longer than 2.5 km: "+id)
		var paint := _paint(span,profile)
		for kind: String in _keys(paint):
			if not _tile_faces(tiles,paint[kind],"markings",owner+"/"+kind,kind):
				return _error("Paint out of world or tile budget: "+id)
		_append_lanes(lanes,ports,owner,span,profile,baked.nodes)
	for id: String in _keys(baked.junctions):
		var node: Dictionary = baked.junctions[id]
		var owner := "%s/junction/%s" % [map_id,id]
		if not _tile_faces(tiles,node.faces,"pavement",owner,"junction"):
			return _error("Junction out of world or tile budget: "+id)
		var port: Dictionary = ports.get(id,{})
		for inbound: String in port.get("in",[]):
			for outbound: String in port.get("out",[]):
				var from: Dictionary = lanes[inbound]
				var to: Dictionary = lanes[outbound]
				if from.road == to.road:
					continue # No implicit U-turn or same-XY cross-deck movement.
				var key := inbound+">"+outbound
				if turns.size() >= MAX_TURNS:
					return _error("Lane connection budget exceeded.")
				turns[key] = {"junction":owner,"from":inbound,"to":outbound,"grade":int(node.grade),
					"path_mm":[from.center_mm.back(),_point_mm(baked.nodes[id].position),to.center_mm.front()]}
	for id: Variant in _keys(parking):
		if not Codec.valid_id(id):
			return _error("Invalid parking ID.")
		var lot := _parking_record(map_id,id,parking[id],baked,lanes)
		if not lot.ok:
			return _error("Parking '%s': %s" % [id,lot.error])
		if not _tile_faces(tiles,lot.faces,"parking",lot.record.id,"parking"):
			return _error("Parking out of world or tile budget: "+id)
		lots[lot.record.id]=lot.record
	var recipe := {"lanes":lanes,"junction_turns":turns,"parking_links":lots}
	var border := _borders(tiles)
	var old: Variant = options.get("previous", {})
	var previous_tiles: Dictionary = {}
	if old is Dictionary and old.get("manifest",{}).get("schema")==VERSION \
			and old.manifest.get("map_id")==map_id and old.manifest.get("base_sha256")==base:
		previous_tiles = old.get("chunks",{})
	var changed := PackedStringArray()
	var reused := PackedStringArray()
	var removed := PackedStringArray()
	var indexes: Dictionary = {}
	var result: Dictionary = {}
	for key: String in _keys(tiles):
		var body: Dictionary = tiles[key]
		body.borders=border.get(key,{})
		var digest := _digest(body)
		var prior: Dictionary = previous_tiles.get(key,{})
		if prior.get("digest")==digest and _digest(prior.get("body",{}))==digest:
			result[key]=prior
			reused.append(key)
		else:
			result[key]={"digest":digest,"body":body}
			changed.append(key)
		indexes[key]=digest
	for key: String in _keys(previous_tiles):
		if not result.has(key):
			removed.append(key)
	var manifest := {"schema":VERSION,"map_id":map_id,"base_sha256":base,"source_revision":supplied,
		"document_revision":doc.revision,"tile_size_m":TILE_M,"recipe_sha256":_digest(recipe),"chunks":indexes}
	manifest["revision"]=_digest(manifest)
	return {"ok":true,"error":"","recipe":recipe,"chunks":result,"manifest":manifest,
		"changed":changed,"removed":removed,"reused":reused}


## Host integrity check before an in-process candidate can become active.
## External bytes still require the pack reader's independent size/schema checks.
static func verify_snapshot(snapshot: Dictionary) -> bool:
	if not snapshot.get("ok",false) or not snapshot.get("manifest") is Dictionary 			or not snapshot.get("recipe") is Dictionary or not snapshot.get("chunks") is Dictionary:
		return false
	var manifest: Dictionary=snapshot.manifest.duplicate()
	var revision: Variant=manifest.get("revision")
	manifest.erase("revision")
	if manifest.get("schema")!=VERSION or manifest.get("tile_size_m")!=TILE_M 			or not manifest.get("chunks") is Dictionary or manifest.chunks.size()!=snapshot.chunks.size() 			or _digest(manifest)!=revision or _digest(snapshot.recipe)!=manifest.get("recipe_sha256"):
		return false
	for key: Variant in manifest.chunks:
		var item: Variant=snapshot.chunks.get(key)
		if not item is Dictionary or item.get("digest")!=manifest.chunks[key] 				or _digest(item.get("body",{}))!=item.digest:
			return false
	return true


## Single triangle owner: pass the same returned faces to visual and collision
## consumer. Painted triangles are never present in the physical channels.
static func faces_for(body: Dictionary, channel: String, origin: Vector3 = Vector3.ZERO) -> PackedVector3Array:
	var out:=PackedVector3Array()
	for owner: String in _keys(body.get(channel,{})):
		for triangle: Array in body[channel][owner].triangles_mm:
			for point: Array in triangle:
				out.append(_from_mm(point)-origin)
	return out


static func _append_lanes(lanes: Dictionary, ports: Dictionary, owner: String, span: Dictionary,
		profile: Dictionary, nodes: Dictionary) -> void:
	var width: float=profile.lane_width_m
	var across := float(profile.lanes_forward+profile.lanes_reverse)*width
	for forward: bool in [true,false]:
		var n: int=profile.lanes_forward if forward else profile.lanes_reverse
		for i: int in n:
			# A lane ID depends on author identity, not array enumeration, chunk,
			# width or station subdivision. Ordinals start at the direction split.
			var lane := "%s/%s/%d" % [owner,"forward" if forward else "reverse",i]
			var offset := -across*.5+(float(profile.lanes_reverse)+(float(i)+.5)*(1.0 if forward else -1.0))*width
			var path: Array=[]
			for j: int in span.centerline.size():
				var k: int = j if forward else span.centerline.size()-1-j
				path.append(_point_mm(_offset(span,profile,k,offset)))
			var a: String=span.from if forward else span.to
			var b: String=span.to if forward else span.from
			lanes[lane]={"road":owner,"from":a,"to":b,"grade_from":int(nodes[a].grade),"grade_to":int(nodes[b].grade),
				"forward":forward,"lane_index":i,"width_mm":roundi(width*UNIT_MM),"center_mm":path,
				"speed_mph":int(LIMITS.get(profile.kind,25)) if profile.speed_limit_mph==null else int(profile.speed_limit_mph),
				"speed_source":"class_default" if profile.speed_source==null else profile.speed_source}
			var outbound: Dictionary=ports.get_or_add(a,{"in":[],"out":[]})
			var inbound: Dictionary=ports.get_or_add(b,{"in":[],"out":[]})
			outbound.out.append(lane)
			inbound.in.append(lane)


static func _paint(span: Dictionary, profile: Dictionary) -> Dictionary:
	var faces: Dictionary={}
	for i: int in profile.mark_offsets_m.size():
		var offset: float=profile.mark_offsets_m[i]
		var kind: String=profile.mark_kinds[i]
		var triangles: PackedVector3Array=faces.get(kind,PackedVector3Array())
		for j: int in range(1,span.centerline.size()):
			var left_a := _offset(span,profile,j-1,offset-PAINT_HALF_M)
			var left_b := _offset(span,profile,j,offset-PAINT_HALF_M)
			var right_a := _offset(span,profile,j-1,offset+PAINT_HALF_M)
			var right_b := _offset(span,profile,j,offset+PAINT_HALF_M)
			var lo: float=span.stations_m[j-1]
			var hi: float=span.stations_m[j]
			if kind != "lane":
				triangles.append_array(PackedVector3Array([left_a,left_b,right_a,left_b,right_b,right_a]))
				continue
			# Anchor paint to the uncut authored station, never to chunk entry.
			for section: int in range(floori(lo/PAINT_STEP_M),floori(hi/PAINT_STEP_M)+1):
				var dash0:=maxf(lo,section*PAINT_STEP_M)
				var dash1:=minf(hi,section*PAINT_STEP_M+PAINT_DASH_M)
				if dash1<=dash0+.001:
					continue
				var ta: float=(dash0-lo)/(hi-lo)
				var tb: float=(dash1-lo)/(hi-lo)
				var a:=left_a.lerp(left_b,ta)
				var b:=left_a.lerp(left_b,tb)
				var c:=right_a.lerp(right_b,ta)
				var d:=right_a.lerp(right_b,tb)
				triangles.append_array(PackedVector3Array([a,b,c,b,d,c]))
		faces[kind]=triangles
	return faces


static func _offset(span: Dictionary, profile: Dictionary, frame: int, right_m: float) -> Vector3:
	var middle: Vector3=span.centerline[frame]
	if right_m<0.0:
		return middle.lerp(span.left[frame],-right_m/float(profile.left_m))
	return middle.lerp(span.right[frame],right_m/float(profile.right_m))


static func _parking_record(map_id: String, id: String, spec: Variant, baked: Dictionary,
		lanes: Dictionary) -> Dictionary:
	if not spec is Dictionary or spec.size()!=3 or not spec.get("segment") is String \
			or not spec.get("polygon") is Array or spec.polygon.size()<3 or spec.polygon.size()>32:
		return _error("Expected one segment, access point and polygon (3–32 corners).")
	var sid: String=spec.segment
	var span: Dictionary=baked.segments.get(sid,{})
	if span.is_empty():
		return _error("Missing access road.")
	var a: Variant=_vector(spec.get("access"))
	if a==null or int(baked.nodes[span.from].grade)!=0 or int(baked.nodes[span.to].grade)!=0:
		return _error("Parking needs an explicit, ground-level access point.")
	var outline := PackedVector3Array()
	for p: Variant in spec.polygon:
		var q: Variant=_vector(p)
		if q==null:
			return _error("Invalid lot position.")
		outline.append(q)
	if not Baker._simple_outline(outline):
		return _error("Lot outline crosses or duplicates an edge.")
	var closest := INF
	var frame := 0
	var is_left := false
	var t := 0.0
	for left: bool in [true,false]:
		var rim: PackedVector3Array=span.left if left else span.right
		for j: int in range(1,rim.size()):
			var pa: Vector3=rim[j-1]
			var pb: Vector3=rim[j]
			var ab := pb-pa
			var along := clampf((a-pa).dot(ab)/ab.length_squared(),0.0,1.0)
			var distance: float=(a-pa.lerp(pb,along)).length()
			if distance < closest:
				closest=distance
				frame=j
				is_left=left
				t=along
	if closest>.02 or t<.02 or t>.98:
		return _error("Access must meet a road edge away from a junction/section end.")
	var shared := false
	var rim: PackedVector3Array=span.left if is_left else span.right
	var r0: Vector3=rim[frame-1]
	var r1: Vector3=rim[frame]
	var mid: Vector3=span.centerline[frame-1].lerp(span.centerline[frame],t)
	var edge_heading := _xz(r1-r0).normalized()
	var out := Vector2(-edge_heading.y,edge_heading.x)
	if out.dot(_xz(a-mid))<0.0:
		out=-out
	var mouth := 0.0
	for i: int in outline.size():
		var p:=outline[i]
		var q:=outline[(i+1)%outline.size()]
		if _xz(p-a).dot(out)<-.02 or absf(p.y-a.y)>2.0:
			return _error("Lot must stay outside the travel edge and close to the entrance grade.")
		var nearest := Geometry3D.get_closest_point_to_segment(a,p,q)
		if nearest.distance_to(a)<.02 and absf(_xz(p-a).dot(out))<.02 and absf(_xz(q-a).dot(out))<.02:
			var edge := r1-r0
			var pa := (p-r0).dot(edge)/edge.length_squared()
			var pb := (q-r0).dot(edge)/edge.length_squared()
			if minf(pa,pb)>=.002 and maxf(pa,pb)<=.998 \
					and p.distance_to(r0.lerp(r1,pa))<.02 and q.distance_to(r0.lerp(r1,pb))<.02:
				shared=true
				mouth=p.distance_to(q)
	if not shared or mouth<2.45:
		return _error("Lot needs a shared road edge at least 2.45 m wide and an aligned elevation.")
	var faces := Baker._faces_for(outline)
	if faces.is_empty():
		return _error("Lot does not triangulate.")
	var owner := "%s/road/%s" % [map_id,sid]
	var candidates := {"forward":"","reverse":""}
	for lane: String in _keys(lanes):
		if lanes[lane].road==owner:
			var direction := "forward" if lanes[lane].forward else "reverse"
			# Largest ordinal is the outermost lane in that direction.
			if candidates[direction].is_empty() or int(lanes[lane].lane_index)>int(lanes[candidates[direction]].lane_index):
				candidates[direction]=lane
	var curbside: String=candidates.reverse if is_left else candidates.forward
	if curbside.is_empty():
		return _error("No legal curb-side lane at the entrance.")
	var lane_path: Array=lanes[curbside].center_mm
	var k0: int = span.centerline.size()-frame if is_left else frame-1
	var k1: int = k0-1 if is_left else k0+1
	var drive := _from_mm(lane_path[k0]).lerp(_from_mm(lane_path[k1]),t)
	var lot_id := "%s/parking/%s" % [map_id,id]
	var apron: Vector3 = a + Vector3(out.x,0,out.y)*1.5
	if not Geometry2D.is_point_in_polygon(_xz(apron), PackedVector2Array(Array(outline).map(func(p: Vector3)->Vector2: return _xz(p)))):
		return _error("Entrance has insufficient usable depth.")
	return {"ok":true,"faces":faces,"record":{"id":lot_id,"road":owner,"lane":curbside,
		"entry_mm":[_point_mm(drive),_point_mm(a),_point_mm(apron)],"exit_mm":[_point_mm(apron),_point_mm(a),_point_mm(drive)],
		"polygon_mm":Array(outline).map(func(p: Vector3)->Array: return _point_mm(p))}}


static func _tile_faces(tiles: Dictionary, triangles: PackedVector3Array, channel: String, owner: String, material: String) -> bool:
	for i: int in range(0,triangles.size(),3):
		var a: Vector3=triangles[i]
		var b: Vector3=triangles[i+1]
		var c: Vector3=triangles[i+2]
		var span_min := a.min(b).min(c)
		var span_max := a.max(b).max(c)
		if maxf(span_min.abs().length(),span_max.abs().length())>WORLD_LIMIT_M:
			return false
		var low := Vector2i(floori(span_min.x/TILE_M),floori(span_min.z/TILE_M))
		var high := Vector2i(floori(span_max.x/TILE_M),floori(span_max.z/TILE_M))
		if (high.x-low.x+1)*(high.y-low.y+1)>64:
			return false # Insist that authors subdivide very long straight spans.
		for z: int in range(low.y,high.y+1):
			for x: int in range(low.x,high.x+1):
				var polygon: Array[Vector3]=[a,b,c]
				polygon=_clip(_clip(polygon,0,x*TILE_M,true),0,(x+1)*TILE_M,false)
				polygon=_clip(_clip(polygon,2,z*TILE_M,true),2,(z+1)*TILE_M,false)
				for k: int in range(2,polygon.size()):
					var p0 := _point_mm(polygon[0])
					var p1 := _point_mm(polygon[k-1])
					var p2 := _point_mm(polygon[k])
					var area: int=(p1[0]-p0[0])*(p2[2]-p0[2])-(p1[2]-p0[2])*(p2[0]-p0[0])
					if area==0:
						continue
					var key := "%d,%d" % [x,z]
					if not tiles.has(key) and tiles.size()>=MAX_CHUNKS:
						return false
					var body: Dictionary=tiles.get_or_add(key,{"tile":[x,z],"pavement":{},"markings":{},"parking":{}})
					var record: Dictionary=body[channel].get_or_add(owner,{"surface":material,"triangles_mm":[]})
					if record.triangles_mm.size()>=MAX_TILE_EDGES:
						return false
					record.triangles_mm.append([p0,p1,p2] if area>0 else [p0,p2,p1])
	return true


static func _clip(poly: Array[Vector3], axis: int, value: float, lower: bool) -> Array[Vector3]:
	var result: Array[Vector3]=[]
	if poly.is_empty():
		return result
	var from: Vector3=poly.back()
	var previous := from[axis]>=value if lower else from[axis]<=value
	for to: Vector3 in poly:
		var inside := to[axis]>=value if lower else to[axis]<=value
		if previous!=inside:
			# Always interpolate low→high. Shared boundaries quantize identically
			# even when an adjacent triangle enumerates its edge in reverse.
			var a := from if from[axis]<to[axis] else to
			var b := to if from[axis]<to[axis] else from
			var crossed := a.lerp(b,(value-a[axis])/(b[axis]-a[axis]))
			crossed[axis]=value
			result.append(crossed)
		if inside:
			result.append(to)
		from=to
		previous=inside
	return result


static func _borders(tiles: Dictionary) -> Dictionary:
	var output := {}
	for key: String in _keys(tiles):
		var body: Dictionary=tiles[key]
		var boundaries := [{},{},{},{}]
		for channel: String in CHANNELS:
			for owner: String in body[channel]:
				var record: Dictionary=body[channel][owner]
				for triangle: Array in record.triangles_mm:
					for i: int in 3:
						var a: Array=triangle[i]
						var b: Array=triangle[(i+1)%3]
						for side: int in 4:
							var axis := 0 if side<2 else 2
							var offset: int=body.tile[0 if axis==0 else 1]
							var boundary := (offset+side%2)*TILE_M*UNIT_MM
							if a[axis]==boundary and b[axis]==boundary:
								var lhs := str(a)
								var rhs := str(b)
								var signature := "%s/%s/%s:%s" % [channel,owner,lhs if lhs<rhs else rhs,rhs if lhs<rhs else lhs]
								boundaries[side][signature]=true
		var aliases := ["west","east","north","south"]
		var digests := {}
		for i: int in aliases.size():
			digests[aliases[i]]=_digest(_keys(boundaries[i]))
		output[key]=digests
	return output


static func _vector(p: Variant) -> Variant:
	if not p is Array or p.size()!=3:
		return null
	for n: Variant in p:
		if not (n is int or n is float) or not is_finite(float(n)) or absf(float(n))>WORLD_LIMIT_M:
			return null
	return Vector3(p[0],p[1],p[2])


static func _keys(table: Dictionary) -> Array:
	var keys := table.keys()
	keys.sort()
	return keys


static func _digest(value: Variant) -> String:
	return JSON.stringify(value,"",true,true).sha256_text()


static func _point_mm(value: Vector3) -> Array:
	return [roundi(value.x*UNIT_MM),roundi(value.y*UNIT_MM),roundi(value.z*UNIT_MM)]


static func _from_mm(value: Array) -> Vector3:
	return Vector3(value[0],value[1],value[2])/UNIT_MM


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)


static func _error(message: String) -> Dictionary:
	return {"ok":false,"error":message}
