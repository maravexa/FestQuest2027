## Compact lane markings on the shipping crowned asphalt. Street presence and
## approximate extent come from City records; game widths and sides are not surveyed.
extends RefCounted

const Census := preload("res://ff27/data/rochester/rochester_active_transportation_records.gd")
const Stamp := preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const ROAD_PACK := "res://ff27/data/rochester/rochester.gis.gz"
const BAKE_PATH := "res://ff27/data/rochester/rochester-bicycle-paint.bin.gz"
# Bump for a change to paint tessellation, offsets or symbol geometry. Actual live
# section inputs are validated independently for each tile (including authored edits).
const BAKE_SCHEMA := 1
const MAX_BAKE_BYTES := 12 * 1024 * 1024
const MAX_TILE_VERTICES := 100_000
const LANE_WIDTH_M := 1.25
const GUTTER_M := 0.17
const MARK_WIDTH_M := 0.11
const MIN_TWO_WAY_VEHICLE_M := 2.75
const CROSSING_BUFFER_M := 5.8
const SYMBOL_EVERY_M := 31.0
const PROVENANCE := "city_dedicated_lane_location_game_cross_section"

var by_tile: Dictionary={}
var count:=0
var covered_m:=0.0
var features:Dictionary={}
var corridors:Dictionary={}
var baked_tiles := 0
var rebuilt_tiles := 0
var _bake_records: Dictionary = {}


## Scene callers retain a budgeted fallback. Production boot uses the same
## compile on its exclusive data worker instead of marching the whole city
## across display frames. Neither path creates a mesh or edits the road rows.
func prepare(rows_by_tile:Dictionary,sample_sections:Callable,tick:Callable=Callable(),custom_patch:Dictionary={}) -> void:
	if not _begin_prepare(rows_by_tile):
		return
	for key: String in rows_by_tile:
		var inputs:=_tile_inputs(key,rows_by_tile[key],sample_sections,custom_patch)
		if inputs.is_empty():
			continue
		var faces:=PackedVector3Array()
		var layouts:Array[Dictionary]=[]
		for part:Array in inputs:
			if tick.is_valid():
				await tick.call()
			_compile_row(faces,layouts,part)
		_publish_tile(key,{"faces":faces,"rows":layouts})


func prepare_static(rows_by_tile:Dictionary,sample_sections:Callable,custom_patch:Dictionary={},
		record_bake := false) -> void:
	if not _begin_prepare(rows_by_tile):
		return
	var baked := {} if record_bake else _read_bake()
	for key: String in rows_by_tile:
		var inputs:=_tile_inputs(key,rows_by_tile[key],sample_sections,custom_patch)
		if inputs.is_empty():
			continue
		var digest:=_tile_digest(inputs)
		var cached:Variant=baked.get(key)
		var payload:Dictionary
		if _accept_cached(cached,digest):
			payload=cached[1]
			baked_tiles+=1
		else:
			payload=_compile_tile(inputs)
			rebuilt_tiles+=1
		_publish_tile(key,payload)
		if record_bake:
			_bake_records[key]=[digest,payload]


func bake_bytes() -> PackedByteArray:
	return var_to_bytes({"schema":BAKE_SCHEMA,"tiles":_bake_records}).compress(FileAccess.COMPRESSION_GZIP)


static func _read_bake() -> Dictionary:
	if not FileAccess.file_exists(BAKE_PATH):
		return {}
	var blob:=FileAccess.get_file_as_bytes(BAKE_PATH).decompress_dynamic(MAX_BAKE_BYTES,FileAccess.COMPRESSION_GZIP)
	if blob.is_empty():
		return {}
	var cache:Variant=bytes_to_var(blob)
	if not cache is Dictionary or cache.get("schema")!=BAKE_SCHEMA or not cache.get("tiles") is Dictionary:
		return {}
	return cache.tiles


static func _tile_digest(inputs: Array) -> PackedByteArray:
	var h:=HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(var_to_bytes(inputs))
	return h.finish()


static func _accept_cached(candidate:Variant,fingerprint:PackedByteArray) -> bool:
	if not candidate is Array or candidate.size()!=2 or candidate[0]!=fingerprint:
		return false
	var content:Variant=candidate[1]
	if not content is Dictionary or not content.get("faces") is PackedVector3Array or not content.get("rows") is Array:
		return false
	if content.faces.size()>MAX_TILE_VERTICES or content.faces.size()%3!=0 or content.rows.size()>300:
		return false
	for row:Variant in content.rows:
		if not row is Dictionary or not row.get("features") is Array or not row.get("meters") is float:
			return false
		for fid: Variant in row.features:
			if not Census.BIKE_FEATURES.has(fid):
				return false
	return true


func _begin_prepare(rows_by_tile:Dictionary) -> bool:
	by_tile.clear()
	count=0
	covered_m=0.0
	features.clear()
	corridors.clear()
	_bake_records.clear()
	baked_tiles=0
	rebuilt_tiles=0
	return not rows_by_tile.is_empty() and FileAccess.get_sha256(ROAD_PACK)==Census.GIS_SHA


static func _tile_inputs(key:String,input:Array,sample_sections:Callable,custom_patch:Dictionary) -> Array:
	var result:Array=[]
	var tile_cuts:Dictionary=custom_patch.get("cuts",{}) if key==str(custom_patch.get("tile_key","")) else {}
	for row_index in input.size():
		var row:Array=input[row_index]
		if row.size()<10 or absf(float(row[4]))>0.001 or absf(float(row[5]))>0.001 or float(row[6])<4.17:
			continue
		var parts:Array=Census.BIKE_ROWS.get(_key(row),[])
		if parts.is_empty():
			continue
		var sections:Array=sample_sections.call(row,tile_cuts.get(row_index,{}))
		if sections.size()<2:
			continue
		# Only these fields are consumed by paint. Geometry and extent changes
		# invalidate their own tile; unrelated material parameters do not.
		var frames:Array=[]
		for frame:Dictionary in sections:
			frames.append({"left":frame.left,"right":frame.right,"mid":frame.mid,"width":frame.width,
				"station":frame.station,"opening_a":frame.opening_a,"opening_b":frame.opening_b})
		var modes:Array=[]
		for part:Array in parts:
			modes.append(Census.BIKE_FEATURES.get(int(part[0]),[]))
		result.append([row,frames,parts,modes])
	return result


static func _compile_tile(inputs:Array) -> Dictionary:
	var output:=PackedVector3Array()
	var accepted: Array[Dictionary]=[]
	for part:Array in inputs:
		_compile_row(output,accepted,part)
	return {"faces":output,"rows":accepted}


static func _compile_row(faces:PackedVector3Array,layouts:Array[Dictionary],part:Array) -> void:
	var layout:=_plan_row(faces,part[0],part[1],part[2])
	if not layout.is_empty():
		layouts.append(layout)


func _publish_tile(key:String,content:Dictionary) -> void:
	for layout:Dictionary in content.rows:
		count+=1
		covered_m+=float(layout.meters)
		for fid:int in layout.features:
			features[fid]=true
			corridors[Census.BIKE_FEATURES[fid][0]]=true
	if not content.faces.is_empty():
		by_tile[key]=content


static func _key(row:Array)->String:
	return "%s@%d,%d,%d,%d"%[str(row[9]),roundi(float(row[0])*100.0),roundi(float(row[1])*100.0),
		roundi(float(row[2])*100.0),roundi(float(row[3])*100.0)]


static func _plan_row(faces:PackedVector3Array,row:Array,sections:Array,parts:Array)->Dictionary:
	var a:=Vector2(row[0],row[1])
	var b:=Vector2(row[2],row[3])
	var dir:=b-a
	var length_sq:=dir.length_squared()
	if length_sq<0.10:
		return {}
	var road_dir:=str(row[8])
	if road_dir not in ["FT","TF",""]:
		return {}
	var two_way:=road_dir.is_empty()
	var sides:Array[float]=[]
	if two_way:
		sides.assign([1.0,-1.0])
	else:
		sides.append(1.0 if road_dir=="FT" else -1.0)
	for entry:Dictionary in sections:
		if float(entry.width)-LANE_WIDTH_M-GUTTER_M<MIN_TWO_WAY_VEHICLE_M:
			return {}
	var sampled:=Stamp._approach(sections,true)
	var length:float=sampled.length
	var first:Dictionary=sections[0]
	var last:Dictionary=sections[-1]
	var first_t:=(_xz(first.mid)-a).dot(dir)/length_sq
	var last_t:=(_xz(last.mid)-a).dot(dir)/length_sq
	if last_t-first_t<0.005:
		return {}
	var low:=CROSSING_BUFFER_M if bool(first.opening_a) else 0.0
	var high:=length-CROSSING_BUFFER_M if bool(last.opening_b) else length
	var ranges:Array[Vector2]=[]
	var owner_ids:Array[int]=[]
	for part:Array in parts:
		var fid:=int(part[0])
		var cfg:Array=Census.BIKE_FEATURES.get(fid,[])
		if cfg.is_empty() or (cfg[3]=="one") == two_way:
			continue
		var from:=maxf(low,_along(sampled,a,dir,length_sq,float(part[1])))
		var upto:=minf(high,_along(sampled,a,dir,length_sq,float(part[2])))
		if upto-from<0.38:
			continue
		ranges.append(Vector2(from,upto))
		if not owner_ids.has(fid):
			owner_ids.append(fid)
	if ranges.is_empty():
		return {}
	ranges.sort_custom(func(x:Vector2,y:Vector2)->bool: return x.x<y.x)
	var merged:Array[Vector2]=[]
	for span:Vector2 in ranges:
		if not merged.is_empty() and span.x<=merged[-1].y+0.0001:
			merged[-1]=Vector2(merged[-1].x,maxf(span.y,merged[-1].y))
		else:
			merged.append(span)
	var metres:=0.0
	var symbol_count:=0
	var tested: Array[Dictionary]=[]
	for span:Vector2 in merged:
		# Split at the exact road render/collider sections. Markings never
		# span a diagonally-crowned quad using an approximate road height.
		var stops:=PackedFloat32Array([span.x])
		for entry:Dictionary in sampled.elements:
			if float(entry.s)>span.x+0.0001 and float(entry.s)<span.y-0.0001:
				stops.append(float(entry.s))
		stops.append(span.y)
		for j in range(1,stops.size()):
			var u:=float(stops[j-1]); var v:=float(stops[j]);
			var frame_a:=Stamp._frame_at(sampled,u)
			var frame_b:=Stamp._frame_at(sampled,v)
			if frame_a.is_empty() or frame_b.is_empty():
				continue
			var out_a:=float(frame_a.width)-LANE_WIDTH_M-GUTTER_M
			var out_b:=float(frame_b.width)-LANE_WIDTH_M-GUTTER_M
			for sign_:float in sides:
				var x:=out_a*sign_; var y:=out_b*sign_;
				var half:=MARK_WIDTH_M*0.5
				var quad:=PackedVector2Array([Vector2(x-half,u),Vector2(x+half,u),Vector2(y+half,v),Vector2(y-half,v)])
				if Stamp._stamp(faces,sampled,quad) and tested.size()<2:
					tested.append({"world":Stamp._point_at(sampled,Vector2(lerpf(x,y,0.5),(u+v)*0.5)),"side":sign_})
		metres+=span.y-span.x
		# Use the continuous city-road material station so adjacent tile rows
		# cannot double-stamp a bike emblem on their common boundary.
		var base:float=first.station
		var until:=float(last.station)
		for j in range(ceili(minf(base,until)/SYMBOL_EVERY_M),floori(maxf(base,until)/SYMBOL_EVERY_M)+1):
			var at:=absf(float(j)*SYMBOL_EVERY_M-base)/maxf(0.001,absf(until-base))*length
			if at<span.x+1.1 or at>span.y-1.1:
				continue
			var form:=Stamp._frame_at(sampled,at)
			if form.is_empty():
				continue
			for side:float in sides:
				var lateral:float=(float(form.width)-LANE_WIDTH_M*0.5-GUTTER_M)*side
				if _bicycle(faces,sampled,Vector2(lateral,at),side):
					symbol_count+=1
	if tested.is_empty():
		return {}
	return {"source_id":str(row[9]),"features":owner_ids,"directions":sides,"meters":metres,
		"placed_symbols":symbol_count,"provenance":PROVENANCE,"probes":tested,"world_spans":merged}


static func _along(path:Dictionary,a:Vector2,d:Vector2,len2:float,t:float)->float:
	var entries:Array=path.elements
	for i in range(1,entries.size()):
		var before:float=(_xz(entries[i-1].section.mid)-a).dot(d)/len2
		var after:float=(_xz(entries[i].section.mid)-a).dot(d)/len2
		if t<=after+0.00001:
			return lerpf(float(entries[i-1].s),float(entries[i].s),clampf(inverse_lerp(before,after,t),0.0,1.0))
	return float(path.length)


static func _bicycle(faces:PackedVector3Array,path:Dictionary,origin:Vector2,sign_:float)->bool:
	var prior:=faces.size()
	# Side-view helmeted rider reads upright from an approaching lane.
	# Foreshorten across the game lane and stretch along travel, as paint
	# is viewed from near road height. Original vector silhouettes.
	var front:=Vector2(0.28,-0.39)
	var rear:=Vector2(-0.28,-0.39)
	for center:Vector2 in [front,rear]:
		for i in 9:
			var a:=Vector2.from_angle(TAU*float(i)/9.0)*Vector2(0.205,0.29)
			var b:=Vector2.from_angle(TAU*float(i+1)/9.0)*Vector2(0.205,0.29)
			var poly:=PackedVector2Array()
			for p:Vector2 in [a,b,b*0.73,a*0.73]:
				poly.append(origin+(center+p)*sign_)
			if not Stamp._stamp(faces,path,poly):
				faces.resize(prior)
				return false
	var crown:=PackedVector2Array()
	for i in 9:
		crown.append(origin+(Vector2(0.14,0.60)+Vector2.from_angle(TAU*float(i)/9.0)*Vector2(0.076,0.12))*sign_)
	if not Stamp._stamp(faces,path,crown):
		faces.resize(prior)
		return false
	for bar:Array in [[rear,Vector2(-0.12,-0.08)],[Vector2(-0.12,-0.08),front],
			[front,Vector2(0.22,-0.05)],[Vector2(0.22,-0.05),rear],
			[Vector2(-0.12,-0.08),Vector2(0.10,-0.39)],
			[Vector2(-0.13,0.08),Vector2(0.08,0.42)],
			[Vector2(0.07,0.38),Vector2(0.22,0.13)],
			[Vector2(0.22,0.13),Vector2(0.25,0.01)],
			[Vector2(-0.12,0.11),Vector2(0.02,-0.15)],[Vector2(0.02,-0.15),Vector2(-0.04,-0.34)]]:
		var a:Vector2=bar[0]; var b:Vector2=bar[1];
		var tangent:=a.direction_to(b).orthogonal()*0.028
		var poly:=PackedVector2Array([origin+(a+tangent)*sign_,origin+(b+tangent)*sign_,
			origin+(b-tangent)*sign_,origin+(a-tangent)*sign_])
		if not Stamp._stamp(faces,path,poly):
			faces.resize(prior)
			return false
	return true


func mount(root:Node3D,key:String,origin:Vector2,material:ShaderMaterial)->void:
	var layout:Dictionary=by_tile.get(key,{})
	if layout.is_empty():
		return
	var triangles:PackedVector3Array=layout.faces
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shift:=Vector3(origin.x,0.0,origin.y)
	for i in range(0,triangles.size(),3):
		var a:=triangles[i]; var b:=triangles[i+1]; var c:=triangles[i+2];
		tool.set_normal(-(b-a).cross(c-a).normalized())
		tool.add_vertex(a-shift)
		tool.add_vertex(b-shift)
		tool.add_vertex(c-shift)
	tool.index()
	var marking:=MeshInstance3D.new()
	marking.name="RochesterVerifiedBicycleMarkings"
	marking.mesh=tool.commit()
	marking.material_override=material
	marking.visibility_range_end=360.0
	marking.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marking.set_meta("stripe_layouts",layout.rows)
	root.add_child(marking)


static func _xz(p:Vector3)->Vector2:
	return Vector2(p.x,p.z)
