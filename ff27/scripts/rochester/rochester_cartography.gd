## Offline map presentation tiers. These ranks are NOT roadway engineering
## classifications or evidence of a speed limit.
extends RefCounted

enum Road { SERVICE, LOCAL, CONNECTOR, REGIONAL, EXPRESSWAY }
enum Zoom { DETAIL, NEIGHBORHOOD, CITY, METRO }
const TILE := 256.0
const LONG_STREET_METRES := 1650.0
const DETAIL_SPAN_M := 2750.0
const NEIGHBORHOOD_SPAN_M := 5900.0
const CITY_SPAN_M := 10500.0
const TRAFFIC_INK := [Color("#6dbb70"),Color("#8bc866"),Color("#b2ce57"),Color("#dac957"),
	Color("#f3ae47"),Color("#f79444"),Color("#f5794d"),Color("#f46b5a"),Color("#ef494f")]
const MAX_TRAFFIC_ROWS := 32768


static func zoom_band(meters_per_pixel: float, view: Vector2) -> int:
	var span := meters_per_pixel * maxf(view.x,view.y*1.25)
	if span > CITY_SPAN_M:
		return Zoom.METRO
	if span > NEIGHBORHOOD_SPAN_M:
		return Zoom.CITY
	if span > DETAIL_SPAN_M:
		return Zoom.NEIGHBORHOOD
	return Zoom.DETAIL


static func lowest_road(band: int, small: bool) -> int:
	return Road.LOCAL if small else band


static func lowest_label(band: int) -> int:
	return [Road.LOCAL, Road.CONNECTOR, Road.CONNECTOR, Road.REGIONAL][band]


static func road_rank(name: String, length: float) -> int:
	if name.begins_with("I-"):
		return Road.EXPRESSWAY
	if name.begins_with("S-") or name.begins_with("US-") or name.begins_with("NY-"):
		return Road.REGIONAL
	if name.begins_with("SH-") or name.begins_with("C-"):
		return Road.CONNECTOR
	if name.is_empty() or name in ["Unnamed Street","Connecting Road","Ramp","Parking Lot","Driveway"] \
			or " Service Road" in name or name.begins_with("Private Road"):
		return Road.SERVICE
	return Road.CONNECTOR if length>=LONG_STREET_METRES else Road.LOCAL


static func tile_bounds(bounds: Rect2) -> Rect2i:
	var first := (bounds.position/TILE).floor()
	var last := (bounds.end/TILE).floor()
	return Rect2i(Vector2i(first),Vector2i(last-first)+Vector2i.ONE)


static func segment_in_rect(a: Vector2, b: Vector2, bounds: Rect2) -> bool:
	return maxf(a.x,b.x)>=bounds.position.x and minf(a.x,b.x)<=bounds.end.x \
		and maxf(a.y,b.y)>=bounds.position.y and minf(a.y,b.y)<=bounds.end.y


static func build_traffic(rows: Array, map_bounds: Rect2) -> Dictionary:
	var index := {}
	var valid := []
	var limit := tile_bounds(map_bounds)
	for row in rows:
		if valid.size()>=MAX_TRAFFIC_ROWS:
			break
		if not row is Array or row.size() not in [3,4,5] or not row[0] is Vector2 or not row[1] is Vector2 \
				or not row[2] is int or not row[2] in [0,1,2]:
			continue
		if row.size()>=4 and (not row[3] is int or int(row[3]) not in [1,2,3,4]):
			continue
		if row.size()==5 and (not row[4] is int or int(row[4])<0 or int(row[4])>=TRAFFIC_INK.size()):
			continue
		var a: Vector2 = row[0]
		var b: Vector2 = row[1]
		if not a.is_finite() or not b.is_finite() or a.is_equal_approx(b) or not segment_in_rect(a,b,map_bounds):
			continue
		var rect := tile_bounds(Rect2(a.min(b),a.max(b)-a.min(b))).intersection(limit)
		# Tile-clipped road data normally touches one or two tiles. Long
		# authored lines remain supported, without an unbounded input loop.
		var id := valid.size()
		valid.append(row)
		for x in range(rect.position.x,rect.end.x):
			for z in range(rect.position.y,rect.end.y):
				if not segment_in_rect(a,b,Rect2(Vector2(x,z)*TILE,Vector2.ONE*TILE)):
					continue
				var key := Vector2i(x,z)
				if not index.has(key):
					index[key] = []
				index[key].append(id)
	return {"tiles":index,"rows":valid}


static func traffic_in_band(row: Array, band: int) -> bool:
	# Production model can mark road importance independently of speed.
	# 1: collector; 2: arterial; 3: highway; 4: ramp.
	if row.size()<4:
		return true
	var kind := int(row[3])
	if band==Zoom.METRO:
		return kind==3
	if band==Zoom.CITY:
		return kind==2 or kind==3
	return true


static func traffic_intensity(row: Array) -> int:
	return int(row[4]) if row.size()>=5 else int(row[2])*4
