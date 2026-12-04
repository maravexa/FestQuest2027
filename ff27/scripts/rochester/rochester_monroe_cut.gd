## Existing I-490 cut beneath Monroe Avenue (NY-31 / Exit 18).
## The exposed highway approaches constrain the lower profile. The upper
## structure (including foundations/abutments) is not inferred from bare earth.
extends RefCounted

const ProfileMath = preload("res://ff27/scripts/rochester/rochester_south_broad_pilot.gd")
const ROUTE := "I-490"
const START_X := 1960.0
const END_X := 2330.0
const BOUNDS := Rect2(1940,1195,410,110)
const WEST_ROWS := [
	[1917.87,1259.56,1980.25,1253.7,"437635652"],
	[1980.25,1253.7,2048.0,1247.01,"437635652"],
	[2048.0,1247.01,2083.13,1243.54,"437635652"],
	[2083.13,1243.54,2133.84,1238.33,"437635560"],
	[2133.84,1238.33,2287.43,1223.06,"437635517"],
	[2287.43,1223.06,2304.0,1221.61,"437635517"],
	[2304.0,1221.61,2398.36,1213.37,"437635517"],
]
const EAST_ROWS := [
	[1916.17,1275.18,1986.63,1268.35,"442397082"],
	[1986.63,1268.35,2048.0,1262.22,"437635631"],
	[2048.0,1262.22,2082.66,1258.76,"437635631"],
	[2082.66,1258.76,2106.17,1256.59,"437635598"],
	[2106.17,1256.59,2152.55,1252.02,"437635594"],
	[2152.55,1252.02,2211.48,1247.06,"437635576"],
	[2211.48,1247.06,2304.0,1237.92,"437635576"],
	[2304.0,1237.92,2329.79,1235.37,"437635576"],
	[2329.79,1235.37,2477.44,1222.47,"437635576"],
]
# World eastings / absolute metres: rounded 2 m 3DEP exposed I-490 roadway
# controls plus 0.15–0.2 m of game crown/seat. Fill only the masked slots
# between both observed approaches with a monotone, grade-limited game fit.
const WEST_FIT := [Vector2(1960,152.61),Vector2(2020,151.91),Vector2(2083,151.13),
	Vector2(2110,150.82),Vector2(2140,150.56),Vector2(2200,150.75),
	Vector2(2250,151.03),Vector2(2330,151.46)]
const EAST_FIT := [Vector2(1960,152.65),Vector2(2020,151.92),Vector2(2083,151.13),
	Vector2(2110,150.82),Vector2(2140,150.58),Vector2(2200,150.76),
	Vector2(2250,151.05),Vector2(2330,151.48)]

var enabled := false
var _spans: Dictionary = {}
var _courses: Array = []
var _west_fit := PackedVector2Array(WEST_FIT)
var _east_fit := PackedVector2Array(EAST_FIT)


func prepare(roads: Dictionary) -> void:
	enabled=false
	_spans.clear()
	_courses.clear()
	var exact := {}
	var road_ports := {}
	var other_ports := {}
	# Only six loaded tiles, never a second full-map pass.
	for tx in range(7,10):
		for tz in range(4,6):
			for row: Array in roads.get("%d,%d" % [tx,tz],[]):
				if row.size()<10:
					continue
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				if row[7]==ROUTE and row[4]==0.0 and row[5]==0.0:
					exact[_key(a,b)]=str(row[9])
				for i: int in [0,2]:
					var point := a if i==0 else b
					if point.x<=START_X or point.x>=END_X or not BOUNDS.has_point(point):
						continue
					if absf(row[4+i/2])>0.02:
						continue # Coincident XY at a different tier is OVER the cut.
					if row[7]==ROUTE:
						road_ports[point]=true
					else:
						other_ports[point]=true
	for port: Vector2 in road_ports:
		if other_ports.has(port):
			return # Never lower a mainline through a new same-level ramp tie.
	var spans := {}
	var courses := []
	for rows: Array in [WEST_ROWS,EAST_ROWS]:
		var segments: Array[Vector4] = []
		for row: Array in rows:
			var a := Vector2(row[0],row[1])
			var b := Vector2(row[2],row[3])
			var key := _key(a,b)
			if exact.get(key,"")!=str(row[4]):
				return
			spans[key]=true
			segments.append(Vector4(a.x,a.y,b.x,b.y))
		courses.append(segments)
	_spans=spans
	_courses=courses
	enabled=true


func matches_segment(a: Vector2,b: Vector2,route: String,ga: float,gb: float) -> bool:
	return enabled and route==ROUTE and ga==0.0 and gb==0.0 \
		and maxf(a.x,b.x)>START_X and minf(a.x,b.x)<END_X and _spans.has(_key(a,b))


func height(point: Vector2,route: String,level: float,previous: float) -> float:
	if not enabled or route!=ROUTE or absf(level)>0.02 or not BOUNDS.has_point(point):
		return previous
	var blend := weight_at(point.x)
	if blend<=0.0:
		return previous
	var pick := -1
	var nearest := 1.21 # retain exact grade-partitioned source centerlines
	for c in _courses.size():
		for row: Vector4 in _courses[c]:
			if point.x<row.x-1.1 or point.x>row.z+1.1:
				continue
			var q:=Geometry2D.get_closest_point_to_segment(point,Vector2(row.x,row.y),Vector2(row.z,row.w))
			var d:=point.distance_squared_to(q)
			if d<nearest:
				nearest=d
				pick=c
	if pick<0:
		return previous
	var knots := _west_fit if pick==0 else _east_fit
	return lerpf(previous,ProfileMath._interpolate(knots,point.x),blend)


static func weight_at(x: float) -> float:
	return smoothstep(START_X,2050.0,x)*(1.0-smoothstep(2240.0,END_X,x))


static func _key(a: Vector2,b: Vector2) -> Vector4i:
	if a.x>b.x:
		return _key(b,a)
	return Vector4i(roundi(a.x*100.0),roundi(a.y*100.0),roundi(b.x*100.0),roundi(b.y*100.0))
