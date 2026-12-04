## Low-cost, fitted representations for surveyed courses. A build owns the
## approach/bearing geometry below the asphalt, never the roadway surface.
extends RefCounted

const TILE := 256.0
const VETERANS_HUB := Vector2(-491.0,-4431.6)
const VETERANS_AXIS := Vector2(0.8343,0.5514)
const VETERANS_WIDTH := 32.4
const VETERANS_LENGTH := 296.3
const VETERANS_OPENINGS := [
	Vector2(-119.9,-103.1),Vector2(-96.1,-79.1),Vector2(-72.3,-54.7),
	Vector2(-45.7,45.7),Vector2(54.7,72.3),Vector2(79.1,96.1),Vector2(103.1,119.9),
]
const VETERANS_SEATS := [-127.0,-99.6,-75.7,-50.2,50.2,75.7,99.6,127.0]
const SUPPORT_CLEARANCE_M := 5.25
const SOFFIT_OFFSET_M := 0.38
# The NBI inventories these as single-span stringer/girder bridges. Encoded
# centers follow the surveyed imported top tracks, not NBI GPS as snap points.
# source BIN, exact profile, upper road, center, heading, length, real width,
# modeled width (match existing roadway cross-section rather than overhang).
const GIRDER_DECKS := [
	["1022112","fairport_first_deck","I-490",Vector2(8468.68,4924.86),Vector2(-0.137,0.991),50.3,21.1,10.2],
	["1022111","fairport_second_deck","I-490",Vector2(8485.19,4937.66),Vector2(-0.142,0.990),50.3,17.4,10.2],
	["2211370","lake_boxart_rail","Lake Avenue",Vector2(-857.15,-8257.58),Vector2(0.074,-0.997),21.3,19.1,8.4],
]

var _stone: StandardMaterial3D
var _concrete: StandardMaterial3D


func mount_tile(owner: Node3D, tile: Vector2i, terrain: Callable, roads: Dictionary,
		sampled_deck: Callable, active: Dictionary) -> void:
	if active.has("veterans_east") and active.has("veterans_west") \
			and tile.x in [-3,-2] and tile.y in [-18,-17]:
		_mount_veterans(owner,tile,terrain,roads,sampled_deck)
	if tile!=Vector2i(33,19) and tile!=Vector2i(-4,-33):
		return
	for span: Array in GIRDER_DECKS:
		if active.has(span[1]) and _tile(Vector2(span[3]))==tile:
			_mount_girder(owner,tile,span,terrain,roads,sampled_deck)


func _mount_veterans(owner: Node3D, tile: Vector2i, terrain: Callable,
		roads: Dictionary, sampled_deck: Callable) -> void:
	var axis := VETERANS_AXIS.normalized()
	var cross_axis := Vector2(-axis.y,axis.x)
	var shift := Vector3(tile.x*TILE,0.0,tile.y*TILE)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sections := _stations()
	var blockers := _nearby_roads(VETERANS_HUB-Vector2(153.0,113.0),
		VETERANS_HUB+Vector2(153.0,113.0),roads,"S-104")
	var count := 0
	var previous := PackedVector3Array()
	var previous_i := -1
	for i in range(sections.size()-1):
		var s0:=float(sections[i])
		var s1:=float(sections[i+1])
		var p0 := VETERANS_HUB+axis*s0
		var p1 := VETERANS_HUB+axis*s1
		if _tile(p0.lerp(p1,0.5))!=tile:
			continue
		var a := previous if i==previous_i else _vault_section(p0,cross_axis,s0,slot_for(s0),sampled_deck,terrain,blockers,shift)
		var b := _vault_section(p1,cross_axis,s1,slot_for(s1),sampled_deck,terrain,blockers,shift)
		previous=b
		previous_i=i+1
		if a.is_empty() or b.is_empty():
			continue
		var face := Vector3(cross_axis.x,0,cross_axis.y)
		_quad(surface,a[0],b[0],b[1],a[1],-face)
		_quad(surface,a[1],b[1],b[2],a[2],Vector3.UP)
		_quad(surface,a[2],b[2],b[3],a[3],face)
		_quad(surface,a[3],b[3],b[0],a[0],Vector3.DOWN)
		count+=1
	if count==0:
		return
	var arch := StaticBody3D.new()
	arch.name="VeteransMemorialArch"
	arch.add_to_group("rochester_structure_support")
	arch.set_meta("nbi","1014830")
	arch.set_meta("span_count",VETERANS_OPENINGS.size())
	arch.set_meta("width_m",VETERANS_WIDTH)
	arch.set_meta("modeled_openings",true)
	owner.add_child(arch)
	var shell := MeshInstance3D.new()
	surface.index()
	shell.mesh=surface.commit()
	shell.material_override=_material(true)
	arch.add_child(shell)
	var shape := CollisionShape3D.new()
	shape.shape=shell.mesh.create_trimesh_shape()
	arch.add_child(shape)

	# Represent footing masses at the foot of the historic vaults. A seat is
	# lowered into terrain; if any lower road could cross, omit that mass.
	for station: float in VETERANS_SEATS:
		var p := VETERANS_HUB+axis*station
		if _tile(p)!=tile:
			continue
		var floor := minf(float(terrain.call(p-cross_axis*13.0)),
			minf(float(terrain.call(p)),float(terrain.call(p+cross_axis*13.0))))-0.6
		var sill := minf(float(sampled_deck.call("veterans_east",p)),
			float(sampled_deck.call("veterans_west",p)))-43.6
		if sill-floor<0.35 or not is_finite(sill):
			continue
		if _lower_road_y(p-cross_axis*13.0,p+cross_axis*13.0,4.2,sill+SUPPORT_CLEARANCE_M,
				blockers,sampled_deck,terrain)>-INF:
			continue
		_box(arch,"GroundedVaultSeat",p,axis,6.9,27.8,floor,sill+0.7,shift,true)


static func slot_for(s: float) -> int:
	for i in range(VETERANS_OPENINGS.size()):
		if s>=VETERANS_OPENINGS[i].x and s<=VETERANS_OPENINGS[i].y:
			return i
	return -1


static func _stations() -> Array[float]:
	var samples: Array[float] = [-VETERANS_LENGTH*0.5,VETERANS_LENGTH*0.5]
	for opening: Vector2 in VETERANS_OPENINGS:
		var steps := ceili((opening.y-opening.x)/1.95)
		for i in range(steps+1):
			samples.append(lerpf(opening.x,opening.y,float(i)/steps))
	# Tessellate short connections, incorporating exact opening endpoints.
	samples.sort()
	var out: Array[float] = [samples[0]]
	for i in range(1,samples.size()):
		var n := maxi(1,ceili((samples[i]-samples[i-1])/1.95))
		for j in range(1,n+1):
			out.append(lerpf(samples[i-1],samples[i],float(j)/n))
	return out


func _vault_section(p: Vector2, axis: Vector2, station: float, slot: int,
		deck: Callable, ground: Callable, blockers: Array, shift: Vector3) -> PackedVector3Array:
	var left := p-axis*VETERANS_WIDTH*0.5
	var right := p+axis*VETERANS_WIDTH*0.5
	var left_y := float(deck.call("veterans_east",p))-SOFFIT_OFFSET_M
	var right_y := float(deck.call("veterans_west",p))-SOFFIT_OFFSET_M
	if not is_finite(left_y) or not is_finite(right_y):
		return PackedVector3Array()
	var top:=minf(left_y,right_y)
	# The 91.4 m central opening is the recorded navigation slot. The
	# approximate underside at its crown matches the 45.7 m NBI clearance
	# over the locally sampled river surface (75.3 m). Side vaults step down
	# toward the true banks, with an anchored granite-faced spandrel between.
	var floor := minf(float(ground.call(p)),minf(float(ground.call(left)),float(ground.call(right))))-0.55
	var lo := top-44.0
	if slot>=0:
		var opening: Vector2=VETERANS_OPENINGS[slot]
		var u:=(station-opening.x)*2.0/(opening.y-opening.x)-1.0
		var rise:=sqrt(maxf(0.0,1.0-u*u))
		if slot==3:
			lo=lerpf(top-44.0,121.0,rise)
		else:
			var towards_banks:=absf((opening.x+opening.y)*0.5)
			lo=lerpf(top-44.0,top-4.0+0.011*towards_banks,rise)
	else:
		if absf(station)>120.0:
			# Keep the abutment toe touching the rendered bank at both ends.
			lo=floor
	var lower_y := _lower_road_y(left,right,1.55,top,blockers,deck,ground)
	if lower_y>-INF:
		var clear_y := lower_y+SUPPORT_CLEARANCE_M
		if clear_y>top-0.38:
			return PackedVector3Array()
		lo=maxf(lo,clear_y)
	lo=minf(lo,top-0.25)
	return PackedVector3Array([_v(left,lo)-shift,_v(left,left_y)-shift,
		_v(right,right_y)-shift,_v(right,lo)-shift])



func _mount_girder(owner: Node3D,tile: Vector2i,span: Array,terrain: Callable,
		roads: Dictionary,deck: Callable) -> void:
	var path := str(span[1])
	var route := str(span[2])
	var p := Vector2(span[3])
	var axis := Vector2(span[4]).normalized()
	var across := Vector2(-axis.y,axis.x)
	var length := float(span[5])
	var width := float(span[7])
	var a := p-axis*length*0.5
	var b := p+axis*length*0.5
	var blockers := _nearby_roads(a.min(b)-Vector2.ONE*23.0,a.max(b)+Vector2.ONE*23.0,roads,route)
	var ta := float(deck.call(path,a))-SOFFIT_OFFSET_M
	var tb := float(deck.call(path,b))-SOFFIT_OFFSET_M
	if not is_finite(ta) or not is_finite(tb):
		return
	# Four shallow girders never add a new collision surface or reduce
	# the measured carriageway clearance. The road owns the collision
	# deck; grounded seats are the only added solids here.
	var structure := StaticBody3D.new()
	structure.name="RochesterGirder_"+str(span[0])
	structure.set_meta("nbi",span[0])
	structure.set_meta("span_count",1)
	structure.set_meta("nbi_width_m",span[6])
	structure.add_to_group("rochester_structure_support")
	owner.add_child(structure)
	var shift := Vector3(tile.x*TILE,0.0,tile.y*TILE)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for offset: float in [-0.42,-0.14,0.14,0.42]:
		var left:=across*(offset*width-0.17)
		var right:=across*(offset*width+0.17)
		var a0:=_v(a+left,ta-0.39)-shift
		var a1:=_v(a+left,ta)-shift
		var a2:=_v(a+right,ta)-shift
		var a3:=_v(a+right,ta-0.39)-shift
		var b0:=_v(b+left,tb-0.39)-shift
		var b1:=_v(b+left,tb)-shift
		var b2:=_v(b+right,tb)-shift
		var b3:=_v(b+right,tb-0.39)-shift
		var lateral:=Vector3(across.x,0,across.y)
		_quad(surface,a0,b0,b1,a1,-lateral)
		_quad(surface,a1,b1,b2,a2,Vector3.UP)
		_quad(surface,a2,b2,b3,a3,lateral)
		_quad(surface,a3,b3,b0,a0,Vector3.DOWN)
	var mesh := MeshInstance3D.new()
	mesh.name="BoundedStructuralGirders"
	mesh.mesh=surface.commit()
	mesh.material_override=_material(false)
	structure.add_child(mesh)
	for side: float in [-1.0,1.0]:
		var q:=p+axis*side*(length*0.5+1.55)
		var roof:=float(deck.call(path,q))-SOFFIT_OFFSET_M
		var half:=across*width*0.5
		var bottom:=minf(float(terrain.call(q)),minf(float(terrain.call(q-half)),
			float(terrain.call(q+half))))-0.4
		if roof-bottom<0.42 or _lower_road_y(q-half,q+half,2.3,roof,blockers,deck,terrain)>-INF:
			continue
		_box(structure,"GroundedBearing",q,axis,3.1,width,bottom,roof,shift,false)


static func _nearby_roads(lo: Vector2,hi: Vector2,roads: Dictionary,top_route: String) -> Array:
	var low := _tile(lo-Vector2.ONE*15.0)
	var high := _tile(hi+Vector2.ONE*15.0)
	var nearby := []
	for tx in range(low.x,high.x+1):
		for tz in range(low.y,high.y+1):
			for r: Array in roads.get("%d,%d"%[tx,tz],[]):
				if r.size()<8 or r[7]==top_route:
					continue
				var c := Vector2(r[0],r[1])
				var d := Vector2(r[2],r[3])
				var width := float(r[6])
				var mn := c.min(d)-Vector2.ONE*width
				var mx := c.max(d)+Vector2.ONE*width
				if mn.x<=hi.x and lo.x<=mx.x and mn.y<=hi.y and lo.y<=mx.y:
					nearby.append([c,d,width,r[4],r[5],r[7]])
	return nearby


static func _lower_road_y(a: Vector2,b: Vector2,inflate: float,roof: float,
		blockers: Array,deck: Callable,ground: Callable) -> float:
	var max_y := -INF
	var lo := a.min(b)
	var hi := a.max(b)
	for r: Array in blockers:
		var c := Vector2(r[0])
		var d := Vector2(r[1])
		var width := float(r[2])+inflate
		var mn := c.min(d)-Vector2.ONE*width
		var mx := c.max(d)+Vector2.ONE*width
		if mn.x>hi.x or lo.x>mx.x or mn.y>hi.y or lo.y>mx.y:
			continue
		var hit := Geometry2D.get_closest_points_between_segments(a,b,c,d)
		if hit[0].distance_squared_to(hit[1])>width*width:
			continue
		var p := Vector2(hit[1])
		var u := clampf((p-c).dot(d-c)/maxf(0.00001,c.distance_squared_to(d)),0.0,1.0)
		var y := INF
		if r[5]=="St Paul Street to State Route 104 Westbound" and p.distance_to(Vector2(-396.54,-4387.24))<50.0:
			y=float(deck.call("veterans_st_paul_tie",p))
		elif r[5]=="Exit 25 Interstate 490 Eastbound to Fairport Road" and p.distance_to(Vector2(8467.14,4936.34))<39.9:
			y=float(deck.call("fairport_exit_tie",p))
		if not is_finite(y):
			y=float(ground.call(p))+4.0*lerpf(float(r[3]),float(r[4]),u)+0.08
		# Same-height merge belongs to the above roadway, not a lower
		# traveled envelope. An unrelated level directly beneath does.
		if y<roof+0.05:
			max_y=maxf(max_y,y)
	return max_y


func _box(owner: StaticBody3D, label: String, p: Vector2, axis: Vector2,
		length: float, width: float, low: float, top: float, shift: Vector3, stone: bool) -> void:
	var box := BoxMesh.new()
	box.size=Vector3(length,top-low,width)
	box.material=_material(stone)
	var visual := MeshInstance3D.new()
	visual.name=label
	visual.mesh=box
	visual.position=_v(p,(top+low)*0.5)-shift
	visual.rotation.y=-axis.angle()
	owner.add_child(visual)
	var solid := BoxShape3D.new()
	solid.size=box.size
	var collider := CollisionShape3D.new()
	collider.shape=solid
	collider.transform=visual.transform
	owner.add_child(collider)


func _material(stone: bool) -> StandardMaterial3D:
	if stone:
		if _stone==null:
			_stone=StandardMaterial3D.new()
			_stone.albedo_color=Color(0.55,0.54,0.52)
			_stone.albedo_texture=preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
			_stone.uv1_triplanar=true
			_stone.uv1_world_triplanar=true
			_stone.uv1_scale=Vector3.ONE*0.42
			_stone.roughness=0.97
		return _stone
	if _concrete==null:
		_concrete=StandardMaterial3D.new()
		_concrete.albedo_color=Color(0.44,0.44,0.43)
		_concrete.roughness=0.96
	return _concrete


static func _quad(surface: SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3) -> void:
	var order: Array[Vector3] = [a,b,c,a,c,d]
	if (b-a).cross(c-a).dot(n)>0.0:
		order=[a,c,b,a,d,c]
	for p: Vector3 in order:
		surface.set_normal(n)
		surface.add_vertex(p)


static func _v(p: Vector2, h: float) -> Vector3:
	return Vector3(p.x,h,p.y)


static func _tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/TILE),floori(p.y/TILE))
