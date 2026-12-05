## Frozen road-network topology -> measured or explicitly inferred station profile.
## A survey cannot attach to an arbitrary road of the same name/nearby XY.
## Preserve equal-tier branches: if a new map/editor change alters the local
## topology, bind only source rows that still match. Assets need no network.
extends RefCounted
const PATH := "res://ff27/data/rochester/rochester-inventory-profiles.json.gz"
const SPECIAL_PATH := "res://ff27/data/rochester/rochester-special-crossings.json.gz"
const FOLLOWUP_PATH := "res://ff27/data/rochester/rochester-followup-crossings.json.gz"
const DEWITT_PATH := "res://ff27/data/rochester/rochester-dewitt-bridge.json.gz"
const PENFIELD_PATH := "res://ff27/data/rochester/rochester-penfield-deck.json.gz"
const CELL := 64.0
const MATCH := 1.05
var _cells:Dictionary={}
var _edges:Dictionary={}
var _seats:Dictionary={}
var active:Dictionary={}
var inventory:Dictionary={}

static func _key(a:Vector2,b:Vector2,ga:float,gb:float,route:String)->Array:
	return [a,b,roundi(ga*100),roundi(gb*100),route]

func prepare(roads:Dictionary,include_special:bool=true,superseded:Callable=Callable())->void:
	_cells.clear();_edges.clear();_seats.clear();active.clear();inventory.clear()
	if not FileAccess.file_exists(PATH):return
	var doc:Variant=JSON.parse_string(FileAccess.get_file_as_bytes(PATH).decompress_dynamic(8*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	if not doc is Dictionary or doc.get("schema",0)!=1:return
	# Physically measured special-family spans take precedence over a neighboring
	# generic structure's inferred approach on the *same* exact carried road.
	var priority_ids:Dictionary={}
	var priority_edges:Dictionary={}
	if include_special:
		for path:String in [SPECIAL_PATH,FOLLOWUP_PATH,DEWITT_PATH,PENFIELD_PATH]:
			if not FileAccess.file_exists(path):continue
			var special:Variant=JSON.parse_string(FileAccess.get_file_as_bytes(path).decompress_dynamic(256*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
			if special is Dictionary and special.get("schema",0)==1:
				for group:Array in special.profiles:priority_ids[group[0]]=true
				doc.profiles=special.profiles+doc.profiles
				doc.inventory.merge(special.inventory)
	var exact:Dictionary={};var wanted:Dictionary={}
	for profile:Array in doc.profiles:
		for edge:Array in profile[2]:wanted[str(edge[0][7])]=true
	for chunk:Array in roads.values():
		for r:Array in chunk:
			if r.size()>=10 and wanted.has(str(r[9])):
				exact[_key(Vector2(r[0],r[1]),Vector2(r[2],r[3]),r[4],r[5],r[7])]=str(r[9])
	inventory=doc.inventory
	for profile:Array in doc.profiles:
		var ready:=true
		for e:Array in profile[2]:
			var k:Array=e[0]
			if exact.get(_key(Vector2(k[0],k[1]),Vector2(k[2],k[3]),k[4],k[5],k[6]),"")!=str(k[7]):
				ready=false;break
		if not ready:continue
		active[profile[0]]=profile[1]
		for e:Array in profile[2]:
			var k:Array=e[0];var a:=Vector2(k[0],k[1]);var b:=Vector2(k[2],k[3]);var d:=b-a;var ga:float=k[4];var gb:float=k[5]
			# A newer exact survey owns both the deck and its earthwork. Never
			# reuse inferred ground bands under a measured elevated approach.
			if superseded.is_valid() and superseded.call(k):continue
			var key:=_key(a,b,ga,gb,k[6])
			if priority_ids.has(profile[0]):priority_edges[key]=true
			elif priority_edges.has(key):continue # a full measured row also owns its earthwork bands
			var row:=[a,d,1/d.length_squared(),ga,gb-ga,float(e[1]),float(e[2]),PackedInt32Array(e[3])]
			var cells:Dictionary=_cells.get_or_add(str(k[6]),{})
			_edges[_key(a,b,ga,gb,k[6])]=true;_edges[_key(b,a,gb,ga,k[6])]=true
			if e.size()>4 and not (e[4] as Array).is_empty():
				var seat:Array=_seats.get_or_add(_key(a,b,ga,gb,k[6]),[])
				for band:Array in e[4]:seat.append(Vector2(band[0],band[1]))
			var lo:=Vector2i(((a.min(b)-Vector2.ONE*MATCH)/CELL).floor());var hi:=Vector2i(((a.max(b)+Vector2.ONE*MATCH)/CELL).floor())
			for x in range(lo.x,hi.x+1):
				for z in range(lo.y,hi.y+1):cells.get_or_add(Vector2i(x,z),[]).append(row)

func matches_segment(a:Vector2,b:Vector2,route:String,ga:float,gb:float)->bool:
	return is_finite(ga) and _edges.has(_key(a,b,ga,gb,route))

func height_at(p:Vector2,route:String,level:float)->float:
	if not _cells.has(route):return INF
	var cells:Dictionary=_cells[route];var best:=MATCH*MATCH;var y:=INF
	for edge:Array in cells.get(Vector2i((p/CELL).floor()),[]):
		var a:Vector2=edge[0];var d:Vector2=edge[1];var t:float=(p-a).dot(d)*float(edge[2]);var lo:float=edge[5];var hi:float=edge[6]
		if t<lo-.00001 or t>hi+.00001 or absf(level-(float(edge[3])+float(edge[4])*t))>.025:continue
		var err:=p.distance_squared_to(a+d*t)
		if err>=best:continue
		var v:PackedInt32Array=edge[7];var f:=clampf((t-lo)/(hi-lo),0,1)*(v.size()-1);var index:=mini(floori(f),v.size()-2)
		y=lerpf(v[index],v[index+1],f-index)*.001;best=err
	return y

## Only physically outside the BIN footprint; never support the deck over its obstruction.
func approach_bands(row:Array)->Array:
	return _seats.get(_key(Vector2(row[0],row[1]),Vector2(row[2],row[3]),row[4],row[5],row[7]),[])
