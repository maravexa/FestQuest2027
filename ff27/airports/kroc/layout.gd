extends RefCounted

## Ground coordinates are metres, X east and Z south in the Rochester GIS pack.
## Local origin is the chart graticule intersection at 43°07'N, 77°40'W.
const WORLD_ORIGIN := Vector2(-4499.19, 3877.47)
const ENDS := {
	"04": Vector2(-1746.90, 1032.18), "22": Vector2(-401.49, -1002.23),
	"07": Vector2(-483.55, 39.93), "25": Vector2(627.49, -462.81),
	"10": Vector2(-869.71, -707.29), "28": Vector2(1081.81, -724.92),
}
const RUNWAYS := [["04", "22", 45.72], ["10", "28", 45.72], ["07", "25", 30.48]]
const DISPLACED := {"10": 90.83, "28": 182.88}

## Design points read from the 913 x 1400 north-up FAA diagram, cycle 2612.
## Transform includes UTM grid convergence. These are schematic taxi centerlines.
static func chart(x: float, y: float) -> Vector3:
	var dx := x - 543.0
	var dy := y - 681.0
	return Vector3(3.74585 * dx - 0.11926 * dy, 0, 0.11887 * dx + 3.74691 * dy)


## Registration of the 1600 x 1200 NYS 2023 orthophoto reference at 1 m/px,
## EPSG:26918 bbox (282350,4777800)-(283950,4779000). Heights are authored.
static func terminal_point(x: float,y: float) -> Vector3:
	return Vector3(x-700.81,0,y-1777.47)


static func entrance() -> Vector2:
	var p := terminal_point(766,506)
	return WORLD_ORIGIN+Vector2(p.x,p.z)


static func lookout() -> Vector3:
	return terminal_point(762,606)+Vector3.UP*15.5


static func end_point(id: String) -> Vector3:
	var p: Vector2 = ENDS[id]
	return Vector3(p.x, 0, p.y)


static func on_runway(id: String, other: String, metres: float) -> Vector3:
	var start := end_point(id)
	return start + start.direction_to(end_point(other)) * metres


static func taxi(points: Array) -> PackedVector3Array:
	var line := PackedVector3Array()
	for p: Array in points:
		line.append(chart(p[0], p[1]))
	return line


## Round corners with tangent-continuous quadratic arcs. Both pavement and
## ground tracks use the same authored points, in the same coordinate frame.
static func rounded(points: PackedVector3Array, radius: float = 18.0) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 2.0
	curve.add_point(points[0])
	for i in range(1, points.size() - 1):
		var corner := points[i]
		var trim := minf(radius, minf(corner.distance_to(points[i-1]), corner.distance_to(points[i+1])) * 0.45)
		var before := corner + corner.direction_to(points[i-1]) * trim
		var after := corner + corner.direction_to(points[i+1]) * trim
		curve.add_point(before, Vector3.ZERO, (corner - before) * 2.0 / 3.0)
		curve.add_point(after, (corner - after) * 2.0 / 3.0)
	curve.add_point(points[-1])
	return curve


const D_TO_EAST_STAND := [[451,494],[452,469],[460,461],[590,455],[590,435],[590,418],[625,414],[632,406],[628,398],[617,390]]
const EAST_PUSH := [[617,390],[628,398],[631,404],[630,408],[625,410]]
const EAST_TO_HOLD := [[625,410],[640,410],[649,418],[652,434],[653,453],[801,447],[813,450],[816,456]]
const ENTER_28 := [[816,456],[821,465],[822,473],[819,479],[808,479]]
const WEST_HOLD := [[467,428],[453,430],[439,425]]
const ENTER_22 := [[439,425],[432,421],[427,420],[423,424],[418,433]]
const EXIT_22_TO_WEST := [[161,850],[174,856],[185,856],[196,849],[284,703],[339,614],[401,519],[447,452],[452,438],[466,429],[506,425],[517,412],[531,394]]
const WEST_PUSH := [[531,394],[517,412],[515,416],[517,420],[522,421]]
const WEST_TO_HOLD := [[522,421],[505,421],[482,426],[467,428],[453,430],[439,425]]

const ALPHA := [[87,969],[105,979],[119,976],[195,850],[282,703],[340,614],[401,519],[447,452],[453,436],[434,423],[426,419]]
const BRAVO := [[449,491],[452,469],[460,461],[590,455],[653,453],[801,447],[813,450],[821,465],[823,479]]
const FOXTROT := [[415,696],[421,712],[430,714],[555,655],[627,622],[699,590],[770,555],[777,543],[775,500]]
const HOTEL := [[308,501],[310,551],[338,567],[369,580],[400,529],[451,526],[570,521],[777,515],[817,510],[824,502],[824,479]]
