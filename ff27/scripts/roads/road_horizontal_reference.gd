## Read-only compiled reference line shared by directional pavement consumers.
## It is not a new route graph. Every accepted frame binds to an exact source
## span (identity, metre endpoints, direction, and grade separation).
extends RefCounted

const SCHEMA := "road-horizontal-chain-v1"
const MAX_CHAINS := 1800
const MAX_ROWS := 4800
const MAX_POINTS := 140000
const MAX_MOVE_M := 3.0
const EDGE_M := 0.018
const TANGENT_DOT := 0.999985 # within about one third degree at a welded port

var _native_rows: Dictionary = {}
var _source_ids: Dictionary = {}
var count := 0
var tiles: Dictionary = {}


static func binding_for(row:Array)->Array:
	return [str(row[9]),float(row[0]),float(row[1]),float(row[4]),
		float(row[2]),float(row[3]),float(row[5])] if row.size()>=10 else []


static func _key(binding:Array)->Array:
	if binding.size()!=7 or str(binding[0]).is_empty():
		return []
	var key:Array=[str(binding[0])]
	for i in range(1,binding.size()):
		var v:Variant=binding[i]
		if (not v is int and not v is float) or not is_finite(float(v)) or absf(float(v))>30000.0:
			return []
		key.append(roundi(float(v)*1000.0))
	return key


## Validate atomically. If any selected chain is stale, oversized, nonmonotone,
## or disconnected, all previous good references remain untouched. The caller
## verifies authoritative source-pack hashes before invoking this binding step.
func replace(doc:Dictionary,roads:Dictionary)->bool:
	var chains:Variant=doc.get("chains")
	if doc.get("schema")!=SCHEMA or not chains is Array or chains.is_empty() or chains.size()>MAX_CHAINS:
		return false
	var wanted: Dictionary={}
	var source_ids:Dictionary={}
	var ids:Dictionary={}
	var points:=0
	for chain:Variant in chains:
		if not chain is Dictionary or not chain.get("rows") is Array or chain.rows.is_empty():
			return false
		var name:=str(chain.get("id",""))
		var total:=float(chain.get("total_m",-1.0))
		if name.is_empty() or ids.has(name) or not is_finite(total) or total<=0.0 or total>30000.0:
			return false
		ids[name]=true
		var end_s:=0.0
		var last_position:=Vector2.INF
		var last_tangent:=Vector2.ZERO
		var last_tier:=INF
		for entry:Variant in chain.rows:
			if not entry is Dictionary or not entry.get("binding") is Array or not entry.get("span_m") is Array \
					or not entry.get("samples") is Array or not entry.get("reversed") is bool:
				return false
			var key:=_key(entry.binding)
			var span:Array=entry.span_m
			if key.is_empty() or wanted.has(key) or span.size()!=2 or wanted.size()>=MAX_ROWS:
				return false
			var lo:=float(span[0])
			var hi:=float(span[1])
			if not is_finite(lo) or not is_finite(hi) or absf(lo-end_s)>EDGE_M or hi-lo<0.06 or hi>total+EDGE_M:
				return false
			var samples:Array=entry.samples
			points+=samples.size()
			if samples.size()<2 or points>MAX_POINTS:
				return false
			var source_a:=Vector2(entry.binding[1],entry.binding[2])
			var source_b:=Vector2(entry.binding[4],entry.binding[5])
			if source_a.distance_to(source_b)<0.06:
				return false
			var parsed:=_samples(samples,source_a,source_b,bool(entry.reversed),hi-lo)
			if parsed.is_empty():
				return false
			if last_position.is_finite():
				var start_tier:=float(entry.binding[6] if entry.reversed else entry.binding[3])
				if last_position.distance_to(parsed.first[0])>EDGE_M or last_tangent.dot(parsed.first[1])<TANGENT_DOT \
						or absf(last_tier-start_tier)>0.0005:
					return false
			last_position=parsed.last[0]
			last_tangent=parsed.last[1]
			last_tier=float(entry.binding[3] if entry.reversed else entry.binding[6])
			source_ids[key[0]]=true
			wanted[key]={"id":name,"lo":lo,"hi":hi,"reverse":entry.reversed,
				"knots":parsed.knots}
			end_s=hi
		if absf(end_s-total)>EDGE_M:
			return false
	var verified:=0
	var accepted_tiles:Dictionary={}
	for tile:Variant in roads:
		var tile_roads:Variant=roads[tile]
		if not tile_roads is Array:
			return false
		for row:Array in tile_roads:
			if row.size()<10 or not source_ids.has(str(row[9])):
				continue
			var key:=_key(binding_for(row))
			if wanted.has(key):
				if wanted[key].has("source") or row[8] not in ["FT","TF"] or bool(wanted[key].reverse)!=(row[8]=="TF"):
					return false
				wanted[key].source=true
				accepted_tiles[tile]=true
				verified+=1
	if verified!=wanted.size():
		return false
	_native_rows=wanted
	_source_ids=source_ids
	tiles=accepted_tiles
	count=verified
	return true


static func _samples(raw:Array,a:Vector2,b:Vector2,reverse:bool,span:float)->Dictionary:
	var native:=PackedFloat64Array()
	var prior_s:=-1.0
	var prior_t:=-1.0
	var prior_projection:=-INF
	var travel:=a.direction_to(b)*(-1.0 if reverse else 1.0)
	var first:Array=[]
	var last:Array=[]
	for sample:Variant in raw:
		if not sample is Array or sample.size()!=6:
			return {}
		for value:Variant in sample:
			if (not value is int and not value is float) or not is_finite(float(value)):
				return {}
		var ds:=float(sample[0])
		var t:=float(sample[1])
		var pr:=1.0-t if reverse else t
		var p:=Vector2(sample[2],sample[3])
		var tangent:=Vector2(sample[4],sample[5])
		var projection:float=p.dot(travel)
		if ds<0.0 or ds>span+EDGE_M or pr<0.0 or pr>1.0 or pr<=prior_t or ds<=prior_s \
				or absf(tangent.length()-1.0)>0.002 or tangent.dot(travel)<=0.08 or projection<=prior_projection:
			return {}
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p,a,b))>MAX_MOVE_M:
			return {}
		if first.is_empty():
			if ds>EDGE_M or pr>0.00001 or p.distance_to(b if reverse else a)>EDGE_M:
				return {}
			first=[p,tangent]
		last=[p,tangent]
		native.append_array(PackedFloat64Array([t,ds,p.x,p.y,tangent.x,tangent.y]))
		prior_s=ds
		prior_t=pr
		prior_projection=projection
	if absf(prior_s-span)>EDGE_M or prior_t<0.99999 or Vector2(last[0]).distance_to(a if reverse else b)>EDGE_M:
		return {}
	return {"knots":native,"first":first,"last":last}


func row_spec(row:Array)->Dictionary:
	if row.size()<10 or not _source_ids.has(str(row[9])):
		return {}
	return _native_rows.get(_key(binding_for(row)),{})


static func at_native(spec:Dictionary,source_t:float)->Dictionary:
	if spec.is_empty():
		return {}
	var knots:PackedFloat64Array=spec.knots
	var flip:bool=spec.reverse
	var low:=0
	var high:=knots.size()/6-1
	var t:=clampf(source_t,0.0,1.0)
	while high-low>1:
		var mid: int=(low+high)/2
		if knots[mid*6]<t if not flip else knots[mid*6]>t:
			low=mid
		else:
			high=mid
	var i:=low*6
	var j:=high*6
	var u:=clampf(inverse_lerp(knots[i],knots[j],t),0.0,1.0)
	var p:=Vector2(knots[i+2],knots[i+3]).lerp(Vector2(knots[j+2],knots[j+3]),u)
	var raw:=Vector2(knots[i+4],knots[i+5]).lerp(Vector2(knots[j+4],knots[j+5]),u)
	return {"position":p,"tangent":raw.normalized()*(-1.0 if flip else 1.0),
		"station_m":float(spec.lo)+lerpf(knots[i+1],knots[j+1],u),"chain_id":spec.id}


static func native_stations(spec:Dictionary,start:float,end:float)->PackedFloat64Array:
	var result:=PackedFloat64Array()
	if spec.is_empty():
		return result
	var knots:PackedFloat64Array=spec.knots
	for i in range(0,knots.size(),6):
		var t:=knots[i]
		if t>start+0.00001 and t<end-0.00001:
			result.append(t)
	result.sort()
	return result


## Invert certified arclength for NPC/walker/navigation consumers. Use the
## segment's native axis: station zero means its source start, even when
## the fitted chain was authored in the other direction.
static func native_t_at_distance(spec:Dictionary,from_native_start:float)->float:
	if spec.is_empty():
		return 0.0
	var knots:PackedFloat64Array=spec.knots
	var length:float=float(spec.hi)-float(spec.lo)
	var native_distance:=clampf(from_native_start,0.0,length)
	var station:float=length-native_distance if spec.reverse else native_distance
	var low:=0
	var high:=knots.size()/6-1
	while high-low>1:
		var mid: int=(low+high)/2
		if knots[mid*6+1]<station:
			low=mid
		else:
			high=mid
	var i:=low*6
	var j:=high*6
	var u:=clampf(inverse_lerp(knots[i+1],knots[j+1],station),0.0,1.0)
	return lerpf(knots[i],knots[j],u)



static func nearest_native(spec:Dictionary,point:Vector2)->Dictionary:
	if spec.is_empty():
		return {}
	var knots:PackedFloat64Array=spec.knots
	var best:=INF
	var match_:Dictionary={}
	for i in range(0,knots.size()-6,6):
		var j:=i+6
		var a:=Vector2(knots[i+2],knots[i+3])
		var b:=Vector2(knots[j+2],knots[j+3])
		var ab:=b-a
		if ab.length_squared()<0.000001:
			continue
		var ratio:=clampf((point-a).dot(ab)/ab.length_squared(),0.0,1.0)
		var projected:=a.lerp(b,ratio)
		var score:=point.distance_squared_to(projected)
		if score<best:
			best=score
			match_={"position":projected,"t":lerpf(knots[i],knots[j],ratio)}
	return match_
