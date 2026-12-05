## Shared crossing curb profiles and tactile finish for both Rochester streetscape builders.
## Distances are game dimensions. Sites come from the crossing builder, not GPS guesses.
extends RefCounted

const Paint := preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const TEXTURE := preload("res://ff27/scripts/roads/rochester_tactile_paver.gdshader")
const LIP_M := 0.018
const BLEND_M := 1.55
const PAD_WIDTH_M := 1.4 # measured along the kerb
const PAD_DEPTH_M := 0.61
const STRIP_BIAS_M := 0.003
const CURB_JOIN_M := 0.025

static func range_for(near_m:float,far_m:float)->Vector2:
	return range_at((near_m+far_m)*0.5)


static func range_at(center:float)->Vector2:
	return Vector2(center-PAD_WIDTH_M*0.5,center+PAD_WIDTH_M*0.5)

## Build one zebra centered on the same two curb stations used by the ramps.
## The two sides may have different setbacks at a skewed junction. x in the
## paint sampler follows the source row, even for a reversed approach.
static func stamp_crossing(draw:PackedVector3Array,approach:Dictionary,centers:Vector2,
		half_depth:float,source_id:String,provenance:String)->Dictionary:
	var near_station:=minf(centers.x,centers.y)-half_depth
	var far_station:=maxf(centers.x,centers.y)+half_depth
	if near_station<0.0 or float(approach.length)<far_station or half_depth<PAD_WIDTH_M*0.5:
		return {}
	var a_frame:=Paint._frame_at(approach,centers.x)
	var b_frame:=Paint._frame_at(approach,centers.y)
	if a_frame.is_empty() or b_frame.is_empty():
		return {}
	var half_width:=minf(float(a_frame.width),float(b_frame.width))
	if half_width<2.7 or half_width>8.25:
		return {}
	var a:=Paint._point_at(approach,Vector2(-float(a_frame.width),centers.x))
	var b:=Paint._point_at(approach,Vector2(float(b_frame.width),centers.y))
	if not a.is_finite() or not b.is_finite():
		return {}
	var count:=clampi(roundi((half_width*2.0-0.65)/0.73)+1,7,23)
	var first_vertex:=draw.size()
	for i in count:
		var center:=lerpf(0.325/half_width,1.0-0.325/half_width,float(i)/float(count-1))
		var lo:=center-0.16/(2.0*half_width)
		var hi:=center+0.16/(2.0*half_width)
		var quad:=PackedVector2Array([
			_paint_point(approach,centers,lo,-half_depth),_paint_point(approach,centers,hi,-half_depth),
			_paint_point(approach,centers,hi,half_depth),_paint_point(approach,centers,lo,half_depth)
		])
		if not Paint._stamp(draw,approach,quad):
			draw.resize(first_vertex)
			return {}
	return {"source_id":source_id,"a":a,"b":b,
		"distance_m":Vector2(a.x-b.x,a.z-b.z).length(),"provenance":provenance,
		"out_a":a_frame.out,"out_b":b_frame.out,"centers":centers,"half_depth_m":half_depth,
		"near_station_m":near_station,"far_station_m":far_station,
		"paint_face_range":Vector2i(first_vertex,draw.size())}


static func _paint_point(approach:Dictionary,centers:Vector2,across:float,along:float)->Vector2:
	var station:=lerpf(centers.x,centers.y,across)+along
	var width:float=Paint._frame_at(approach,station).width
	return Vector2((across*2.0-1.0)*width,station)


## Traffic mast flanges have a 0.28 m radius. Reserve a further 10 cm
## around both warning plates without changing the signal's span or aim.
static func clear_mast_location(crossings:Array,point:Vector2,bevel_m:float,walk_width_m:float)->Vector2:
	const CLEAR_M:=0.38
	var footprints:Array[Dictionary]=[]
	var affected:Dictionary={}
	for crossing:Dictionary in crossings:
		for end:Array in [[crossing.a,crossing.b,crossing.out_a],[crossing.b,crossing.a,crossing.out_b]]:
			var tangent:Vector2=end[2]
			var origin:=Vector2(end[0].x,end[0].z)
			var across:=origin-Vector2(end[1].x,end[1].z)
			var normal:=tangent.orthogonal()
			if normal.dot(across)<0.0:
				normal=-normal
			var pad:Dictionary={"origin":origin,"tangent":tangent,"normal":normal}
			footprints.append(pad)
			if affected.is_empty() and _plate_distance(pad,point,bevel_m)<CLEAR_M:
				affected=pad
	if affected.is_empty():
		return point
	for d:float in [0.16,0.25,0.4,0.55,0.72,0.92,1.14,1.36]:
		for step:Vector2 in [affected.normal*d,affected.tangent*d,-affected.tangent*d,
				(affected.tangent+affected.normal)*d*.707,(-affected.tangent+affected.normal)*d*.707]:
			var candidate:=point+step
			var from_edge:float=affected.normal.dot(candidate-affected.origin)
			if from_edge<bevel_m+.30 or from_edge>walk_width_m-.31:
				continue
			if footprints.all(func(pad:Dictionary)->bool: return _plate_distance(pad,candidate,bevel_m)>=CLEAR_M):
				return candidate
	return point


static func _plate_distance(pad:Dictionary,point:Vector2,bevel:float)->float:
	var relative:Vector2=point-pad.origin
	var along:float=relative.dot(pad.tangent)
	var lateral:float=relative.dot(pad.normal)
	return Vector2(maxf(0.0,absf(along)-PAD_WIDTH_M*.5),
		maxf(0.0,maxf(bevel-lateral,lateral-bevel-PAD_DEPTH_M))).length()


static func lip_at(s:float,plateau:Vector2,normal_lip:float)->float:
	var distance:=maxf(maxf(plateau.x-s,s-plateau.y),0.0)
	return lerpf(minf(normal_lip,LIP_M),normal_lip,smoothstep(0.0,BLEND_M,distance))

static func split(a:float,b:float,plateau:Vector2)->PackedFloat32Array:
	var ss:=PackedFloat32Array([a])
	for p:float in [plateau.x-BLEND_M,plateau.x-BLEND_M*.5,plateau.x,plateau.y,plateau.y+BLEND_M*.5,plateau.y+BLEND_M]:
		if p>a+.0005 and p<b-.0005:
			ss.append(p)
	ss.append(b)
	return ss

static func on_plateau(s:float,plateau:Vector2)->bool:
	return s>=plateau.x-0.0005 and s<=plateau.y+0.0005

static func pad(a:Vector3,outer_a:Vector3,b:Vector3,outer_b:Vector3)->PackedVector3Array:
	# Identical pavement plane but independent lightweight orange finish. Exact
	# shared geometry supplies collision; the dots are visual, not wheel bumps.
	var x := a+Vector3.UP*STRIP_BIAS_M
	var y := a.move_toward(outer_a,PAD_DEPTH_M)+Vector3.UP*STRIP_BIAS_M
	var u := b+Vector3.UP*STRIP_BIAS_M
	var v := b.move_toward(outer_b,PAD_DEPTH_M)+Vector3.UP*STRIP_BIAS_M
	return PackedVector3Array([x,y,v,u])

static func material()->ShaderMaterial:
	var m:=ShaderMaterial.new()
	m.shader=TEXTURE
	return m
