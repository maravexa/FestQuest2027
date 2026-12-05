## Conservative horizontal allocation between facing one-way carriageways.
## The opposing side gets the same share; unrelated vertical levels and
## crossing streets are not neighbors. The GIS halo is independent of residency.
extends RefCounted

const Width = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const JOIN_TOLERANCE_M := .08
const FULL_WALK_M := 1.85
const NARROW_MEDIAN_M := 1.50

static func neighborhood(roads:Dictionary, origin:Vector2)->Array:
	var tile:=Vector2i((origin/256.0).floor())
	var list:Array=[]
	for z in range(tile.y-1,tile.y+2):
		for x in range(tile.x-1,tile.x+2):
			for r:Array in roads.get("%d,%d"%[x,z],[]):
				if _one_way(r):
					list.append(r)
	return list

static func _one_way(row:Array)->bool:
	return row.size()>=10 and str(row[8]) in ["TF","FT"] and maxf(float(row[4]),float(row[5]))<=.10

static func peers(row:Array, halo:Array)->Array:
	var out:Array=[]
	if not _one_way(row):return out
	var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3])
	var dir:=a.direction_to(b)*(1.0 if row[8]=="FT" else -1.0)
	var bounds:=Rect2(a.min(b),a.max(b)-a.min(b)).grow(float(row[6])+15.0)
	for r:Array in halo:
		if r==row:continue
		var c:=Vector2(r[0],r[1]);var d:=Vector2(r[2],r[3])
		if not bounds.intersects(Rect2(c.min(d),c.max(d)-c.min(d)).grow(float(r[6])),true):continue
		var delta:=d-c
		if delta.length_squared()<.01:continue
		var heading:=delta.normalized()*(1.0 if r[8]=="FT" else -1.0)
		if dir.dot(heading)>-.72:continue
		out.append([c,d,Width.half_width_at(r,0.),Width.half_width_at(r,1.)])
	return out

## The shortest opposite-edge clearance, halved and bounded by the toward-side
## half-plane. Outside a segment use its endpoint cap so adjacent GIS fragments
## agree across tile splits. No filtering based on the name or source ID.
static func budget(edge:Vector2, outward:Vector2, neighbors:Array)->float:
	var room:=INF
	var norm:=outward.normalized()
	for info:Array in neighbors:
		var p:Vector2=info[0];var delta:Vector2=info[1]-p
		var t:=clampf((edge-p).dot(delta)/delta.length_squared(),0.0,1.0)
		var offset:Vector2=p+delta*t-edge
		var forward:=offset.dot(norm)
		# The two asphalt footprints themselves can overlap at the nose of a fork.
		# A neighbor between our centerline and edge leaves no space, not infinity.
		if forward < -outward.length()*.5:continue
		var w:=lerpf(float(info[2]),float(info[3]),t)
		room=minf(room,maxf(0.,.5*(offset.length()-w)-JOIN_TOLERANCE_M))
	return room

## Do not turn a thin separator into a pedestrian strip narrower than a body.
## Keep a rolled curb across narrow medians; normal width returns continuously.
static func fit(q:Array[Vector3], room:float)->Array[Vector3]:
	if is_inf(room):return q
	var dir:=Vector3(q[2].x-q[0].x,0.,q[2].z-q[0].z)
	var span:=dir.length()
	if span<.0001:return q
	var unit:=dir/span
	var bevel:=Vector2(q[1].x-q[0].x,q[1].z-q[0].z).length()
	var soft:=smoothstep(NARROW_MEDIAN_M,FULL_WALK_M+.28,room)
	var width:=minf(room,lerpf(minf(.20,bevel),span,soft))
	var curb_width:=minf(width,lerpf(minf(.20,bevel),bevel,soft))
	var height:=q[1].y-q[0].y
	# Preserve the original bevel grade even when the median runs out at a fork.
	var rise:=height*minf(1.,curb_width/maxf(.001,bevel))
	return [q[0],q[0]+unit*curb_width+Vector3.UP*rise,q[0]+unit*width+Vector3.UP*(rise+(q[2].y-q[1].y)*soft)]

static func apron(sampler:RefCounted, edge:Vector3, outward:Vector2, room:float)->PackedVector3Array:
	if room<=.001:return PackedVector3Array([edge,edge])
	var p:=sampler.apron(edge,outward) as PackedVector3Array
	if is_inf(room):return p
	var a:=Vector2(edge.x,edge.z);var b:=Vector2(p[1].x,p[1].z)
	var span:=a.distance_to(b)
	if span<=room or span<.0001:return p
	var at:=a+outward.normalized()*maxf(0.,room)
	return PackedVector3Array([edge,Vector3(at.x,minf(edge.y,sampler.sample(at))-.035,at.y)])
