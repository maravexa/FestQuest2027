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


static func _valid_traffic_style(row: Array) -> bool:
	var n := row.size()
	if n<3 or n>5 or not row[2] is int or int(row[2])<0 or int(row[2])>2:
		return false
	if n>=4 and (not row[3] is int or int(row[3])<1 or int(row[3])>5):
		return false
	return n<5 or (row[4] is int and int(row[4])>=0 and int(row[4])<TRAFFIC_INK.size())


static func build_traffic(rows: Array, map_bounds: Rect2) -> Dictionary:
	var index := {}
	var valid := []
	var limit := tile_bounds(map_bounds)
	for row in rows:
		if valid.size()>=MAX_TRAFFIC_ROWS:
			break
		if not row is Array or not _valid_traffic_style(row) or not row[0] is Vector2 or not row[1] is Vector2:
			continue
		var a: Vector2 = row[0]
		var b: Vector2 = row[1]
		if not a.is_finite() or not b.is_finite() or a.is_equal_approx(b) or not segment_in_rect(a,b,map_bounds):
			continue
		var rect := tile_bounds(Rect2(a.min(b),a.max(b)-a.min(b))).intersection(limit)
		# Source rows are tile-clipped. The conservative bounding tiles
		# also handle future long authored streets without a data-format change.
		var id := valid.size()
		valid.append(row)
		for x in range(rect.position.x,rect.end.x):
			for z in range(rect.position.y,rect.end.y):
				var key := Vector2i(x,z)
				if not index.has(key):
					index[key] = []
				index[key].append(id)
	return {"tiles":index,"rows":valid}


static func refresh_traffic(previous: Dictionary, rows: Array, map_bounds: Rect2) -> Dictionary:
	# Clock buckets change colors but keep endpoints in stable order. Check
	# the exact geometry before reusing row-indexed tiles, and fall back when
	# a source row moves, disappears, or fails validation.
	var old: Array = previous.get("rows",[])
	if not rows.is_empty() and old.size()==rows.size():
		var geometry_unchanged := true
		for i in range(rows.size()):
			var row: Variant = rows[i]
			if not row is Array or not _valid_traffic_style(row) or row[0]!=old[i][0] or row[1]!=old[i][1]:
				geometry_unchanged = false
				break
		if geometry_unchanged:
			return {"tiles":previous.tiles,"rows":rows}
	return build_traffic(rows,map_bounds)


static func traffic_in_band(row: Array, band: int) -> bool:
	# Production model can mark road importance independently of speed.
	# 1: collector; 2: arterial; 3: highway; 4: ramp; 5: local.
	if row.size()<4:
		return true
	var kind := int(row[3])
	if kind==5:
		return band==Zoom.DETAIL
	if band==Zoom.METRO:
		return kind==3
	if band==Zoom.CITY:
		return kind==2 or kind==3
	return true


static func traffic_intensity(row: Array) -> int:
	return int(row[4]) if row.size()>=5 else int(row[2])*4
