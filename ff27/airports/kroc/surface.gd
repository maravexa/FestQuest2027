extends RefCounted

const Layout := preload("res://ff27/airports/kroc/layout.gd")
const ELEVATION_FT := {"04":527.4,"22":558.9,"07":545.0,"25":536.0,"10":554.9,"28":541.4}
var _sample: Callable
var _corrections := PackedFloat64Array()
var _ends := PackedVector2Array()


func _init(map_height: Callable) -> void:
	_sample = map_height
	for id: String in ELEVATION_FT:
		var offset: Vector2 = Layout.ENDS[id]
		var world := Layout.WORLD_ORIGIN+offset
		_ends.append(offset)
		_corrections.append(ELEVATION_FT[id]*0.3048-float(_sample.call(world.x,world.y)))


## Preserve the shape of the actual 16 m DEM. Apply a continuous sub-metre
## vertical correction constrained by the six published runway end elevations.
func height(p: Vector3) -> float:
	var local := Vector2(p.x,p.z)
	var world := local+Layout.WORLD_ORIGIN
	var raw := float(_sample.call(world.x,world.y))
	var residual := 0.0
	var total := 0.0
	for i in range(_ends.size()):
		var d2 := local.distance_squared_to(_ends[i])
		if d2 < 0.0001:
			return raw+_corrections[i]
		var weight := 1.0/d2
		residual += weight*_corrections[i]
		total += weight
	return raw+residual/total


func aircraft_height(p: Vector3, id: int) -> float:
	if p.y <= 0:
		return height(p)
	# Airborne legs use runway elevation outside the airport. Blend on flare
	# and rotation to keep the plane continuous against the graded runway.
	var end_id := "28" if id==0 else "22"
	var runway_y: float = ELEVATION_FT[end_id]*0.3048
	if p.y >= 15:
		return runway_y+p.y
	return lerpf(height(p),runway_y,smoothstep(0,15,p.y))+p.y
