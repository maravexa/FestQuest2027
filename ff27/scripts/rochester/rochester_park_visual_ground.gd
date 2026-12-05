## Small Park/Oxford visual handoff on the existing distant terrain draw.
## Its grade-seated centre shares the far material's occupied-tile mask.
## Never supplies road collision, navigation, or support for raised decks.
extends RefCounted

const AREA := Rect2(1792,192,768,576)
const PAD := 64.0
const STEP := 16.0
const NX := 49
const NZ := 37
const DECK_TOLERANCE := 0.70
const SEAT := 0.08
var _visual_y := PackedFloat32Array()


func prepare(sample_grade:Callable,far_dem:Callable)->void:
	_visual_y.resize(NX*NZ)
	for z in NZ:
		for x in NX:
			var p:Vector2=AREA.position+Vector2(x,z)*STEP
			var grade:float=sample_grade.call(p)
			var background:float=far_dem.call(p)
			var edge:=minf(minf(p.x-AREA.position.x,AREA.end.x-p.x),minf(p.y-AREA.position.y,AREA.end.y-p.y))
			var weight:=smoothstep(0.0,PAD,edge)
			_visual_y[z*NX+x]=lerpf(background,grade-SEAT,weight) if is_finite(grade) else background


func append_into(vertices:PackedVector3Array,normals:PackedVector3Array,colors:PackedColorArray,
		indices:PackedInt32Array,origin:Vector2,tint:Callable)->void:
	if _visual_y.size()!=NX*NZ:
		return
	var first:=vertices.size()
	for z in NZ:
		for x in NX:
			var p:Vector2=AREA.position+Vector2(x,z)*STEP
			var y:=_visual_y[z*NX+x]
			vertices.append(Vector3(p.x-origin.x,y,p.y-origin.y))
			normals.append(Vector3.UP)
			colors.append(tint.call(y,p))
			if x<NX-1 and z<NZ-1:
				var i:=first+z*NX+x
				indices.append_array(PackedInt32Array([i,i+1,i+NX,i+1,i+NX+1,i+NX]))


func visual_height(p:Vector2)->float:
	if not AREA.has_point(p) or _visual_y.is_empty():
		return INF
	var grid:Vector2=(p-AREA.position)/STEP
	var x:=clampi(floori(grid.x),0,NX-2)
	var z:=clampi(floori(grid.y),0,NZ-2)
	var f:=grid-Vector2(x,z)
	var i:=z*NX+x
	var a:=_visual_y[i]
	var b:=_visual_y[i+1]
	var c:=_visual_y[i+NX]
	var d:=_visual_y[i+NX+1]
	if f.x+f.y<=1.0:
		return a+(b-a)*f.x+(c-a)*f.y
	return d+(c-d)*(1.0-f.x)+(b-d)*(1.0-f.y)


func supports(at:Vector3,arc:Dictionary)->bool:
	if not AREA.grow(-PAD-STEP).has_point(Vector2(at.x,at.z)) or arc.is_empty():
		return false
	if absf(float(arc.get("grade_from",1.0)))>0.07 or absf(float(arc.get("grade_to",1.0)))>0.07:
		return false
	return absf(visual_height(Vector2(at.x,at.z))-at.y)<=DECK_TOLERANCE
