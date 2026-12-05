## Approved real aisle/street anchors; shared fitted road cross-section stays
## authoritative for travel lanes, grades, tile ownership and curb alignment.
extends RefCounted

const PATH := "res://ff27/data/rochester/rochester-parking.json.gz"
const PITCH := [6.4,3.2]
const TAPER := [5.0,2.0]
const PAD := [2.68,5.5]
const MAX_RESAMPLE := 2.0

var records: Dictionary
var report: Dictionary
var slots: Array[Dictionary] = []
var _pavement := SurfaceTool.new()
var _markings := SurfaceTool.new()


static func source() -> Dictionary:
	var raw := FileAccess.get_file_as_bytes(PATH).decompress_dynamic(640_000,FileAccess.COMPRESSION_GZIP)
	var doc: Variant = JSON.parse_string(raw.get_string_from_utf8())
	return doc if doc is Dictionary and doc.get("format",0)==1 and doc.get("roads") is Dictionary else {}


static func row_key(row:Array) -> String:
	return "%s@%d,%d,%d,%d"%[str(row[9]),roundi(float(row[0])*100.0),roundi(float(row[1])*100.0),
		roundi(float(row[2])*100.0),roundi(float(row[3])*100.0)]


func _init(data:Dictionary) -> void:
	records=data.get("roads",{})
	report=data.get("report",{})
	_pavement.begin(Mesh.PRIMITIVE_TRIANGLES)
	_markings.begin(Mesh.PRIMITIVE_TRIANGLES)


func extend(row:Array,frames:Array,origin:Vector2,ground:Callable,reserved:Callable,wet:Callable) -> Array:
	# This guard also rejects re-profiled/raised roads after map authoring.
	if row.size()<10 or frames.size()<2 or maxf(absf(float(row[4])),absf(float(row[5])))>.10:
		return []
	var key := row_key(row)
	if not records.has(key):
		return []
	var from := Vector2(row[0],row[1])
	var along := Vector2(row[2],row[3])-from
	var length := along.length()
	if length<0.1:
		return []
	along /= length
	var positions:Array[float]=[]
	for frame:Dictionary in frames:
		var p:Vector3=frame.mid
		positions.append((Vector2(p.x,p.z)-from).dot(along))
	var retained: Array[Dictionary]=[]
	var breaks := positions.duplicate()
	for spec:Array in records[key]:
		if spec.size()!=5:
			continue
		var side:=int(spec[0])
		var lo:=float(spec[1])
		var count:=int(spec[2])
		var kind:=int(spec[3])
		if abs(side)!=1 or kind<0 or kind>1 or count<1 or count>12:
			continue
		var hi:=lo+count*float(PITCH[kind])
		var taper:=float(TAPER[kind])
		var width:=float(PAD[kind])
		if lo-taper<positions[0]+3.0 or hi+taper>positions[-1]-3.0:
			continue
		var first:=_sample(frames,positions,lo)
		var last:=_sample(frames,positions,hi)
		var a:=_rim(first,side)
		var b:=_rim(last,side)
		var center:=Vector2((a.x+b.x)*.5,(a.z+b.z)*.5)
		var extent:=Vector2(absf(b.x-a.x),absf(b.z-a.z))*.5+Vector2.ONE*(width+1.9)
		if (reserved.is_valid() and bool(reserved.call(center,extent))) 				or absf(b.y-a.y)>maxf(.48,(hi-lo)*.076):
			continue
		var checks := maxi(2,ceili((hi-lo+2.0*taper)/MAX_RESAMPLE))
		var safe:=true
		for i in range(checks+1):
			var s:=lerpf(lo-taper,hi+taper,float(i)/float(checks))
			var frame:=_sample(frames,positions,s)
			var inner:=_rim(frame,side)
			var offset:=_out(frame,side)
			var spread:=_width(s,lo,hi,taper,width)
			for x:float in [0.20,.52,.86,1.0]:
				var p:=Vector2(inner.x,inner.z)+offset*spread*x
				var y:=float(ground.call(p))
				if not is_finite(y) or y>inner.y+.16 or y<inner.y-.54 						or (wet.is_valid() and bool(wet.call(p))):
					safe=false
					break
			if not safe:break
		if not safe:
			continue
		var spec_id:="%s/%d/%d/%d"%[key,side,kind,roundi(lo*100.0)]
		retained.append({"lo":lo,"hi":hi,"side":side,"kind":kind,"taper":taper,"width":width,"id":spec_id})
		for i in range(checks+1):
			breaks.append(lerpf(lo-taper,hi+taper,float(i)/float(checks)))
		breaks.append(lo)
		breaks.append(hi)
		for n in count:
			var pitch:=float(PITCH[kind])
			var s:=lo+(float(n)+.5)*pitch
			var left:=lo+float(n)*pitch+(.12 if kind==0 else 0.0)
			var right:=left+pitch-(.24 if kind==0 else 0.0)
			var inner_pad:=.12
			var far_pad:=width-.14
			var corners:Array[Vector3]=[
				_at(frames,positions,left,side,inner_pad,width,ground),
				_at(frames,positions,left,side,far_pad,width,ground),
				_at(frames,positions,right,side,far_pad,width,ground),
				_at(frames,positions,right,side,inner_pad,width,ground)]
			var shift:=Vector3(origin.x,0,origin.y)
			if kind==0:
				for i in 4:
					_stripe(corners[i]-shift,corners[(i+1)%4]-shift)
			else:
				# Shared white dividers with an open aisle edge; don't box
				# each perpendicular stall like an isolated curbside bay.
				_stripe(corners[0]-shift,corners[1]-shift)
				_stripe(corners[1]-shift,corners[2]-shift)
				if n==count-1:
					_stripe(corners[2]-shift,corners[3]-shift)
			var fwd:=along*float(side) if kind==0 else Vector2(-along.y,along.x)*float(side)
			var world:=_at(frames,positions,s,side,width*.5,width,ground)+Vector3.UP*.19
			slots.append({"id":spec_id+"/%d"%n,"position":world,"yaw":atan2(-fwd.x,-fwd.y),
				"kind":&"street" if kind==0 else &"lot","name":str(row[7])})
	if retained.is_empty():
		return []
	breaks.sort()
	var expanded:Array[Dictionary]=[]
	var raw_previous:Dictionary={}
	var prev:Dictionary={}
	var shift:=Vector3(origin.x,0,origin.y)
	for s:float in breaks:
		if not prev.is_empty() and s-float(prev.parking_station)<.001:
			continue
		var raw:=_sample(frames,positions,s)
		var frame:=raw.duplicate()
		frame.parking_station=s
		for spec:Dictionary in retained:
			var width:=_width(s,spec.lo,spec.hi,spec.taper,spec.width)
			if width>.001:
				var rim:=_rim(raw,spec.side)
				frame["left" if spec.side==1 else "right"]=_outside(rim,_out(raw,spec.side),width,ground)
		if not prev.is_empty():
			for side in [1,-1]:
				var a:=_rim(raw_previous,side)-shift
				var b:=_rim(raw,side)-shift
				var c:=_rim(prev,side)-shift
				var d:=_rim(frame,side)-shift
				if a.distance_squared_to(c)+b.distance_squared_to(d)>.000008:
					_quad(_pavement,a,b,d,c,shift,Color.WHITE)
		expanded.append(frame)
		prev=frame
		raw_previous=raw
	return expanded


func finish() -> Dictionary:
	if slots.is_empty():
		return {}
	_pavement.index()
	_markings.index()
	return {"surface":_pavement.commit(),"paint":_markings.commit(),"slots":slots}


func _sample(frames:Array,positions:Array[float],s:float) -> Dictionary:
	for i in range(1,frames.size()):
		if s<=positions[i]+.001 or i==frames.size()-1:
			if absf(positions[i]-s)<.001:
				return frames[i]
			if absf(positions[i-1]-s)<.001:
				return frames[i-1]
			var t:=clampf(inverse_lerp(positions[i-1],positions[i],s),0,1)
			var f:Dictionary=frames[i-1].duplicate()
			for k in ["left","right","mid"]:
				f[k]=(frames[i-1][k] as Vector3).lerp(frames[i][k],t)
			f.station=lerpf(float(frames[i-1].station),float(frames[i].station),t)
			return f
	return frames[-1]


static func _rim(frame:Dictionary,side:int) -> Vector3:
	return frame.left if side==1 else frame.right


static func _out(frame:Dictionary,side:int) -> Vector2:
	var v:Vector3=_rim(frame,side)-_rim(frame,-side)
	return Vector2(v.x,v.z).normalized()


static func _width(s:float,lo:float,hi:float,taper:float,pad:float) -> float:
	return pad*smoothstep(lo-taper,lo,s)*(1.0-smoothstep(hi,hi+taper,s))


static func _outside(inner:Vector3,outward:Vector2,width:float,ground:Callable) -> Vector3:
	var p:=Vector2(inner.x,inner.z)+outward*width
	var grade:=minf(.13,width*.028)
	var y:=clampf(float(ground.call(p))+.035,inner.y-grade,inner.y+grade)
	return Vector3(p.x,y,p.y)


func _at(frames:Array,positions:Array[float],s:float,side:int,width:float,full:float,ground:Callable) -> Vector3:
	var frame:=_sample(frames,positions,s)
	var inner:=_rim(frame,side)
	return inner.lerp(_outside(inner,_out(frame,side),full,ground),width/full)


func _stripe(a:Vector3,b:Vector3) -> void:
	var offset:=Vector3(-(b-a).z,0.0,(b-a).x).normalized()*.047
	var lift:=Vector3.UP*.022
	_quad(_markings,a-offset+lift,b-offset+lift,b+offset+lift,a+offset+lift,Vector3.ZERO,Color.WHITE)


static func _quad(tool:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,shift:Vector3,color:Color) -> void:
	for tri:Array in [[a,b,c],[a,c,d]]:
		var edge:Vector3=tri[1]-tri[0]
		var n:Vector3=-edge.cross(tri[2]-tri[0])
		if n.length_squared()<.0000000001:
			continue
		if n.y<0:
			var swap:Vector3=tri[1]
			tri[1]=tri[2]
			tri[2]=swap
			n=-n
		tool.set_normal(n.normalized())
		for v:Vector3 in tri:
			tool.set_uv(Vector2(v.x+shift.x,v.z+shift.z))
			tool.set_uv2(Vector2.ZERO)
			tool.set_color(color)
			tool.add_vertex(v)
