## Conservative 1D vertical conditioning for ordinary, at-grade GIS road art.
## Neither route topology nor surveyed/hand-authored decks are changed.
extends RefCounted

const Records = preload("res://ff27/data/rochester/rochester_ordinary_alignment_records.gd")
const CELL := 32.0
const TILE := 256.0
const MATCH_M := 1.05
const AT_GRADE := 0.001
const CROSSING_CLEAR_M := 21.0
const MAX_UP_M := 0.30
const MAX_DOWN_M := 0.72
const END_MARGIN_M := 17.0
const MAX_GRADE := 0.095

var active: Array = []
var _rows: Dictionary = {}
var _cells: Dictionary = {}


func prepare(roads: Dictionary, imported: Callable, has_special: Callable,
		windows: Array=Records.WINDOWS) -> void:
	active.clear()
	_rows.clear()
	_cells.clear()
	for spec: Array in windows:
		var a := Vector2(spec[0],spec[1])
		var b := Vector2(spec[2],spec[3])
		var L := a.distance_to(b)
		var road := str(spec[4])
		var lo := float(spec[6])
		var hi := float(spec[7])
		if not is_finite(L) or lo<END_MARGIN_M or hi> L-END_MARGIN_M or hi-lo<19.0:
			continue
		if has_special.call(a,b,road,0.0,0.0):
			continue
		var origin := _tile(a.lerp(b,0.5))
		var exact := false
		for row: Array in roads.get(_tile_key(origin),[]):
			if row.size()<10 or row[7]!=road or str(row[9])!=str(spec[5]) \
					or absf(float(row[4]))>AT_GRADE or absf(float(row[5]))>AT_GRADE:
				continue
			if Vector2(row[0],row[1]).distance_squared_to(a)<0.000101 and Vector2(row[2],row[3]).distance_squared_to(b)<0.000101:
				exact=true
				break
		if not exact:
			continue
		var axis := (b-a)/L
		var p0 := a+axis*lo
		var p1 := a+axis*hi
		if not _safe_neighbors(roads,p0,p1):
			continue
		# Fit point and derivative continuity to the exact production deck, not
		# the geometric approximation used for offline candidate selection.
		var y0 := float(imported.call(p0,0.0,road))
		var y1 := float(imported.call(p1,0.0,road))
		var m0 := (float(imported.call(p0+axis*0.65,0.0,road))-float(imported.call(p0-axis*0.65,0.0,road)))/1.3
		var m1 := (float(imported.call(p1+axis*0.65,0.0,road))-float(imported.call(p1-axis*0.65,0.0,road)))/1.3
		var payload := [p0,axis,hi-lo,y0,y1,m0,m1]
		if not _validate(payload,road,imported,float(spec[8])):
			continue
		_rows[_key(a,b,road)]=true
		_rows[_key(b,a,road)]=true
		active.append([road,str(spec[5]),lo,hi,a,b])
		var cells: Dictionary = _cells.get_or_add(road,{})
		var start := _cell(p0.min(p1)-Vector2.ONE*MATCH_M,CELL)
		var end := _cell(p0.max(p1)+Vector2.ONE*MATCH_M,CELL)
		for x in range(start.x,end.x+1):
			for z in range(start.y,end.y+1):
				cells.get_or_add(Vector2i(x,z),[]).append(payload)


func _validate(fit: Array,road: String,imported: Callable,reference_crest: float) -> bool:
	var start := Vector2(fit[0])
	var axis := Vector2(fit[1])
	var span := float(fit[2])
	var m0:=float(fit[5])
	var m1:=float(fit[6])
	var rise:=(float(fit[4])-float(fit[3]))/span
	var c2:=(3.0*rise-2.0*m0-m1)/span
	var c3:=(-2.0*rise+m0+m1)/(span*span)
	var most_up:=maxf(absf(m0),absf(m1))
	if absf(c3)>0.0000001:
		var peak:=-c2/(3.0*c3)
		if peak>0.0 and peak<span:
			most_up=maxf(most_up,absf(m0+2.0*c2*peak+3.0*c3*peak*peak))
	if most_up>MAX_GRADE:
		return false
	var crest:=maxf(-2.0*c2,-2.0*c2-6.0*c3*span)
	var highway := road.begins_with("I-") or road.begins_with("S-") or road.begins_with("SH-") \
		or road.begins_with("U-") or road.begins_with("P-")
	if crest>=minf(0.0105 if highway else 0.0165,reference_crest*0.8):
		return false
	# Analytic slope/curvature caps above; a cheap production terrain check
	# prevents old bakes from introducing large elevation changes. The QA
	# fixture additionally rechecks every committed window in 1.0 m steps.
	var samples:=ceili(span/4.0)
	for i in range(samples+1):
		var at:=span*float(i)/samples
		var prior := float(imported.call(start+axis*at,0.0,road))
		var next := _height(fit,at)
		if not is_finite(prior) or not is_finite(next) or next-prior>MAX_UP_M or prior-next>MAX_DOWN_M:
			return false
	return true


static func _safe_neighbors(roads: Dictionary,a: Vector2,b: Vector2) -> bool:
	# The bake excludes unrelated roads; explicitly recheck grade-separated
	# rows in case a changed pack inserts another deck before re-baking.
	var lo := a.min(b)-Vector2.ONE*CROSSING_CLEAR_M
	var hi := a.max(b)+Vector2.ONE*CROSSING_CLEAR_M
	var lo_tile := _tile(lo)
	var hi_tile := _tile(hi)
	for x in range(lo_tile.x,hi_tile.x+1):
		for z in range(lo_tile.y,hi_tile.y+1):
			for row: Array in roads.get(_tile_key(Vector2i(x,z)),[]):
				if row.size()<8 or maxf(absf(float(row[4])),absf(float(row[5])))<AT_GRADE:
					continue
				var a1 := Vector2(row[0],row[1])
				var b1 := Vector2(row[2],row[3])
				var lowest := a1.min(b1)
				var highest := a1.max(b1)
				if lowest.x>hi.x or lowest.y>hi.y or highest.x<lo.x or highest.y<lo.y:
					continue
				var hit := Geometry2D.get_closest_points_between_segments(a,b,a1,b1)
				if hit[0].distance_squared_to(hit[1])<=CROSSING_CLEAR_M*CROSSING_CLEAR_M:
					return false
	return true


func height_at(p: Vector2,route: String,level: float) -> float:
	if absf(level)>AT_GRADE or not _cells.has(route):
		return INF
	var bins: Dictionary=_cells[route]
	var cell := _cell(p,CELL)
	if not bins.has(cell):
		return INF
	var best:=MATCH_M*MATCH_M
	var y:=INF
	for fit: Array in bins[cell]:
		var d := p-Vector2(fit[0])
		var axis := Vector2(fit[1])
		var s := d.dot(axis)
		if s<=0.0 or s>=float(fit[2]):
			continue
		var error := (d-axis*s).length_squared()
		if error<best:
			best=error
			y=_height(fit,s)
	return y


func matches_segment(a: Vector2,b: Vector2,route: String,ga: float,gb: float) -> bool:
	return maxf(absf(ga),absf(gb))<AT_GRADE and _rows.has(_key(a,b,route))


static func _height(fit: Array,s: float) -> float:
	var L := float(fit[2])
	var t := s/L
	var u := 1.0-t
	return float(fit[3])*(1.0+2.0*t)*u*u+float(fit[4])*t*t*(3.0-2.0*t) \
		+L*t*u*(u*float(fit[5])-t*float(fit[6]))


static func _key(a: Vector2,b: Vector2,route: String) -> String:
	return "%s:%d,%d:%d,%d"%[route,roundi(a.x*100.0),roundi(a.y*100.0),roundi(b.x*100.0),roundi(b.y*100.0)]


static func _cell(p: Vector2,w:float) -> Vector2i:
	return Vector2i(floori(p.x/w),floori(p.y/w))


static func _tile(p: Vector2) -> Vector2i:
	return _cell(p,TILE)


static func _tile_key(t: Vector2i) -> String:
	return "%d,%d"%[t.x,t.y]
