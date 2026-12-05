## Build a single turnaround patch from a verified pavement widening. The same
## perimeter owns asphalt fascia and sidewalk; the same faces feed the visible
## deck, collider and offline terrain seating. Nothing infers bulbs from a dead end alone.
extends RefCounted

const Records := preload("res://ff27/data/rochester/rochester_turnaround_records.gd")
const Corners := preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const MAX_STEP_M := .68
const KAPPA := .5522847498
const MAX_SLOPE := .045


static func spec(row: Array, terminal: Vector2, level: float) -> Array:
	if absf(level) > .001:
		return []
	var data: Array = Records.SITES.get(str(row[9]), [])
	return data if not data.is_empty() and terminal.distance_squared_to(data[0]) < .0001 else []


static func patch(data: Array, arm: Dictionary, mouth: Dictionary, height: Callable) -> Dictionary:
	var center: Vector2 = data[2]
	var terminal: Vector2 = data[0]
	var heading: Vector2 = -arm.direction
	var outward: Vector2 = -mouth.dir
	var left := Vector2(heading.y,-heading.x)
	var start := Vector2(mouth.hi.x,mouth.hi.z)
	var end := Vector2(mouth.lo.x,mouth.lo.z)
	var mouth_center := (start+end)*.5
	var length := (center-mouth_center).dot(outward)
	if length < 5.0 or heading.dot(outward)<.8:
		return {}
	var rim_lo := center+left*float(data[4])
	var rim_hi := center-left*float(data[3])
	var front := center+heading*float(data[5])
	var softness := minf(8.0,length*.30)
	var round_depth := float(data[5])*KAPPA
	var path:=PackedVector2Array([start])
	_curve(path,start,start+outward*softness,rim_lo-heading*softness,rim_lo)
	_curve(path,rim_lo,rim_lo+heading*round_depth,front+left*float(data[4])*KAPPA,front)
	_curve(path,front,front-left*float(data[3])*KAPPA,rim_hi+heading*round_depth,rim_hi)
	_curve(path,rim_hi,rim_hi-heading*softness,end+outward*softness,end)
	var y := float(mouth.hi.y)
	var slope := clampf((float(height.call(terminal,0.0,arm.route))-y)/maxf(5.0,(terminal-mouth_center).dot(outward)),-MAX_SLOPE,MAX_SLOPE)
	var ramp:=PackedVector3Array()
	var lips:=PackedVector3Array()
	for point:Vector2 in path:
		var station := maxf(0.0,(point-mouth_center).dot(outward))
		ramp.append(Vector3(point.x,y+slope*station,point.y))
	# Preserve the exact shared mouth vertices. Reprojecting their offsets
	# at large world coordinates can round a tiny positive station into a
	# different float32 elevation than the adjoining trimmed road strip.
	ramp[0]=mouth.hi
	ramp[-1]=mouth.lo
	for i:int in range(1,ramp.size()):
		lips.append(ramp[i-1])
		lips.append(ramp[i])
	var sidewalk := {"edge":ramp, "start_out":Vector2(-mouth.dir.y,mouth.dir.x),
		"end_out":Vector2(mouth.dir.y,-mouth.dir.x), "start_row":mouth.row, "end_row":mouth.row}
	# Polygon order follows the exterior from the stem's lower lip, around the
	# forecourt and back. Add the approach's centre seam vertex before triangulating.
	var middle := (Vector3(mouth.hi)+Vector3(mouth.lo))*.5
	var ring := ramp.duplicate()
	ring.append(middle)
	var outline := path.duplicate()
	outline.append(mouth_center)
	var indices := Geometry2D.triangulate_polygon(outline)
	if indices.is_empty():
		return {}
	var faces:=PackedVector3Array()
	for i:int in range(0,indices.size(),3):
		var a:=indices[i]
		var b:=indices[i+1]
		var c:=indices[i+2]
		if (outline[b]-outline[a]).cross(outline[c]-outline[a]) < 0.0:
			var tmp:=b
			b=c
			c=tmp
		faces.append_array(PackedVector3Array([ring[a],ring[b],ring[c]]))
	if Corners.sections(sidewalk,{},faces).is_empty():
		return {}
	return {"faces":faces, "fascia":lips, "center":Vector3(terminal.x,y+slope*(terminal-mouth_center).dot(outward),terminal.y),
		"ports":1, "corners":[sidewalk], "turnaround_id":str(arm.id), "turnaround_mouth":middle}


static func _curve(path: PackedVector2Array, a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> void:
	var bound := a.distance_to(b)+b.distance_to(c)+c.distance_to(d)
	var steps:=maxi(2,ceili(bound/MAX_STEP_M))
	for i:int in range(1,steps+1):
		var t:=float(i)/steps
		path.append(a.bezier_interpolate(b,c,d,t))
