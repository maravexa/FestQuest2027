## Baked, bounded short-wave corrections on uninterrupted at-grade routes.
## Units in the pack are millimetres relative to the original road surface.
extends RefCounted
const PACK := "res://ff27/data/rochester/rochester-network-alignment.json.gz"
const BASE := "res://ff27/data/rochester/rochester.gis.gz"
const NORTH := "res://ff27/data/rochester/rochester-waterfront.gis.gz"
const MUNICIPAL := "res://ff27/data/rochester/rochester-municipal-roads.json.gz"
const REGIONAL_FIT := "res://ff27/data/rochester/rochester-regional-alignment.json.gz"
const CITY_SOURCES := preload("res://ff27/scripts/rochester/rochester_municipal_network.gd")
const CELL := 64.0
const MATCH := 1.05

var _routes := {}
var _edges := {}
var count := 0
var prepare_ms := 0
var regional_count := 0

func prepare(roads: Dictionary) -> void:
	var started:=Time.get_ticks_msec()
	_routes.clear()
	_edges.clear()
	count=0
	regional_count=0
	var city_sha := _sha_sources([BASE,NORTH,MUNICIPAL])
	var base_doc:=_read_aligned(PACK,city_sha)
	if base_doc.is_empty():
		return
	var regional_sha:=city_sha.duplicate()
	regional_sha.append_array(_sha_sources([CITY_SOURCES.AIRPORT,CITY_SOURCES.DEWITT,CITY_SOURCES.COMMODORE,CITY_SOURCES.REGIONAL]))
	var regional_doc:=_read_aligned(REGIONAL_FIT,regional_sha)
	# A mod can replace the road rows without replacing the file on disk.
	# Require both the actual at-grade span and the original feature ID.
	var current := {}
	for tile: Array in roads.values():
		for line: Array in tile:
			if line.size()>=10 and line[4]==0 and line[5]==0:
				current[[Vector2(line[0],line[1]),Vector2(line[2],line[3]),str(line[7])]]=str(line[9])
	var records: Array=base_doc.rows.duplicate()
	records.append_array(regional_doc.get("rows",[]))
	for ri in records.size():
		var r:Array=records[ri]
		var a:=Vector2(r[0],r[1])
		var b:=Vector2(r[2],r[3])
		var d:=b-a
		var route:=str(r[4])
		if current.get([a,b,route],"")!=str(r[5]):
			continue
		var values:=PackedInt32Array(r[6])
		if d.length_squared()<.01 or values.size()<2:
			continue
		var edge:=[a,d,1.0/d.length_squared(),values]
		var cells:Dictionary=_routes.get_or_add(route,{})
		var low:=Vector2i(((a.min(b)-Vector2.ONE*MATCH)/CELL).floor())
		var high:=Vector2i(((a.max(b)+Vector2.ONE*MATCH)/CELL).floor())
		for z in range(low.y,high.y+1):
			for x in range(low.x,high.x+1):
				cells.get_or_add(Vector2i(x,z),[]).append(edge)
		_edges[[a,b,route]]=values
		count+=1
		regional_count+=int(ri>=base_doc.rows.size())
	prepare_ms=Time.get_ticks_msec()-started

static func _sha_sources(paths:Array)->Array:
	var values:=[]
	for p:String in paths:
		values.append(FileAccess.get_sha256(p))
	return values


static func _read_aligned(path:String,expected:Array)->Dictionary:
	if not FileAccess.file_exists(path) or expected.has(""):
		return {}
	var bytes:=FileAccess.get_file_as_bytes(path).decompress_dynamic(32*1024*1024,FileAccess.COMPRESSION_GZIP)
	var doc:Variant=JSON.parse_string(bytes.get_string_from_utf8())
	if not doc is Dictionary or doc.get("schema")!=1 or doc.get("source_sha")!=expected or not doc.get("rows") is Array:
		return {}
	return doc



## Terrain loops get their own immutable edge lookup once during loading.
func row_curve(a:Vector2,b:Vector2,route:String,ga:float,gb:float)->PackedInt32Array:
	return _edges.get([a,b,route],PackedInt32Array()) if ga==0 and gb==0 else PackedInt32Array()

static func at_station(packed:PackedInt32Array,t:float)->float:
	var station:=clampf(t,0,1)*(packed.size()-1)
	var i:=mini(floori(station),packed.size()-2)
	return lerpf(packed[i],packed[i+1],station-i)*.001

func correction(point:Vector2,route:String,level:float)->float:
	if level!=0.0 or not _routes.has(route):
		return 0.0
	var cells:Dictionary=_routes[route]
	var members:Array=cells.get(Vector2i((point/CELL).floor()),[])
	var nearest:=MATCH*MATCH
	var value:=0.0
	for edge:Array in members:
		var a:Vector2=edge[0]
		var d:Vector2=edge[1]
		var t:float=(point-a).dot(d)*float(edge[2])
		if t < -0.00001 or t > 1.00001:
			continue
		t=clampf(t,0,1)
		var dist:=point.distance_squared_to(a+d*t)
		if dist>=nearest:
			continue
		var packed:PackedInt32Array=edge[3]
		value=at_station(packed,t)
		nearest=dist
	return value
