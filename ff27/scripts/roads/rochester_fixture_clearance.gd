## Place the physical footprint of roadside fixtures outside the finished
## pedestrian/vehicle meshes. Preserves source XY for routing and evidence.
extends RefCounted

const TILE := 256.0
const BIN := 8.0
const META := &"rochester_fixture_clearance_index"
const ROAD := [&"RochesterRoadDeck", &"RochesterParkingApron"]
const WALK := [
	&"RochesterNetworkSidewalk", &"RochesterNetworkCurb", &"RochesterSidewalk",
	&"RochesterCurbs", &"RochesterDetectableWarnings",
]
const OFFSETS := [0.0,0.32,0.57,0.84,1.14,1.47,1.84,2.24,2.70,3.16,3.65,4.18]
const HEIGHT_WINDOW := 0.79
const TILE_EDGE_HALO := 5.0
const BUFFER := 0.09


static func _xz(p: Vector3)->Vector2:
	return Vector2(p.x,p.z)


static func _index(root: Node3D)->Dictionary:
	if root.has_meta(META):
		return root.get_meta(META)
	var bins: Dictionary={}
	for name: StringName in ROAD+WALK:
		var mesh_node := root.get_node_or_null(NodePath(name)) as MeshInstance3D
		if not is_instance_valid(mesh_node) or mesh_node.mesh==null:
			continue
		var faces:=mesh_node.mesh.get_faces()
		for i in range(0,faces.size(),3):
			var a:Vector3=root.position+mesh_node.transform*faces[i]
			var b:Vector3=root.position+mesh_node.transform*faces[i+1]
			var c:Vector3=root.position+mesh_node.transform*faces[i+2]
			var pa:=_xz(a)
			var pb:=_xz(b)
			var pc:=_xz(c)
			if absf((pb-pa).cross(pc-pa))<0.00003:
				continue
			var lo:=Vector2i((pa.min(pb).min(pc)/BIN).floor())
			var hi:=Vector2i((pa.max(pb).max(pc)/BIN).floor())
			var tri:=[a,b,c,ROAD.has(name)]
			for x in range(lo.x,hi.x+1):
				for z in range(lo.y,hi.y+1):
					bins.get_or_add(Vector2i(x,z),[]).append(tri)
	root.set_meta(META,bins)
	return bins


static func _tri_distance_at_level(tri:Array,p:Vector3)->float:
	var a:Vector3=tri[0]
	var b:Vector3=tri[1]
	var c:Vector3=tri[2]
	if p.y<minf(a.y,minf(b.y,c.y))-HEIGHT_WINDOW or p.y>maxf(a.y,maxf(b.y,c.y))+HEIGHT_WINDOW:
		return INF
	var xy:=_xz(p)
	var o:=_xz(a)
	var u:=_xz(b)-o
	var v:=_xz(c)-o
	var q:=xy-o
	var den:=u.cross(v)
	var ub:=q.cross(v)/den
	var vc:=u.cross(q)/den
	if ub>=0.0 and vc>=0.0 and ub+vc<=1.0 and absf(a.y+(b.y-a.y)*ub+(c.y-a.y)*vc-p.y)<=HEIGHT_WINDOW:
		return 0.0
	var d2:=INF
	for edge:Array in [[a,b],[b,c],[c,a]]:
		var e:Vector3=edge[0]
		var f:Vector3=edge[1]
		var d:=_xz(f-e)
		if d.length_squared()<0.000001:
			continue
		var t:=clampf((xy-_xz(e)).dot(d)/d.length_squared(),0.0,1.0)
		if absf(lerpf(e.y,f.y,t)-p.y)<=HEIGHT_WINDOW:
			d2=minf(d2,xy.distance_squared_to(_xz(e)+t*d))
	return d2


static func hits(tiles:Array,p:Vector3,radius:float,road_only:=false)->bool:
	var at:=_xz(p)
	var lo:=Vector2i(((at-Vector2.ONE*radius)/BIN).floor())
	var hi:=Vector2i(((at+Vector2.ONE*radius)/BIN).floor())
	for tile:Node3D in tiles:
		var bins:=_index(tile)
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				for tri:Array in bins.get(Vector2i(x,z),[]):
					if (not road_only or tri[3]) and _tri_distance_at_level(tri,p)<radius*radius:
						return true
	return false


static func _tiles(map:Node3D,base:Vector3,stage:Node3D,require_halo:=false,extra_reach:=0.0)->Array:
	var result:Array[Node3D]=[]
	var at:=_xz(base)
	var reach:=Vector2.ONE*(TILE_EDGE_HALO+float(OFFSETS[-1])+extra_reach)
	var lo:=Vector2i(((at-reach)/TILE).floor())
	var hi:=Vector2i(((at+reach)/TILE).floor())
	var own:=Vector2i((at/TILE).floor())
	var loaded:Dictionary=map._loaded
	var stage_tile:=Vector2i((_xz(stage.position)/TILE).floor()) if is_instance_valid(stage) else Vector2i(10000,10000)
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			var t:=Vector2i(x,z)
			var root:Node3D=stage if t==stage_tile else loaded.get(t)
			if not is_instance_valid(root):
				# Without the owning surface we do not make a visual or collider.
				if t==own or (require_halo and map._in_bounds(t)):
					return []
				continue
			result.append(root)
	return result


## Keep the original site when safe. For a blocked site, move outward first
## and only a small distance. Never walk a fixture across another pavement
## into a different island; a missing/too-tight verge suppresses the fixture.
static func fit(map:Node3D,base:Vector3,outward:Vector2,radius:float,sample:Callable,
		stage:Node3D=null,elevated:=false)->Vector3:
	if not is_instance_valid(map) or not base.is_finite():
		return Vector3.INF
	var tiles:=_tiles(map,base,stage,true)
	var site_sample:=func(p:Vector2)->float:
		if map._bridge_wet(p):
			return INF
		return float(sample.call(p)) if sample.is_valid() else base.y
	return fit_surfaces(tiles,base,outward,radius,site_sample,elevated)


static func fit_surfaces(tiles:Array,base:Vector3,outward:Vector2,radius:float,
		sample:Callable,elevated:=false)->Vector3:
	if tiles.is_empty():
		return Vector3.INF
	var pos:=_xz(base)
	var pad:=clampf(radius,0.04,0.60)+BUFFER
	if not hits(tiles,base,pad):
		return base
	# Elevated legacy lamps are supported by a structure, not nearby terrain.
	# Don't sidestep them off a deck to fabricate a cantilever.
	if elevated:
		return Vector3.INF
	var out:=outward.normalized()
	if out.is_zero_approx():
		out=Vector2.RIGHT
	var tangent:=out.orthogonal()
	for d:float in OFFSETS:
		if d==0.0:
			continue
		for nudge:float in [0.0,0.42,-0.42,0.76,-0.76]:
			var p:=pos+out*d+tangent*nudge
			var support:=float(sample.call(p)) if sample.is_valid() else base.y
			if not is_finite(support) or absf(support-base.y)>HEIGHT_WINDOW:
				continue
			# Check both source-level fabric and actual resulting footing.
			var target:=Vector3(p.x,support,p.y)
			if hits(tiles,Vector3(p.x,base.y,p.y),pad) or hits(tiles,target,pad):
				continue
			var crosses:=false
			for fraction:float in [0.45,0.72]:
				var mid:=base.lerp(target,fraction)
				if hits(tiles,mid,pad,true) and not hits(tiles,base,pad,true):
					crosses=true
					break
			if not crosses:
				return target
	return Vector3.INF


static func ready(map:Node3D,base:Vector3,stage:Node3D=null)->bool:
	return not _tiles(map,base,stage,true).is_empty()


static func neighborhood_stamp(map:Node3D,base:Vector3,extra_reach:=0.0)->String:
	var ids:=PackedStringArray()
	for root:Node3D in _tiles(map,base,null,false,extra_reach):
		ids.append(str(root.get_instance_id()))
	return ",".join(ids)


## Fallback for corner signs whose azimuth describes the blade, not its foot.
## Use the closest frontage's outward side; prefer two perpendicular curb
## directions for a true corner so we don't merely move along one sidewalk.
static func away_from_roads(map:Node3D,base:Vector3)->Vector2:
	var p:=_xz(base)
	var tile:=Vector2i((p/TILE).floor())
	var ranked:Array[Vector3]=[]
	for x in range(tile.x-1,tile.x+2):
		for z in range(tile.y-1,tile.y+2):
			for row:Array in map._roads.get("%d,%d"%[x,z],[]):
				if row.size()<7 or absf(float(row[4]))>0.1 or absf(float(row[5]))>0.1:
					continue
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				var q:=Geometry2D.get_closest_point_to_segment(p,a,b)
				var delta:=p-q
				if delta.length_squared()>19.0*19.0 or delta.length_squared()<0.01:
					continue
				var out:=delta.normalized()
				ranked.append(Vector3(out.x,maxf(0.0,delta.length()-float(row[6])),out.y))
	if ranked.is_empty():
		return Vector2.RIGHT
	ranked.sort_custom(func(a:Vector3,b:Vector3)->bool: return a.y<b.y)
	var best:=Vector2(ranked[0].x,ranked[0].z)
	for item:Vector3 in ranked:
		if item.y>ranked[0].y+2.8:
			break
		var axis:=Vector2(item.x,item.z)
		if axis.dot(best)>=-0.02 and axis.dot(best)<0.76:
			return (axis+best).normalized()
	return best
