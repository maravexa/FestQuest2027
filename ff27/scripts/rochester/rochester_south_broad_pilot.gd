## Reads the versioned corridor cooked from exact grade-aware GIS ports. Deck
## curves share the imported road consumers and do not create an alternate map.
extends RefCounted

const DATA := "res://ff27/data/rochester/rochester-south-broad-pilot.json"
const GIS_PATH := "res://ff27/data/rochester/rochester.gis.gz"
const STONE_SHADER := preload("res://ff27/scripts/rochester/rochester_aqueduct_stone.gdshader")
const GRAIN := preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const CELL := 16.0
const BROAD := "S-31"
const SOUTH := "South Avenue"
const FREEWAY := "I-490"
const ONRAMP := "South Avenue to Interstate 490 Eastbound"
const MONROE_RAMP := "Monroe Avenue to Interstate 490 Westbound"
const NAMES := [BROAD,SOUTH,FREEWAY,ONRAMP,MONROE_RAMP]
const XY_MATCH_M := 1.1
const GRADE_TOLERANCE := 0.11
const ARCH_STEPS := 12
const ARCH_BAND_M := 0.48
const ARCH_CAP_MARGIN_M := 0.06 # In addition to the 0.06 m structural offset.
const ARCH_PIER_SEAT_M := 0.23
const BROAD_BANK_TIES := [Vector2(195.60,-186.72),Vector2(364.61,-193.46)]
const STONE_WALL := Color(0.48,0.40,0.30)
const STONE_BAND := Color(0.63,0.56,0.45)
const STONE_CAP := Color(0.53,0.47,0.38)
const STONE_UNDER := Color(0.27,0.23,0.19)

var manifest: Dictionary = {}
var _buckets: Dictionary = {}
var _profiles: Dictionary = {}
var _span_segments: Dictionary = {}
var _stone: ShaderMaterial
var _concrete: StandardMaterial3D
var _pier: ShaderMaterial


func prepare(imported: Callable) -> void:
	manifest.clear()
	_buckets.clear()
	_profiles.clear()
	_span_segments.clear()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if not data is Dictionary or data.get("format")!=1 or data.get("geometry_epoch")!=1 \
			or data.get("id")!="south-broad-v1" or data.get("base_sha256")!=FileAccess.get_sha256(GIS_PATH):
		return # An unknown base never receives a geometry overlay.
	manifest=data
	for path: Dictionary in data.paths:
		var rail:=PackedVector2Array()
		for knot: Array in path.knots:
			var height := float(imported.call(Vector2(knot[1],knot[2]),knot[3],path.route)) if knot[4]==null else float(knot[4])
			rail.append(Vector2(knot[0],height))
		_profiles[path.id]=rail
		var buckets: Dictionary = _buckets.get_or_add(path.route,{})
		for segment: Array in path.segments:
			var a:=Vector2(segment[0],segment[1])
			var b:=Vector2(segment[2],segment[3])
			var key:=_span_key(a,b,segment[4],segment[5],path.route)
			_span_segments[key]=path.id
			_span_segments[_span_key(b,a,segment[5],segment[4],path.route)]=path.id
			var lo:=_cell(a.min(b)-Vector2.ONE*XY_MATCH_M)
			var hi:=_cell(a.max(b)+Vector2.ONE*XY_MATCH_M)
			var item:=[a,b,float(segment[4]),float(segment[5]),float(segment[8]),float(segment[9]),rail,path.id]
			for x in range(lo.x,hi.x+1):
				for z in range(lo.y,hi.y+1):
					buckets.get_or_add(Vector2i(x,z),[]).append(item)


func height_at(p:Vector2,grade:float,route:String)->float:
	if manifest.is_empty() or not _buckets.has(route) or not _within(p):
		return INF
	var candidates: Dictionary=_buckets[route]
	var best:=XY_MATCH_M*XY_MATCH_M
	var y:=INF
	for item: Array in candidates.get(_cell(p),[]):
		var a:Vector2=item[0]
		var b:Vector2=item[1]
		var d:=b-a
		var raw_t:float=(p-a).dot(d)/d.length_squared()
		# Do not change the unchanged short continuation after an endpoint.
		if raw_t<(-0.18/d.length()) or raw_t>1.0+0.18/d.length():
			continue
		var t:=clampf(raw_t,0.0,1.0)
		var error:=p.distance_squared_to(a.lerp(b,t))
		if error<best and absf(float(grade)-lerpf(item[2],item[3],t))<GRADE_TOLERANCE:
			best=error
			y=_interpolate(item[6],lerpf(item[4],item[5],t))
	return y


func matches_segment(a:Vector2,b:Vector2,route:String,ga:float=INF,gb:float=INF)->bool:
	if manifest.is_empty() or not _buckets.has(route) or not _within((a+b)*0.5):
		return false
	if is_finite(ga) and is_finite(gb):
		return _span_segments.has(_span_key(a,b,ga,gb,route))
	return is_finite(height_at((a+b)*0.5,0.0,route)) or is_finite(height_at((a+b)*0.5,1.0,route))


# Grade-aware structure selection uses the exact baked segment, plus the span's
# geometric extent. Same-name divided carriageways remain isolated.
func structural_at(p:Vector2,row:Array)->bool:
	if manifest.is_empty() or not _buckets.has(row[7]) or not _within(p):
		return false
	var a:=Vector2(row[0],row[1])
	var b:=Vector2(row[2],row[3])
	var path_id: String=_span_segments.get(_span_key(a,b,row[4],row[5],row[7]),"")
	if path_id.is_empty():
		return false
	for s:Dictionary in manifest.structures:
		if s.path!=path_id:
			continue
		var start:=Vector2(s.from[0],s.from[1])
		var end:=Vector2(s.to[0],s.to[1])
		var d:=end-start
		var t:float=(p-start).dot(d)/d.length_squared()
		if t>=0.0 and t<=1.0 and p.distance_to(start+d*t)<float(s.half_width_m)+2.2:
			return true
	return false


func mount_structures(owner:Node3D,tile:Vector2i,terrain_at:Callable,roads:Dictionary)->void:
	if manifest.is_empty():
		return
	mount_arches(owner,tile)
	_mount_masonry_approaches(owner,tile,terrain_at)
	_mount_masonry_endwalls(owner,tile,terrain_at)
	var origin:=Vector3(tile.x*256.0,0.0,tile.y*256.0)
	# One abutment group per occupied cell; four outer wings if they fit.
	# Never close the whole transverse opening or assume an underpass is empty.
	for data: Dictionary in manifest.structures:
		if data.kind!="plate_girder":
			continue
		var a:=Vector2(data.from[0],data.from[1])
		var b:=Vector2(data.to[0],data.to[1])
		var along:=a.direction_to(b)
		var across:=Vector2(-along.y,along.x)
		for index in 2:
			var end:=a if index==0 else b
			var away:=along*(-1.0 if index==0 else 1.0)
			var end_tile:=Vector2i(floori(end.x/256.0),floori(end.y/256.0))
			if end_tile!=tile:
				continue
			var y:=_path_height(data.path,end)-0.25
			var body:=StaticBody3D.new()
			body.name="RochesterAbutment_"+str(data.id)+"_"+str(index)
			body.add_to_group("rochester_structure_support")
			for side:float in [-1.0,1.0]:
				var pos:=end+across*side*(float(data.half_width_m)+0.38)
				var toe:=pos+away*4.5+across*side*1.15
				# Sample both ends of the footing and the wing. A support is
				# omitted instead of overlapping any lower drivable envelope.
				if not _wing_clear(pos,tile,roads) or not _wing_clear(pos+along*1.05,tile,roads) \
						or not _wing_clear(pos-along*1.05,tile,roads):
					continue
				var ground:=float(terrain_at.call(pos))
				_add_concrete_support(body,pos,along,y,ground,origin)
				if _wing_clear(pos.lerp(toe,0.5),tile,roads) and _wing_clear(toe,tile,roads):
					_add_retaining_wing(body,pos,toe,side*across,y,terrain_at,origin)
			if body.get_child_count()>0:
				owner.add_child(body)
			else:
				body.free()


func _mount_masonry_endwalls(owner:Node3D,tile:Vector2i,terrain_at:Callable)->void:
	var data:Dictionary=manifest.structures[0]
	var a:=Vector2(data.from[0],data.from[1])
	var b:=Vector2(data.to[0],data.to[1])
	var along:=a.direction_to(b)
	var across:=Vector2(-along.y,along.x)
	var origin:=Vector3(tile.x*256.0,0.0,tile.y*256.0)
	var width:=float(data.half_width_m)
	for i in 2:
		var p:=a if i==0 else b
		if tile!=Vector2i(floori(p.x/256.0),floori(p.y/256.0)):
			continue
		# A physical headwall closes each end of the masonry shell below
		# asphalt, leaving all seven river openings and the roadway intact.
		var bottom:=INF
		for lateral_offset:float in [-width,0.0,width]:
			for station_offset:float in [-1.5,0.0,1.5]:
				bottom=minf(bottom,float(terrain_at.call(p+across*lateral_offset+along*station_offset)))
		bottom-=0.45
		var top:=_broad_soffit(p)-0.06
		if top-bottom<0.55:
			continue
		var body:=StaticBody3D.new()
		body.name="RochesterPilotMasonryHeadwall"+("West" if i==0 else "East")
		body.add_to_group("rochester_structure_support")
		owner.add_child(body)
		var mesh:=BoxMesh.new()
		mesh.size=Vector3(3.1,top-bottom,width*2.0)
		mesh.material=_pier_material()
		var visual:=MeshInstance3D.new()
		visual.mesh=mesh
		visual.position=_point(p,(top+bottom)*0.5)-origin
		visual.rotation.y=-along.angle()
		body.add_child(visual)
		var collision:=CollisionShape3D.new()
		var shape:=BoxShape3D.new()
		shape.size=mesh.size
		collision.shape=shape
		collision.transform=visual.transform
		body.add_child(collision)


func _path_height(path_id:String,p:Vector2)->float:
	var best:=INF
	var y:=0.0
	for path: Dictionary in manifest.paths:
		if path.id!=path_id:
			continue
		for segment: Array in path.segments:
			var a:=Vector2(segment[0],segment[1])
			var b:=Vector2(segment[2],segment[3])
			var vector:=b-a
			var t:=clampf((p-a).dot(vector)/vector.length_squared(),0.0,1.0)
			var error:=p.distance_squared_to(a.lerp(b,t))
			if error<best:
				best=error
				y=_interpolate(_profiles[path_id],lerpf(segment[8],segment[9],t))
	return y


static func _wing_clear(p:Vector2,tile:Vector2i,roads:Dictionary)->bool:
	for x in range(-1,2):
		for z in range(-1,2):
			for row: Array in roads.get("%d,%d"%[tile.x+x,tile.y+z],[]):
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				var closest:=Geometry2D.get_closest_point_to_segment(p,a,b)
				if closest.distance_squared_to(p)<pow(float(row[6])+0.7,2.0):
					return false
	return true


func _add_concrete_support(body:StaticBody3D,p:Vector2,along:Vector2,top:float,ground:float,origin:Vector3)->void:
	if top-ground<0.45:
		return
	if _concrete==null:
		_concrete=StandardMaterial3D.new()
		_concrete.albedo_color=Color(0.51,0.48,0.42)
		_concrete.roughness=0.95
	var box:=BoxMesh.new()
	box.size=Vector3(2.1,top-ground+0.18,1.1)
	box.material=_concrete
	var visual:=MeshInstance3D.new()
	visual.name="GroundedWing"
	visual.mesh=box
	visual.position=_point(p,(top+ground-0.18)*0.5)-origin
	visual.rotation.y=-along.angle()
	body.add_child(visual)
	var shape:=BoxShape3D.new()
	shape.size=box.size
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	collider.transform=visual.transform
	body.add_child(collider)


func _add_retaining_wing(body:StaticBody3D,from:Vector2,to:Vector2,face:Vector2,top:float,ground:Callable,origin:Vector3)->void:
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var near_y:=float(ground.call(from))
	var far_y:=float(ground.call(to))
	if top-near_y<0.45:
		return
	var a:=_point(from,near_y-0.12)-origin
	var b:=_point(to,far_y-0.12)-origin
	var c:=_point(to,far_y+0.14)-origin
	var d:=_point(from,top)-origin
	_quad(surface,a,b,c,d,Vector3(face.x,0,face.y),Color(0.51,0.48,0.42))
	var visual:=MeshInstance3D.new()
	visual.name="TaperedRetainingWing"
	visual.mesh=surface.commit()
	visual.material_override=_concrete
	body.add_child(visual)


func mount_arches(owner:Node3D,tile:Vector2i)->void:
	if manifest.is_empty() or tile!=Vector2i(1,-1):
		return
	var data: Dictionary=manifest.structures[0]
	var origin:=Vector3(tile.x*256.0,0.0,tile.y*256.0)
	var start:=Vector2(data.from[0],data.from[1])
	var finish:=Vector2(data.to[0],data.to[1])
	var direction:=start.direction_to(finish)
	var lateral:=Vector2(-direction.y,direction.x)
	var length:=start.distance_to(finish)
	var count:=int(data.arches)
	var width:=float(data.half_width_m)
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along3:=Vector3(direction.x,0.0,direction.y)
	var outer:=Vector3(lateral.x,0.0,lateral.y)
	var sections: Array[PackedVector3Array]=[]
	for i in range(count*ARCH_STEPS+1):
		var p:=start.lerp(finish,float(i)/(count*ARCH_STEPS))
		var bottom:=_arch_ceiling(float(i%ARCH_STEPS)/ARCH_STEPS)
		sections.append(_arch_section(p,lateral,width,bottom,origin))
	for i in range(sections.size()-1):
		var a:=sections[i]
		var b:=sections[i+1]
		# Cross-section order is clockwise when seen from the west bank:
		# underside, band split, roof, across roof, band split, underside.
		# Band faces share the stone edges; there is no floating trim layer.
		_quad(surface,a[0],b[0],b[1],a[1],-outer,STONE_BAND)
		_quad(surface,a[1],b[1],b[2],a[2],-outer,STONE_WALL)
		_quad(surface,a[2],b[2],b[3],a[3],Vector3.UP,STONE_CAP)
		_quad(surface,a[3],b[3],b[4],a[4],outer,STONE_WALL)
		_quad(surface,a[4],b[4],b[5],a[5],outer,STONE_BAND)
		_quad(surface,a[5],b[5],b[0],a[0],Vector3.DOWN,STONE_UNDER)
	_close_arch_end(surface,sections[0],-along3)
	_close_arch_end(surface,sections[-1],along3)
	var deck:=_finish_masonry_shell(owner,surface,"RochesterPilotErieAqueduct")
	deck.set_meta("span_count",count)
	deck.set_meta("structure_id",data.id)
	var solids:=StaticBody3D.new()
	solids.name="RochesterPilotMasonryPiers"
	solids.add_to_group("rochester_structure_support")
	owner.add_child(solids)
	for i in range(1,count):
		var base:=start+direction*(length*float(i)/count)
		var prior_collider_size:=Vector3(2.48,8.0,width*2.0)
		var prior_collider_pos:=_point(base,145.0)-origin
		var box:=BoxMesh.new()
		# The two first tessellated soffit slopes rise slightly above 149 m
		# at the outer ends of a block. Seat visible rock into that surface.
		box.size=prior_collider_size+Vector3.UP*ARCH_PIER_SEAT_M
		box.material=_pier_material()
		var mesh:=MeshInstance3D.new()
		mesh.mesh=box
		mesh.position=prior_collider_pos+Vector3.UP*(ARCH_PIER_SEAT_M*0.5)
		mesh.rotation.y=-direction.angle()
		solids.add_child(mesh)
		var pier:=BoxShape3D.new()
		pier.size=prior_collider_size
		var shape:=CollisionShape3D.new()
		shape.shape=pier
		shape.transform=Transform3D(mesh.basis,prior_collider_pos)
		solids.add_child(shape)


func _arch_section(p:Vector2,across:Vector2,width:float,bottom:float,offset:Vector3)->PackedVector3Array:
	var left:=p-across*width
	var right:=p+across*width
	var roof:=_broad_soffit(p)-ARCH_CAP_MARGIN_M
	return PackedVector3Array([
		_point(left,bottom)-offset,_point(left,bottom+ARCH_BAND_M)-offset,_point(left,roof)-offset,
		_point(right,roof)-offset,_point(right,bottom+ARCH_BAND_M)-offset,_point(right,bottom)-offset])


static func _close_arch_end(surface:SurfaceTool,section:PackedVector3Array,outward:Vector3)->void:
	# Preserve band vertices on the cross-face to avoid a T-junction.
	_quad(surface,section[0],section[1],section[4],section[5],outward,STONE_WALL)
	_quad(surface,section[1],section[2],section[3],section[4],outward,STONE_WALL)


func _mount_masonry_approaches(owner:Node3D,tile:Vector2i,terrain_at:Callable)->void:
	var s:Dictionary=manifest.structures[0]
	var a:=Vector2(s.from[0],s.from[1])
	var b:=Vector2(s.to[0],s.to[1])
	var along:=a.direction_to(b)
	var across:=Vector2(-along.y,along.x)
	var outer:=Vector3(across.x,0.0,across.y)
	var along3:=Vector3(along.x,0.0,along.y)
	var shift:=Vector3(tile.x*256.0,0.0,tile.y*256.0)
	for bank in 2:
		var portal:=a if bank==0 else b
		if tile!=Vector2i(floori(portal.x/256.0),floori(portal.y/256.0)):
			continue
		var tie:Vector2=BROAD_BANK_TIES[bank]
		var start:=tie if bank==0 else portal
		var finish:=portal if bank==0 else tie
		var n:=maxi(1,ceili(start.distance_to(finish)/1.75))
		var surface:=SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var first:=PackedVector3Array()
		var prev:=PackedVector3Array()
		for i in range(n+1):
			var t:=float(i)/n
			var center:=start.lerp(finish,t)
			var blend:=smoothstep(0.0,1.0,t if bank==0 else 1.0-t)
			var width:=lerpf(3.95,float(s.half_width_m),blend)
			var roof:=_broad_soffit(center)-ARCH_CAP_MARGIN_M
			var left:=center-across*width
			var right:=center+across*width
			# Footings track the rendered ground, but stay deep enough near the
			# road tie to keep all four sides closed under the surface.
			var floor_left:=minf(roof-0.45,float(terrain_at.call(left))-0.2)
			var floor_right:=minf(roof-0.45,float(terrain_at.call(right))-0.2)
			var next:=PackedVector3Array([_point(left,floor_left)-shift,_point(left,roof)-shift,
				_point(right,roof)-shift,_point(right,floor_right)-shift])
			if prev.is_empty():
				first=next
			else:
				_quad(surface,prev[0],next[0],next[1],prev[1],-outer,STONE_WALL)
				_quad(surface,prev[1],next[1],next[2],prev[2],Vector3.UP,STONE_CAP)
				_quad(surface,prev[2],next[2],next[3],prev[3],outer,STONE_WALL)
				_quad(surface,prev[3],next[3],next[0],prev[0],Vector3.DOWN,STONE_UNDER)
			prev=next
		_quad(surface,first[0],first[1],first[2],first[3],-along3,STONE_WALL)
		_quad(surface,prev[0],prev[1],prev[2],prev[3],along3,STONE_WALL)
		var shell:=_finish_masonry_shell(owner,surface,"RochesterAqueductApproach"+("West" if bank==0 else "East"))
		shell.set_meta("shore_approach",bank)


func _finish_masonry_shell(owner:Node3D,surface:SurfaceTool,label:String)->MeshInstance3D:
	surface.index()
	var deck:=MeshInstance3D.new()
	deck.name=label
	deck.mesh=surface.commit()
	if _stone==null:
		_stone=_stone_material(Vector3.ONE)
	deck.material_override=_stone
	owner.add_child(deck)
	return deck


func _broad_soffit(p:Vector2)->float:
	# Union behind the independently collidable asphalt, including its edge
	# shoulders; this decorative structural system never owns the roadway top.
	var best:=INF
	var y:=157.0
	var broad: Dictionary=manifest.paths[0]
	for segment: Array in broad.segments:
		var a:=Vector2(segment[0],segment[1])
		var b:=Vector2(segment[2],segment[3])
		var vector:=b-a
		var t:=clampf((p-a).dot(vector)/vector.length_squared(),0.0,1.0)
		var error:=p.distance_squared_to(a.lerp(b,t))
		if error<best:
			best=error
			y=_interpolate(_profiles[broad.id],lerpf(segment[8],segment[9],t))
	return y-0.06



static func _arch_ceiling(t:float)->float:
	if t<0.075 or t>0.925:
		return 149.0
	return 149.0+6.5*sin(PI*((t-0.075)/0.85))


func _pier_material()->ShaderMaterial:
	if _pier==null:
		_pier=_stone_material(Vector3(0.45,0.37,0.27))
	return _pier


static func _stone_material(tint:Vector3)->ShaderMaterial:
	var material:=ShaderMaterial.new()
	material.shader=STONE_SHADER
	material.set_shader_parameter("grain",GRAIN)
	material.set_shader_parameter("neutral_tint",tint)
	return material


static func _quad(tool:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,facing:Vector3,tint:Color)->void:
	var normal:=(b-a).cross(d-a).normalized()
	var verts: Array[Vector3]=[a,b,c,a,c,d]
	if normal.dot(facing)>0.0:
		normal=-normal
		verts=[a,c,b,a,d,c]
	tool.set_normal(-normal)
	tool.set_color(tint)
	for v in verts:
		tool.add_vertex(v)


static func _interpolate(knots:PackedVector2Array,s:float)->float:
	for j in range(1,knots.size()):
		var a:=knots[j-1]
		var b:=knots[j]
		if s>b.x and j<knots.size()-1:
			continue
		var d:=b.x-a.x
		var u:=clampf((s-a.x)/d,0.0,1.0)
		var current:=(b.y-a.y)/d
		var left:=0.0 if j==1 else _tangent(knots[j-2],a,b)
		var right:=0.0 if j==knots.size()-1 else _tangent(a,b,knots[j+1])
		if j==1 or j==knots.size()-1:
			left=current if j==1 else left
			right=current if j==knots.size()-1 else right
		return lerpf(a.y,b.y,u*u*(3.0-2.0*u))+d*u*(1.0-u)*((1.0-u)*left-u*right)
	return knots[-1].y


static func _tangent(a:Vector2,b:Vector2,c:Vector2)->float:
	var left:=(b.y-a.y)/(b.x-a.x)
	var right:=(c.y-b.y)/(c.x-b.x)
	if left*right<=0.0:
		return 0.0
	return 2.0*left*right/(left+right)


static func _point(p:Vector2,y:float)->Vector3:
	return Vector3(p.x,y,p.y)


static func _cell(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.y/CELL))


static func _within(p:Vector2)->bool:
	return p.x>-44.0 and p.x<675.0 and p.y> -210.0 and p.y<489.0


static func _span_key(a:Vector2,b:Vector2,ga:float,gb:float,route:String)->String:
	return "%s:%d,%d,%d:%d,%d,%d"%[route,roundi(a.x*100),roundi(a.y*100),roundi(ga*100),roundi(b.x*100),roundi(b.y*100),roundi(gb*100)]
