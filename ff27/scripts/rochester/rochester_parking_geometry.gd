## Approved real aisle/street anchors; shared fitted road cross-section stays
## authoritative for travel lanes, grades, tile ownership and curb alignment.
extends RefCounted

const PATH := "res://ff27/data/rochester/rochester-parking.json.gz"
const PITCH := [6.4,3.2]
const TAPER := [5.0,2.0]
const PAD := [2.68,5.5]
const MAX_RESAMPLE := 2.0

var records: Dictionary
var _parcel: RefCounted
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


func _init(data:Dictionary, parcel:RefCounted=null) -> void:
	_parcel=parcel
	records=data.get("roads",{})
	report=data.get("report",{})
	_pavement.begin(Mesh.PRIMITIVE_TRIANGLES)
	_markings.begin(Mesh.PRIMITIVE_TRIANGLES)


func extend(row:Array,frames:Array,origin:Vector2,ground:Callable,reserved:Callable,wet:Callable) -> Array:
	# This guard also rejects re-profiled/raised roads after map authoring.
	if row.size()<10 or frames.size()<2 or maxf(absf(float(row[4])),absf(float(row[5])))>.10:
		return []
	var key := row_key(row)
	if _parcel!=null and _parcel.ready and _parcel.matches(row):
		return _extend_parcel(row,frames,origin)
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


## One orthophoto-traced parcel, not disconnected bay pockets. Copy the
## matched imported aisle cross-sections onto the exact same analytic grade
## as its wings; the production road writer still owns its centre strip.
func _extend_parcel(row:Array,frames:Array,origin:Vector2) -> Array:
	var positions:Array[float]=[]
	for source:Dictionary in frames:
		var at:Vector3=source.mid
		var c:Vector2=_parcel.local(Vector2(at.x,at.z))
		positions.append(c.x)
	if positions[0]>float(_parcel.first) or positions[-1]<float(_parcel.last):
		return []
	var breaks:=positions.duplicate()
	var start_tie:=maxf(positions[0],float(_parcel.first)-float(_parcel.TIE_MARGIN_M))
	var finish_tie:=minf(positions[-1],float(_parcel.last)+float(_parcel.TIE_MARGIN_M))
	breaks.append(start_tie)
	breaks.append(finish_tie)
	for x:Vector2 in _parcel.local_outline:
		breaks.append(x.x)
	var span:float=float(_parcel.last)-float(_parcel.first)
	var intervals:=maxi(1,ceili(span/1.45))
	for i in range(intervals+1):
		breaks.append(lerpf(_parcel.first,_parcel.last,float(i)/intervals))
	breaks.sort()
	var sewn:Array[Dictionary]=[]
	var boundary:Array[Dictionary]=[]
	var prev:= -INF
	var shift:=Vector3(origin.x,0,origin.y)
	for s:float in breaks:
		if s-prev<.001 or s<positions[0]-.001 or s>positions[-1]+.001:
			continue
		prev=s
		var a:=_sample(frames,positions,s).duplicate()
		var blend:=smoothstep(start_tie,_parcel.first,s)*(1.0-smoothstep(_parcel.last,finish_tie,s))
		if blend>0.0:
			for key:String in ["left","mid","right"]:
				var p:Vector3=a[key]
				var q:Vector2=_parcel.local(Vector2(p.x,p.z))
				p.y=lerpf(p.y,_parcel.grade(q.x,q.y),blend)
				a[key]=p
			a.shading=PackedVector3Array() # use the actual shared plane normal
		var b:=a.duplicate()
		var band:Vector2=_parcel.cut(s)
		if band.is_finite():
			for side:int in [1,-1]:
				var edge:=_rim(a,side)
				var projected:Vector2=_parcel.local(Vector2(edge.x,edge.z))
				var bound:=band.y if side==1 else band.x
				if float(side)*(bound-projected.y)>.0001:
					b["left" if side==1 else "right"]=_parcel.place(s,bound)
		if not sewn.is_empty():
			for side:int in [1,-1]:
				var a0:=_rim(sewn[-1],side)-shift
				var b0:=_rim(boundary[-1],side)-shift
				var a1:=_rim(a,side)-shift
				var b1:=_rim(b,side)-shift
				if a0.distance_squared_to(b0)+a1.distance_squared_to(b1)>.000008:
					_quad(_pavement,a0,a1,b1,b0,shift,Color.WHITE)
		sewn.append(a)
		boundary.append(b)
	# Keep the logical NYS road, navigation and parking ids; publish
	# the actual graded aisle surface through the existing writer.
	frames.assign(sewn)
	var source:=row_key(row)
	for bank:Array in _parcel.BANKS:
		var first:=float(bank[3])
		var nose:=float(bank[4])
		var mouth:=float(bank[5])
		var count:=int(bank[2])
		var id_root:="%s/%d/1/%d"%[source,int(bank[0]),roundi(float(bank[1])*100.0)]
		var forward:Vector2=_parcel.across*signf(nose-mouth)
		for n in range(count+1):
			var s:=first+float(n)*float(PITCH[1])
			_stripe(_parcel.place(s,mouth)-shift,_parcel.place(s,nose)-shift)
			if n==count:
				continue
			var next:=s+float(PITCH[1])
			_stripe(_parcel.place(s,nose)-shift,_parcel.place(next,nose)-shift)
			var position:Vector3=_parcel.place((s+next)*.5,(nose+mouth)*.5)+Vector3.UP*.19
			slots.append({"id":id_root+"/%d"%n,"position":position,"yaw":atan2(-forward.x,-forward.y),
				"kind":&"lot","name":_parcel.NAME,"parcel":true})
	return boundary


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
