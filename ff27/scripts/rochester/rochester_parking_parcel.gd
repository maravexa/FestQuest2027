## Spring Street paved-compound benchmark. Pure immutable grading data after
## prepare(): the native terrain worker and desktop cook share this recipe.
## Outline traced from NYS ITS 2023 orthoimagery at 0.10m/pixel request size;
## not a survey, ownership boundary, or exact striping inventory.
extends RefCounted

const TILE := Vector2i(-1,-1)
const NAME := "Spring Street Parking Lot"
const SOURCE_ID := "437632159"
const START := Vector2(-216.73,-137.91)
const FINISH := Vector2(-186.78,-30.13)
const ORTHO := "https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer"
const ORTHO_SHA256 := "dd6fe34ad24169575a15f1c341dbad758e897c0b82f70148fb64529c36afd1a6"
const ASPHALT_OUTLINE := [
	Vector2(-210.0,-114.9),Vector2(-205.0,-116.3),Vector2(-181.5,-122.6),
	Vector2(-160.1,-44.8),Vector2(-177.9,-40.0),Vector2(-198.8,-50.3),Vector2(-213.2,-109.1),
]
## Shared compound median, simplified from the image. Planters beyond it
## are not part of this benchmark. Coordinates are [station, lateral].
const ISLAND := [
	Vector2(36.5,-9.6),Vector2(36.5,-11.2),Vector2(38.6,-12.15),
	Vector2(87.8,-12.35),Vector2(90.0,-11.15),Vector2(89.2,-9.2),
]
const WALK_ARRIVAL := Vector2(33.0,-15.5)
const SLOPE_GUARD := 0.026
const CROSS_FALL := 0.012
const GROUND_SEAT_M := 0.19
const HALO_M := 8.0 # 4m lattice margin, then feather into unchanged terrain.
const TIE_MARGIN_M := 6.5
const ISLAND_RISE_M := 0.14

## Original id-side, id-start, count, new start, curb lateral, mouth lateral.
## Preserve the same ids on re-stream even after adopting the better layout.
## Three banks leave two connected aisles around the central island.
const BANKS := [
	[1,9.0,12,42.0,-8.82,-4.29],
	[1,55.6,12,40.0,-13.05,-17.95],
	[-1,25.0,6,32.0,-29.25,-24.05],
	[-1,71.6,9,51.2,-29.25,-24.05],
]
const CURB_SCAN := preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const WALK_FINISH := preload("res://ff27/scripts/roads/rochester_walk_surface.gdshader")
const GREEN_SCAN := preload("res://ff27/assets/rochester_surfaces/leafy_grass.webp")
const RoadSections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")

var ready := false
var axis := (FINISH-START).normalized()
var across := Vector2(-axis.y,axis.x)
var bounds := Rect2()
var outline := PackedVector2Array()
var local_outline := PackedVector2Array()
var first := INF
var last := -INF
var anchor_y := 0.0
var longitudinal_slope := 0.0


func prepare(roads:Dictionary, sample_road:Callable) -> bool:
	ready=false
	var row:Array=[]
	for found:Array in roads.get("-1,-1",[]):
		if matches(found):
			row=found
			break
	if row.is_empty():
		return false
	if outline.is_empty():
		outline=PackedVector2Array(ASPHALT_OUTLINE)
		bounds=Rect2(outline[0],Vector2.ZERO)
		for p:Vector2 in outline:
			bounds=bounds.expand(p)
			var u:=local(p)
			local_outline.append(u)
			first=minf(first,u.x)
			last=maxf(last,u.x)
	var frames:Array=sample_road.call(row)
	if frames.size()<2:
		return false
	var a:=_center_y(frames,first)
	var b:=_center_y(frames,last)
	# Only fit an independently graded lot where both existing approaches
	# are on the ground and can meet it within the designed blend collars.
	if not is_finite(a) or not is_finite(b) or absf(b-a)/(last-first)>SLOPE_GUARD:
		return false
	anchor_y=a
	longitudinal_slope=(b-a)/(last-first)
	ready=true
	return true


func _center_y(frames:Array,s:float) -> float:
	for i in range(1,frames.size()):
		var before:Vector3=frames[i-1].mid
		var next:Vector3=frames[i].mid
		var lo:=local(Vector2(before.x,before.z)).x
		var hi:=local(Vector2(next.x,next.z)).x
		if s<=hi+.001:
			if s<lo-.004:
				return INF
			return lerpf(before.y,next.y,clampf(inverse_lerp(lo,hi,s),0,1))
	return INF


static func matches(row:Array) -> bool:
	return row.size()>9 and str(row[9])==SOURCE_ID and str(row[7])=="Parking Lot" 		and Vector2(row[0],row[1]).is_equal_approx(START) and Vector2(row[2],row[3]).is_equal_approx(FINISH) 		and maxf(absf(float(row[4])),absf(float(row[5])))<.10


func local(p:Vector2) -> Vector2:
	var d:=p-START
	return Vector2(d.dot(axis),d.dot(across))


func point(s:float,v:float) -> Vector2:
	return START+axis*s+across*v


func grade(s:float,v:float) -> float:
	return anchor_y+(s-first)*longitudinal_slope+CROSS_FALL*v


func place(s:float,v:float) -> Vector3:
	var p:=point(s,v)
	return Vector3(p.x,grade(s,v),p.y)


func grading_weight(s:float) -> float:
	return smoothstep(first-TIE_MARGIN_M,first,s)*(1.0-smoothstep(last,last+TIE_MARGIN_M,s))


func seat_ground(p:Vector2,height:float) -> float:
	if not ready or not bounds.grow(HALO_M).has_point(p):
		return height
	var u:=local(p)
	var dist:=0.0
	if not Geometry2D.is_point_in_polygon(u,local_outline):
		dist=INF
		for i in local_outline.size():
			var a:=local_outline[i]
			var b:=local_outline[(i+1)%local_outline.size()]
			dist=minf(dist,u.distance_to(Geometry2D.get_closest_point_to_segment(u,a,b)))
	var protection:=1.0-smoothstep(4.0,HALO_M,dist)
	return lerpf(height,minf(height,grade(u.x,u.y)-GROUND_SEAT_M),protection)


func reserves(p:Vector2,margin:float=0.0) -> bool:
	if not ready or not bounds.grow(margin).has_point(p):
		return false
	if Geometry2D.is_point_in_polygon(p,outline):
		return true
	for i in outline.size():
		if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,outline[i],
				outline[(i+1)%outline.size()]))<=margin*margin:
			return true
	return false


## Return [minimum, maximum] lateral offsets cut by a plane station.
## Include exact polygon corners on both adjacent spans, without duplicate
## sub-millimetre triangles. The traced shape is station-monotone.
func cut(s:float) -> Vector2:
	var lo:=INF
	var hi:=-INF
	for i in local_outline.size():
		var a:=local_outline[i]
		var b:=local_outline[(i+1)%local_outline.size()]
		if s<minf(a.x,b.x)-.001 or s>maxf(a.x,b.x)+.001:
			continue
		if absf(a.x-b.x)<.001:
			lo=minf(lo,minf(a.y,b.y))
			hi=maxf(hi,maxf(a.y,b.y))
		else:
			var q:=lerpf(a.y,b.y,clampf(inverse_lerp(a.x,b.x,s),0,1))
			lo=minf(lo,q)
			hi=maxf(hi,q)
	return Vector2(lo,hi)


# Stage the low central planted/curbed median over the graded apron; it does
# not detach either half of the pavement or make an implicit new road seam.
func mount_island(root:Node3D) -> void:
	if not ready or root.has_node("SpringLotMedian"):
		return
	var kernel:=Node3D.new()
	kernel.name="SpringLotMedian"
	root.add_child(kernel)
	var origin:=root.position
	var outline_uv:=PackedVector2Array(ISLAND)
	var triangles:=Geometry2D.triangulate_polygon(outline_uv)
	var curb:=SurfaceTool.new()
	curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	curb.set_uv(Vector2.ZERO)
	for i in outline_uv.size():
		var a:=outline_uv[i]
		var b:=outline_uv[(i+1)%outline_uv.size()]
		var p:=place(a.x,a.y)-origin
		var q:=place(b.x,b.y)-origin
		var out:=Vector3.UP.cross(_world_horizontal(q-p)).normalized()
		RoadSections._wall(curb,p+Vector3.UP*ISLAND_RISE_M,q+Vector3.UP*ISLAND_RISE_M,p,q,out)
	for i in range(0,triangles.size(),3):
		var a:=outline_uv[triangles[i]]
		var b:=outline_uv[triangles[i+1]]
		var c:=outline_uv[triangles[i+2]]
		_triangle(curb,place(a.x,a.y)-origin+Vector3.UP*ISLAND_RISE_M,
			place(b.x,b.y)-origin+Vector3.UP*ISLAND_RISE_M,place(c.x,c.y)-origin+Vector3.UP*ISLAND_RISE_M)
	var curb_mesh:=curb.commit()
	var support:=MeshInstance3D.new()
	var concrete:=ShaderMaterial.new()
	concrete.shader=WALK_FINISH
	concrete.set_shader_parameter("scan",CURB_SCAN)
	concrete.set_shader_parameter("curb",true)
	support.mesh=curb_mesh
	support.material_override=concrete
	kernel.add_child(support)
	var body:=StaticBody3D.new()
	body.name="SpringLotMedianCollider"
	body.add_to_group("rochester_ground_surface")
	body.add_to_group("rochester_parking_island")
	var shape:=CollisionShape3D.new()
	var hull:=curb_mesh.create_trimesh_shape()
	hull.backface_collision=true
	shape.shape=hull
	body.add_child(shape)
	kernel.add_child(body)
	var tops:=Geometry2D.offset_polygon(outline_uv,-.19,Geometry2D.JOIN_MITER)
	if tops.is_empty():
		return
	var soil:=SurfaceTool.new()
	soil.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cover:PackedVector2Array=tops[0]
	var indices:=Geometry2D.triangulate_polygon(cover)
	if indices.is_empty():
		return
	for i in range(0,indices.size(),3):
		var a:=cover[indices[i]]
		var b:=cover[indices[i+1]]
		var c:=cover[indices[i+2]]
		var lift:=Vector3.UP*(ISLAND_RISE_M+.006)
		_triangle(soil,place(a.x,a.y)-origin+lift,place(b.x,b.y)-origin+lift,place(c.x,c.y)-origin+lift)
	var planted:=MeshInstance3D.new()
	var grass:=StandardMaterial3D.new()
	grass.albedo_texture=GREEN_SCAN
	grass.roughness=.94
	planted.mesh=soil.commit()
	planted.material_override=grass
	kernel.add_child(planted)


static func _world_horizontal(v:Vector3) -> Vector3:
	return Vector3(v.x,0,v.z)


static func _triangle(tool:SurfaceTool,a:Vector3,b:Vector3,c:Vector3) -> void:
	var seq:Array[Vector3]=[a,b,c]
	if (b-a).cross(c-a).y>=0.0:
		seq[1]=c
		seq[2]=b
	tool.set_normal(Vector3.UP)
	for p:Vector3 in seq:
		tool.set_uv(Vector2(p.x,p.z)*.25)
		tool.add_vertex(p)
