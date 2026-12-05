## Survey-informed height controls on exact imported edges. A stale GIS pack
## loses the associated fit instead of borrowing the elevation of another road.
extends RefCounted

const Records = preload("res://ff27/data/rochester/rochester_deck_repair_records.gd")
const DeckStructures = preload("res://ff27/scripts/rochester/rochester_deck_structures.gd")
const SurveyCurve = preload("res://ff27/scripts/rochester/rochester_south_broad_pilot.gd")
const Footbridge = preload("res://ff27/data/rochester/rochester_clinton_footbridge.gd")
const CELL_M := 32.0
const MATCH_M := 1.1
const TIER_TOLERANCE := 0.095
const END_PAD_M := 0.11

var active: Dictionary = {}
var rejected: Dictionary = {}
var _routes: Dictionary = {}
var _spans: Dictionary = {}
var _paths: Dictionary = {}
var _survey_rows := {}
var _survey_ids := {}
var _ground_rows := {}
var _ground_ids := {}
var _structures := DeckStructures.new()


func prepare(roads: Dictionary, imported: Callable, profiles: Array = []) -> void:
	active.clear()
	rejected.clear()
	_routes.clear()
	_spans.clear()
	_paths.clear()
	_survey_rows.clear()
	_survey_ids.clear()
	_ground_rows.clear()
	_ground_ids.clear()
	var defaults := profiles.is_empty()
	if defaults:
		profiles = Records.PATHS + [Footbridge.PROFILE]
	var exact_width_rows := {}
	var wanted := {}
	for profile: Array in profiles:
		for edge: Array in profile[4]:
			wanted[str(edge[6])]=true
	var exact := {}
	for tile: Array in roads.values():
		for row: Array in tile:
			if row.size()<10 or not wanted.has(str(row[9])):
				continue
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			var route := str(row[7])
			var ident := str(row[9])
			if defaults and route=="Walkway":
				exact_width_rows[_key(a,b,row[4],row[5],route)]=row
				exact_width_rows[_key(b,a,row[5],row[4],route)]=row
			exact[_key(a,b,row[4],row[5],route)]=ident
			exact[_key(b,a,row[5],row[4],route)]=ident
	# A cross-profile branch must match its mainline even on a stale pack.
	# Stage each named corridor group atomically but not other verified
	# corridors. E.g. the base city still benefits without the north pack.
	var staged := {}
	var bad := {}
	for profile: Array in profiles:
		var group := str(profile[0]).get_slice("_",0)
		if defaults and str(profile[0])==Footbridge.LABEL:
			# Source rows and local authoring must agree before either fit or width changes.
			var guarded: Array = []
			for edge: Array in Footbridge.EDGES:
				var key := _key(Vector2(edge[0],edge[1]),Vector2(edge[2],edge[3]),edge[4],edge[5],"Walkway")
				var row: Array = exact_width_rows.get(key,[])
				if row.is_empty() or str(row[9])!=str(edge[6]) or (not is_equal_approx(float(row[6]),4.2) and not is_equal_approx(float(row[6]),Footbridge.HALF_WIDTH)):
					break
				guarded.append(row)
			if guarded.size()!=Footbridge.EDGES.size():
				rejected[Footbridge.LABEL]="Walkway footprint changed; did not apply fitted structure"
				continue
			var foot := _validate(profile,exact,imported)
			if not foot.is_empty():
				_publish(foot)
				for row: Array in guarded:
					row[6]=Footbridge.HALF_WIDTH
			continue
		var built := _validate(profile,exact,imported)
		if built.is_empty():
			bad[group]=true
		else:
			staged.get_or_add(group,[]).append(built)
	for group: String in staged:
		if bad.has(group):
			continue
		for built: Dictionary in staged[group]:
			_publish(built)


func _validate(profile: Array, exact: Dictionary, imported: Callable) -> Dictionary:
	var label := str(profile[0])
	var route := str(profile[1])
	for edge: Array in profile[4]:
		var a := Vector2(float(edge[0]),float(edge[1]))
		var b := Vector2(float(edge[2]),float(edge[3]))
		if exact.get(_key(a,b,edge[4],edge[5],route),"")!=str(edge[6]):
			rejected[label]="Missing exact source edge %s" % str(edge[6])
			return {}
	var knots := PackedVector2Array()
	for station: Array in profile[3]:
		var point := Vector2(float(station[1]),float(station[2]))
		var y := float(imported.call(point,float(station[3]),route)) if station[4]==null else float(station[4])
		var s := float(station[0])
		if not is_finite(y) or not is_finite(s) or (not knots.is_empty() and s<=knots[-1].x):
			rejected[label]="Invalid height or station at %s" % str(point)
			return {}
		knots.append(Vector2(s,y))
	var extent := float(knots[-1].x)
	var samples := maxi(1,ceili(extent/1.0))
	var grade := 0.0
	var last := knots[0].y
	for i in range(1,samples+1):
		var value := SurveyCurve._interpolate(knots,extent*float(i)/samples)
		grade=maxf(grade,absf(value-last)*samples/extent)
		last=value
	if grade>float(profile[2]):
		rejected[label]="New grade %.2f%% exceeds %.2f%%" % [grade*100.0,float(profile[2])*100.0]
		return {}
	return {"id":label,"route":route,"knots":knots,"rows":profile[4],
		"length_m":extent,"max_grade":grade}


func _publish(built: Dictionary) -> void:
	var route := str(built.route)
	var label := str(built.id)
	var cells: Dictionary = _routes.get_or_add(route,{})
	var match_rows: Dictionary = _spans.get_or_add(route,{})
	for edge: Array in built.rows:
		var a := Vector2(float(edge[0]),float(edge[1]))
		var b := Vector2(float(edge[2]),float(edge[3]))
		var g0 := float(edge[4])
		var g1 := float(edge[5])
		var payload := [a,b,g0,g1,float(edge[7]),float(edge[8]),built.knots]
		match_rows[_key(a,b,g0,g1,route)]=true
		match_rows[_key(b,a,g1,g0,route)]=true
		_clip_bands(Footbridge.MEASURED_BANDS if label==Footbridge.LABEL else Records.MEASURED_DECK_BANDS.get(label,[]),edge,route,_survey_rows,_survey_ids)
		_clip_bands(Footbridge.GROUND_BANDS if label==Footbridge.LABEL else Records.MEASURED_GROUND_BANDS.get(label,[]),edge,route,_ground_rows,_ground_ids)
		var lo := _cell(a.min(b)-Vector2.ONE*MATCH_M)
		var hi := _cell(a.max(b)+Vector2.ONE*MATCH_M)
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				cells.get_or_add(Vector2i(x,z),[]).append(payload)
	_paths[label]=built
	active[label]={"route":route,"length_m":built.length_m,"max_grade":built.max_grade}



func _clip_bands(bands:Array,edge:Array,route:String,rows:Dictionary,ids:Dictionary)->void:
	if bands.is_empty():return
	var a:=Vector2(edge[0],edge[1]); var b:=Vector2(edge[2],edge[3])
	var s0:float=edge[7]; var s1:float=edge[8]
	var clips:Array=[]; var rev:Array=[]
	for band:Array in bands:
		var start:float=maxf(s0,band[0]); var end:float=minf(s1,band[1])
		if end<=start+.01:continue
		var clip:=Vector2((start-s0)/(s1-s0),(end-s0)/(s1-s0))
		clips.append(clip)
		rev.append(Vector2(1.0-clip.y,1.0-clip.x))
	if clips.is_empty():return
	ids[str(edge[6])]=true
	rows[_key(a,b,edge[4],edge[5],route)]=clips
	rows[_key(b,a,edge[5],edge[4],route)]=rev


## Only this checked new survey replaces pre-existing inventory-grade estimates.
func supersedes_inventory_edge(k:Array)->bool:
	return str(k[6])=="Walkway" and active.has(Footbridge.LABEL) and matches_segment(
		Vector2(k[0],k[1]),Vector2(k[2],k[3]),str(k[6]),k[4],k[5])


func surveyed_ground_bands(row:Array)->Array:
	if row.size()<10 or not _ground_ids.has(str(row[9])):return []
	return _ground_rows.get(_key(Vector2(row[0],row[1]),Vector2(row[2],row[3]),row[4],row[5],row[7]),[])


## Returns a small immutable list only when an exact *active* survey row
## has positively classified bridge-deck returns. Do not infer piers from it.
func surveyed_deck_bands(row:Array)->Array:
	if row.size()<10 or not _survey_ids.has(str(row[9])):return []
	return _survey_rows.get(_key(Vector2(row[0],row[1]),Vector2(row[2],row[3]),row[4],row[5],row[7]),[])

static func on_surveyed_deck(bands:Array,t:float)->bool:
	for band:Vector2 in bands:
		if t>=band.x and t<=band.y:return true
	return false


func mount_structures(owner: Node3D, tile: Vector2i, terrain: Callable, roads: Dictionary) -> void:
	_structures.mount_tile(owner,tile,terrain,roads,_bearing_height,active)


func _bearing_height(path: String,p: Vector2) -> float:
	if not _paths.has(path):
		return INF
	var controls: Dictionary = _paths[path]
	var best := INF
	var y := INF
	for row: Array in controls.rows:
		var a := Vector2(row[0],row[1])
		var d := Vector2(row[2],row[3])-a
		var t := clampf((p-a).dot(d)/d.length_squared(),0.0,1.0)
		var d2 := p.distance_squared_to(a+d*t)
		if d2<best:
			best=d2
			y=SurveyCurve._interpolate(controls.knots,lerpf(float(row[7]),float(row[8]),t))
	return y


func height_at(point: Vector2, route: String, grade: float) -> float:
	if not _routes.has(route):
		return INF
	var cells: Dictionary = _routes[route]
	var key := _cell(point)
	if not cells.has(key):
		return INF
	var best := MATCH_M*MATCH_M
	var y := INF
	for edge: Array in cells[key]:
		var a: Vector2 = edge[0]
		var d := Vector2(edge[1])-a
		var n := d.length()
		var t := (point-a).dot(d)/d.length_squared()
		if t<(-END_PAD_M/n) or t>1.0+END_PAD_M/n:
			continue
		t=clampf(t,0.0,1.0)
		var error := point.distance_squared_to(a+d*t)
		if error>=best or absf(grade-lerpf(float(edge[2]),float(edge[3]),t))>=TIER_TOLERANCE:
			continue
		best=error
		y=SurveyCurve._interpolate(edge[6],lerpf(float(edge[4]),float(edge[5]),t))
	return y


func matches_segment(a: Vector2,b: Vector2,route: String,ga: float,gb: float) -> bool:
	if not _spans.has(route):
		return false
	if not is_finite(ga) or not is_finite(gb):
		return is_finite(height_at((a+b)*0.5,route,0.0)) or is_finite(height_at((a+b)*0.5,route,1.0))
	return _spans[route].has(_key(a,b,ga,gb,route))


static func _cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x/CELL_M),floori(point.y/CELL_M))


static func _key(a: Vector2,b: Vector2,ga: float,gb: float,route: String) -> String:
	return "%s:%d,%d,%d:%d,%d,%d" % [route,
		roundi(a.x*100.0),roundi(a.y*100.0),roundi(ga*100.0),
		roundi(b.x*100.0),roundi(b.y*100.0),roundi(gb*100.0)]
