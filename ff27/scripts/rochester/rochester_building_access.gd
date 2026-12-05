## A footprint's address is derived from the actual road grid, not a random wall.
## One path recipe supplies the door, approach surface/collision and QA record.
extends RefCounted

const Sections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Finish := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const TILE := 256.0
const WALK_GRID := 8.0
const WALK_HALF := 0.78
const MAX_APPROACH := 23.0
const MAX_SLOPE := 0.20 # game walkability, not a claim of accessible design compliance
const MAX_CROSS_SLOPE := 0.28


static func plan(center:Vector2,dims:Vector3,yaw:float,floor_y:float,seed:int,family:StringName,
		roads:Dictionary,ground:Callable,blocked:Callable,sidewalk:Callable=Callable(),roadside:Callable=Callable())->Array:
	var rows:Array=[]
	var tile:=Vector2i((center/TILE).floor())
	for x in range(tile.x-1,tile.x+2):
		for z in range(tile.y-1,tile.y+2):
			for row:Array in roads.get("%d,%d"%[x,z],[]):
				if not row[7].is_empty() and Finish.eligible_walk(row):
					var a:=Vector2(row[0],row[1])
					var b:=Vector2(row[2],row[3])
					if a.distance_squared_to(b)>4.0 and center.distance_to(Geometry2D.get_closest_point_to_segment(center,a,b))<MAX_APPROACH+maxf(dims.x,dims.z)*0.5+row[6]:
						rows.append(row)
	if rows.is_empty():
		return []
	var good:Array=[]
	var industrial_apron:=roadside if family==&"big_box" else Callable()
	for side in 4:
		var openings:=[0.0]
		var width:=dims.x if side%2==0 else dims.z
		if family==&"porch_duplex" and width>=6.75:
			openings=[-minf(width*0.20,2.2),minf(width*0.20,2.2)]
		elif family==&"rowhouse" and width>=8.25:
			openings=[-width*0.22,width*0.22]
		elif family==&"retail_strip" and width>=16.0:
			openings=[-width*0.24,0.0,width*0.24]
		var doors:Array=[]
		for across:float in openings:
			var link:=_find_side(center,dims,yaw,side,across,floor_y,rows,ground,blocked,sidewalk,industrial_apron)
			if not link.is_empty():
				doors.append(link)
		if not doors.is_empty():
			doors.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a["score"]<b["score"])
			good.append(doors)
	if good.is_empty():
		return []
	good.sort_custom(func(a:Array,b:Array)->bool:return a[0]["score"]<b[0]["score"])
	var front:Array=good[0].duplicate()
	# Primary address is always the best available sidewalk. Seeded rear or
	# side egress requires its own clear route to a distinct street.
	if posmod(seed,4)==0 and good.size()>1:
		for candidate:Array in good.slice(1):
			if candidate[0].street != front[0].street and candidate[0].length<=MAX_APPROACH*0.76:
				var spare:Dictionary=candidate[0]
				spare.secondary=true
				front.append(spare)
				break
	return front


static func _find_side(center:Vector2,dims:Vector3,yaw:float,side:int,across:float,floor_y:float,
		rows:Array,ground:Callable,blocked:Callable,sidewalk:Callable,roadside:Callable)->Dictionary:
	var face_yaw:=yaw+side*PI*0.5
	var normal:=Vector2(0,-1).rotated(-face_yaw)
	var side_dir:=Vector2.RIGHT.rotated(-face_yaw)
	var depth:=dims.z if side%2==0 else dims.x
	var on_wall:=center+normal*depth*0.5+side_dir*across
	var start:=on_wall+normal*0.02
	var candidates:Array=[]
	for row:Array in rows:
		var a:=Vector2(row[0],row[1])
		var b:=Vector2(row[2],row[3])
		var at:=Geometry2D.get_closest_point_to_segment(start,a,b)
		# Near the literal road endpoint, the sidewalk may be mitered away at
		# a corner or driveway. Other connected rows can furnish the address.
		var margin:=minf(2.1,a.distance_to(b)*0.22)
		if at.distance_to(a)<margin or at.distance_to(b)<margin:
			continue
		var toward:=start.direction_to(at)
		var alignment:=toward.dot(normal)
		if alignment<0.72:
			continue
		var verge:=at-toward*(float(row[6])+1.18)
		var exact_y:=INF
		var exact_edge:=false
		var apron_road:=Vector3.INF
		if sidewalk.is_valid():
			var anchor:Vector3=sidewalk.call(verge,a.direction_to(b))
			if anchor.is_finite():
				verge=Vector2(anchor.x,anchor.z)
				exact_y=anchor.y+0.018
				exact_edge=true
			elif roadside.is_valid():
				var apron: Dictionary=roadside.call(start,row)
				if apron.is_empty():
					continue
				verge=apron.apron
				apron_road=apron.road
			else:
				continue
		var length:=start.distance_to(verge)
		if length<(0.62 if apron_road.is_finite() else 0.82) or length>MAX_APPROACH:
			continue
		candidates.append({"row":row,"point":verge,"score":length+(1.0-alignment)*8.0,
			"length":length,"end_y":exact_y,"exact_sidewalk":exact_edge,"apron_road":apron_road})
	candidates.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.score<b.score)
	for prospect:Dictionary in candidates.slice(0,4):
		var end:Vector2=prospect.point
		var step:=start.direction_to(end).orthogonal()*WALK_HALF
		# Reserve the whole walk, not just one centerline. This also keeps a
		# second exit out of adjacent authored lots and opposed driveways.
		var strip:=PackedVector2Array([start+step,start-step,end-step,end+step])
		if blocked.is_valid() and bool(blocked.call(strip,center,prospect.row)):
			continue
		var points:=PackedVector3Array()
		var divisions:=maxi(2,ceili(prospect.length/1.15))
		var valid:=true
		var last_y:=floor_y
		for i in range(divisions+1):
			var p:=start.lerp(end,float(i)/divisions)
			var y:=float(ground.call(p))+0.035
			var left:=float(ground.call(p+step))
			var right:=float(ground.call(p-step))
			if not is_finite(y) or not is_finite(left) or not is_finite(right):
				valid=false
				break
			if i==0:
				y=floor_y
			elif i==divisions:
				# Existing generated sidewalk is raised; finish on it, don't
				# pave over the roadway or leave a curb drop at the end.
				if prospect.exact_sidewalk:
					y=float(prospect.end_y)
				elif not Vector3(prospect.apron_road).is_finite():
					y+=0.12
			if i>0 and absf(y-last_y)>MAX_SLOPE*prospect.length/divisions+0.11:
				valid=false
				break
			if absf(left-right)>MAX_CROSS_SLOPE or y-left>0.40 or y-right>0.40:
				valid=false
				break
			points.append(Vector3(p.x,y,p.y))
			last_y=y
		if not valid:
			continue
		return {"side":side,"offset":across,"street":str(prospect.row[7]),"source":str(prospect.row[9]),
			"score":prospect.score,"length":prospect.length,"path":points,"strip":strip,"secondary":false,
			"exact_sidewalk":prospect.exact_sidewalk,"apron_road":prospect.apron_road}
	return {}


## These samples come from the emitted, walkable sidewalk ribbons' center
## lines, not road extents. They are owned by this tile and deterministic
## regardless of which neighboring blocks happen to be resident.
static func sidewalk_index(paths:Array)->Dictionary:
	var indexed:={}
	for path:PackedVector3Array in paths:
		for i in range(path.size()-1):
			var a:=Vector2(path[i].x,path[i].z)
			var b:=Vector2(path[i+1].x,path[i+1].z)
			if a.distance_squared_to(b)<0.0025:
				continue
			var r:=Rect2(a.min(b),(a-b).abs()).grow(2.8)
			var lo:=Vector2i((r.position/WALK_GRID).floor())
			var hi:=Vector2i((r.end/WALK_GRID).floor())
			var row:=[a,b,path[i].y,path[i+1].y]
			for x in range(lo.x,hi.x+1):
				for z in range(lo.y,hi.y+1):
					var bin:Array=indexed.get_or_add(Vector2i(x,z),[])
					bin.append(row)
	return indexed


static func cooked_sidewalk(expected:Vector2,heading:Vector2,indexed:Dictionary)->Vector3:
	var best:=2.8*2.8
	var result:=Vector3.INF
	for row:Array in indexed.get(Vector2i((expected/WALK_GRID).floor()),[]):
		var a:Vector2=row[0]
		var b:Vector2=row[1]
		if absf(a.direction_to(b).dot(heading))<0.76:
			continue
		var nearest:=Geometry2D.get_closest_point_to_segment(expected,a,b)
		var error:=nearest.distance_squared_to(expected)
		if error>=best:
			continue
		best=error
		var phase:=a.distance_to(nearest)/a.distance_to(b)
		result=Vector3(nearest.x,lerpf(row[2],row[3],phase),nearest.y)
	return result


## Industrial buildings without a sidewalk may address the near shoulder.
## The endpoint is outside the emitted asphalt, never on a traffic lane.
## The adjacent actual deck point is retained for an independent QA ray.
static func roadside_apron(start:Vector2,cooked:Array)->Dictionary:
	var best:=24.0**2
	var answer:={}
	for i in range(1,cooked.size()):
		var a:=Sections.for_strip(cooked[i-1],cooked[i])
		var b:=Sections.for_strip(cooked[i],cooked[i-1])
		for side:StringName in [&"left",&"right"]:
			var first:Vector3=a[side]
			var last:Vector3=b[side]
			var p:=Vector2(first.x,first.z)
			var q:=Vector2(last.x,last.z)
			if p.distance_squared_to(q)<0.001:
				continue
			var hit:=Geometry2D.get_closest_point_to_segment(start,p,q)
			var param:=p.distance_to(hit)/p.distance_to(q)
			var center:Vector3=Vector3(a.mid).lerp(b.mid,param)
			var direction:=Vector2(center.x,center.z).direction_to(hit)
			# The opposite edge is never an entry. This rules out crossing lanes
			# even if the far edge happens to be nearer on a parallel curve.
			if direction.dot(hit.direction_to(start))<0.65:
				continue
			var distance:=start.distance_squared_to(hit)
			if distance>=best:
				continue
			best=distance
			var deck:=first.lerp(last,param)-Vector3(direction.x,0,direction.y)*0.22
			answer={"apron":hit+direction*0.56,"road":deck}
	return answer
