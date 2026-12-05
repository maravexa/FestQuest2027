## A footprint's address is derived from the actual road grid, not a random wall.
## One path recipe supplies the door, approach surface/collision and QA record.
extends RefCounted

const Sections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Speed := preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const Finish := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const BankClip := preload("res://ff27/scripts/roads/rochester_footway_bank_clip.gd")
const TILE := 256.0
const WALK_GRID := 8.0
const WALK_HALF := 0.78
const MAX_APPROACH := 23.0
const MAX_HOME_APPROACH := 37.0
const MAX_SLOPE := 0.20 # game walkability, not a claim of accessible design compliance
const HOME_WALK_FILL := 0.70
const DRIVE_FILL := 0.65
const DRIVE_GRADE := 0.24
const DRIVE_HALF := 1.44
static var _diagnostic_counts:Dictionary={}
static var _diagnostic_enabled:=OS.get_environment("FQ_RESIDENTIAL_DIAGNOSTICS")=="1"


static func diagnostic(reason:String)->void:
	if _diagnostic_enabled:
		_diagnostic_counts[reason]=int(_diagnostic_counts.get(reason,0))+1


static func diagnostic_snapshot()->Dictionary:
	var totals:=_diagnostic_counts.duplicate()
	_diagnostic_counts.clear()
	return totals
const HOME := [&"neighborhood_house",&"gothic_revival",&"victorian",&"tudor",&"rowhouse",&"porch_duplex"]


## The staged bank may be a different mesh from the cooked bare terrain.
## Weld verified residential approaches into that mesh with the same
## XY/level-aware mask used for roadway/footway grading, and update render
## and collision together before the tile can be entered.
static func fit_staged_banks(root:Node3D)->void:
	var bank:=root.get_node_or_null("RochesterGradeJoin") as MeshInstance3D
	var body:=root.get_node_or_null("RochesterGradeTransition") as StaticBody3D
	if not is_instance_valid(bank) or not is_instance_valid(body) or body.get_child_count()==0:
		return
	var shape_owner:=body.get_child(0) as CollisionShape3D
	if shape_owner==null:
		return
	var keepouts:Array[Dictionary]=[]
	for plan_:Dictionary in root.get_meta(&"rochester_building_plans",[]):
		if plan_.base_family!=&"house":
			continue
		for link:Dictionary in plan_.entries:
			for route:Dictionary in [link,link.get("driveway",{})]:
				if route.is_empty():
					continue
				var shape:=BankClip.mask(route.strip)
				var path:PackedVector3Array=route.path
				var low:=INF
				var high:=-INF
				for p:Vector3 in path:
					low=minf(low,p.y)
					high=maxf(high,p.y)
				shape.floor=low
				shape.ceiling=high
				keepouts.append(shape)
	if keepouts.is_empty():
		return
	var original:=bank.mesh as ArrayMesh
	var fitted:=BankClip.clear_compiled_pavement(original,root.position,keepouts)
	if fitted==original or fitted==null or fitted.get_surface_count()==0:
		return
	var physics:=fitted.create_trimesh_shape()
	physics.backface_collision=false
	bank.mesh=fitted
	shape_owner.shape=physics


## A staged tile cannot carve an unrelated neighbor's road shoulder. Keep
## generated frontage within the owned pavement/terrain tile; very close to
## an edge the normal road bank may be owned by the other tile.
static func frontage_tile_safe(strip:PackedVector2Array,origin:Vector2)->bool:
	var tile_band:=Rect2(origin+Vector2.ONE*6.0,Vector2.ONE*(TILE-12.0))
	for point:Vector2 in strip:
		if not tile_band.has_point(point):
			return false
	return true


static func plan(center:Vector2,dims:Vector3,yaw:float,floor_y:float,seed:int,family:StringName,
		roads:Dictionary,ground:Callable,blocked:Callable,sidewalk:Callable=Callable(),roadside:Callable=Callable(),source_cache:Array=[])->Array:
	var source:=source_cache
	if source.is_empty():
		source=[]
		var tile:=Vector2i((center/TILE).floor())
		for x in range(tile.x-1,tile.x+2):
			for z in range(tile.y-1,tile.y+2):
				source.append_array(roads.get("%d,%d"%[x,z],[]))
	var home:=family in HOME
	var corridor_guard:=blocked
	if home and sidewalk.is_valid():
		var owner_origin:=(center/TILE).floor()*TILE
		corridor_guard=func(poly:PackedVector2Array,owner:Vector2,row:Array)->bool:
			return not frontage_tile_safe(poly,owner_origin) or (blocked.is_valid() and bool(blocked.call(poly,owner,row)))
	var rows:Array=[]
	var reach:=(MAX_HOME_APPROACH if home else MAX_APPROACH)+maxf(dims.x,dims.z)*0.5
	for row:Array in source:
		var a:=Vector2(row[0],row[1])
		var b:=Vector2(row[2],row[3])
		if a.distance_squared_to(b)>4.0 and center.distance_squared_to(Geometry2D.get_closest_point_to_segment(center,a,b))<(reach+float(row[6]))**2 \
				and not row[7].is_empty() and (Finish.eligible_walk(row) or (home and residential_road(row))):
			rows.append(row)
	if rows.is_empty():
		if home: diagnostic("home.no_road")
		return []
	var good:Array=[]
	var allowed_apron:=roadside if family==&"big_box" or family in HOME else Callable()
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
			var link:=_find_side(center,dims,yaw,side,across,floor_y,rows,ground,corridor_guard,sidewalk,allowed_apron,home)
			if not link.is_empty():
				doors.append(link)
		if not doors.is_empty():
			doors.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a["score"]<b["score"])
			good.append(doors)
	if good.is_empty():
		if home: diagnostic("home.no_path")
		return []
	good.sort_custom(func(a:Array,b:Array)->bool:return a[0]["score"]<b[0]["score"])
	var front:Array=good[0].duplicate()
	# Prefer street parking on narrow or joined lots. A wider property gets
	# a driveway only if the full vehicle-width strip can clear its neighbours.
	if family in HOME and family not in [&"rowhouse",&"porch_duplex"] and posmod(seed,100)<44:
		var drive:=_driveway(center,dims,yaw,front[0],seed,ground,corridor_guard,sidewalk,roadside)
		if not drive.is_empty():
			front[0].driveway=drive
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
		rows:Array,ground:Callable,blocked:Callable,sidewalk:Callable,roadside:Callable,home:=false)->Dictionary:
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
		var apron_y:=INF
		if sidewalk.is_valid():
			var anchor:Vector3=sidewalk.call(verge,a.direction_to(b))
			if anchor.is_finite():
				verge=Vector2(anchor.x,anchor.z)
				exact_y=anchor.y+0.018
				exact_edge=true
			elif roadside.is_valid() and (not home or residential_road(row)):
				var apron: Dictionary=roadside.call(start,row)
				if apron.is_empty():
					continue
				verge=apron.apron
				apron_road=apron.road
				apron_y=float(apron.get("apron_y",apron_road.y))
			else:
				continue
		var length:=start.distance_to(verge)
		if length<(0.62 if apron_road.is_finite() else 0.82) or length>(MAX_HOME_APPROACH if home else MAX_APPROACH):
			continue
		candidates.append({"row":row,"point":verge,"score":length+(1.0-alignment)*8.0,
			"length":length,"end_y":exact_y,"exact_sidewalk":exact_edge,"apron_road":apron_road,"apron_y":apron_y})
	candidates.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.score<b.score)
	for prospect:Dictionary in candidates.slice(0,4):
		var end:Vector2=prospect.point
		var step:=start.direction_to(end).orthogonal()*WALK_HALF
		# Reserve the whole walk, not just one centerline. This also keeps a
		# second exit out of adjacent authored lots and opposed driveways.
		var strip:=PackedVector2Array([start+step,start-step,end-step,end+step])
		if blocked.is_valid() and bool(blocked.call(strip,center,prospect.row)):
			if home: diagnostic("walk.footprint_or_road_overlap")
			continue
		var divisions:=maxi(2,ceili(prospect.length/0.65))
		var centers:=PackedVector2Array()
		var banks:=PackedVector2Array()
		for i in range(divisions+1):
			centers.append(start.lerp(end,float(i)/divisions))
			banks.append(step)
		var end_y:float=prospect.end_y if prospect.exact_sidewalk else (prospect.apron_y if Vector3(prospect.apron_road).is_finite() else float(ground.call(end))+0.155)
		var points:=_grade_ribbon(centers,banks,ground,floor_y,end_y,HOME_WALK_FILL if home else 0.39,MAX_SLOPE)
		if points.is_empty():
			if home: diagnostic("walk.no_safe_grade")
			continue
		return {"side":side,"offset":across,"street":str(prospect.row[7]),"source":str(prospect.row[9]),
			"score":prospect.score,"length":prospect.length,"path":points,"banks":banks,"strip":strip,"secondary":false,
			"exact_sidewalk":prospect.exact_sidewalk,"apron_road":prospect.apron_road,"access_row":prospect.row}
	return {}


static func residential_road(row:Array)->bool:
	if row.size()<10 or str(row[7]) in ["","Walkway","El Camino Trail","Parking Lot"]:
		return false
	return Speed.road_class(row)=="local" and absf(float(row[4]))<0.11 and absf(float(row[5]))<0.11 \
		and float(row[6])>=3.8 and float(row[6])<=7.4


static func _driveway(center:Vector2,dims:Vector3,yaw:float,door:Dictionary,seed:int,
		ground:Callable,blocked:Callable,sidewalk:Callable,roadside:Callable)->Dictionary:
	if not roadside.is_valid() or not residential_road(door.access_row):
		diagnostic("drive.unsuitable_road")
		return {}
	var row:Array=door.access_row
	var a:=Vector2(row[0],row[1])
	var b:=Vector2(row[2],row[3])
	var approach:PackedVector3Array=door.path
	var threshold:=Vector2(approach[0].x,approach[0].z)
	var right:=Vector2.RIGHT.rotated(-yaw-int(door.side)*PI*0.5)
	var w:=dims.x if int(door.side)%2==0 else dims.z
	var first:=1.0 if posmod(seed,2)==0 else -1.0
	for sign_:float in [first,-first]:
		var shift:=sign_*(w*0.5+DRIVE_HALF+0.38-float(door.offset)*sign_)
		var start:=threshold+right*shift
		var exact:Dictionary=roadside.call(start,row)
		if exact.is_empty():
			diagnostic("drive.no_emitted_edge")
			continue
		if not bool(exact.get("driveway_clear",true)):
			diagnostic("drive.edge_reserved")
			continue
		var edge:Vector3=exact.edge
		var outward:Vector2=exact.outward
		var tangent:Vector2=exact.get("tangent",outward.orthogonal())
		# The road cooker trims the real intersection, not every GIS
		# fragment end. Reject corners rather than treating all split lines
		# as junctions. At the mouth both corners follow the cooked edge.
		var edge_p:=Vector2(edge.x,edge.z)
		var finish:=edge_p+outward*0.23
		var length:=start.distance_to(finish)
		if length<3.7 or length>29.0 or finish.direction_to(start).dot(outward)<0.87:
			diagnostic("drive.depth_or_angle")
			continue
		var approach_cross:=start.direction_to(finish).orthogonal()
		if tangent.dot(approach_cross)<0:
			tangent=-tangent
		var end_cross:=tangent*DRIVE_HALF
		var begin_cross:=approach_cross*DRIVE_HALF
		var envelope:=PackedVector2Array([start+begin_cross,start-begin_cross,finish-end_cross,finish+end_cross])
		if not Geometry2D.intersect_polygons(envelope,door.strip).is_empty():
			diagnostic("drive.crosses_own_walk")
			continue
		if blocked.is_valid() and bool(blocked.call(envelope,Vector2.INF,row)):
			diagnostic("drive.footprint_or_road_overlap")
			continue
		var walk_point:Vector3=sidewalk.call(finish+outward*1.27,a.direction_to(b)) if sidewalk.is_valid() else Vector3.INF
		var centers:=PackedVector2Array()
		var banks:=PackedVector2Array()
		var n:=ceili(length/0.56)
		var minimum:=PackedFloat32Array()
		for i in range(n+1):
			var along:=float(i)/n
			var at:=start.lerp(finish,along)
			var across:=approach_cross.lerp(tangent,smoothstep(0.60,1.0,along)).normalized()*DRIVE_HALF
			centers.append(at)
			banks.append(across)
			var end_m:=at.distance_to(finish)
			var sidewalk_y:= -INF
			if end_m<2.7 and walk_point.is_finite():
				var walk_m:=Vector2(walk_point.x,walk_point.z).distance_to(finish)
				if absf(end_m-walk_m)<0.78:
					sidewalk_y=walk_point.y+0.014
			minimum.append(sidewalk_y)
		var path:=_grade_ribbon(centers,banks,ground,INF,edge.y+0.035,DRIVE_FILL,DRIVE_GRADE,minimum)
		if path.is_empty():
			diagnostic("drive.grade")
			continue
		diagnostic("drive.fitted")
		return {"path":path,"half":DRIVE_HALF,"strip":envelope,"road_edge":edge,"road_probe":exact.road,"banks":banks}
	return {}


static func driveway_parking_clear(edge:Vector3,outward:Vector2,slots:Array)->bool:
	var start:=Vector2(edge.x,edge.z)+outward*0.42
	var end:=Vector2(edge.x,edge.z)-outward*2.00
	for slot:Dictionary in slots:
		var p3:Vector3=slot.position
		var p:=Vector2(p3.x,p3.z)
		if p.distance_squared_to(start)>7.0**2 or absf(p3.y-edge.y)>0.6:
			continue
		var along:=Vector2.UP.rotated(-float(slot.yaw))*2.35
		var closest:=Geometry2D.get_closest_points_between_segments(start,end,p-along,p+along)
		if closest[0].distance_squared_to(closest[1])<(DRIVE_HALF+0.95)**2:
			return false
	return true


## The smallest longitudinal profile that stays above all three live
## ground samples and can actually meet both fixed endpoints. Propagate the
## grade limit in both directions; a dip never forces the ribbon to dip
## sharply against the tread. Higher gaps require site grading and are refused.
static func _grade_ribbon(points:PackedVector2Array,banks:PackedVector2Array,ground:Callable,
		start_y:float,end_y:float,fill:float,grade:float,fixed_min:PackedFloat32Array=PackedFloat32Array())->PackedVector3Array:
	var count:=points.size()
	var elevations:=PackedFloat64Array()
	var ceiling:=PackedFloat64Array()
	for i in count:
		var p:=points[i]
		var middle:=float(ground.call(p))
		var left:=float(ground.call(p+banks[i]))
		var right:=float(ground.call(p-banks[i]))
		if not is_finite(middle) or not is_finite(left) or not is_finite(right):
			return PackedVector3Array()
		var natural:=maxf(middle,maxf(left,right))+0.025
		if fixed_min.size()==count:
			natural=maxf(natural,fixed_min[i])
		var bottom:=minf(middle,minf(left,right))
		var threshold:=start_y if i==0 else (end_y if i==count-1 else INF)
		if is_finite(threshold):
			# Existing sidewalk/floor/curb owns the maximum step at the join.
			if threshold<natural-0.125 or threshold>bottom+fill:
				return PackedVector3Array()
			elevations.append(threshold)
			ceiling.append(threshold+0.0002)
		else:
			elevations.append(natural)
			ceiling.append(bottom+fill)
	for i in range(1,count):
		elevations[i]=maxf(elevations[i],elevations[i-1]-points[i-1].distance_to(points[i])*grade)
	for i in range(count-2,-1,-1):
		elevations[i]=maxf(elevations[i],elevations[i+1]-points[i].distance_to(points[i+1])*grade)
	var fitted:=PackedVector3Array()
	for i in count:
		if elevations[i]>ceiling[i]:
			return PackedVector3Array()
		fitted.append(Vector3(points[i].x,elevations[i],points[i].y))
	return fitted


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
			answer={"apron":hit+direction*0.56,"road":deck,"edge":first.lerp(last,param),"outward":direction,"tangent":p.direction_to(q),"apron_y":first.lerp(last,param).y+0.018}
	return answer
