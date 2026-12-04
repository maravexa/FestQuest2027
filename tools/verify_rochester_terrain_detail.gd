extends Node

const Detail = preload("res://ff27/scripts/rochester/rochester_terrain_detail.gd")
const Grade = preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const Banks = preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
const SOURCE := "res://ff27/data/rochester/rochester.gis.gz"
const WIDTH := 1153

var _passed := 0
var _failed := 0
var _raw: PackedByteArray


func _ready() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if ok:
		print("PASS ",label)
		_passed+=1
	else:
		push_error("FAIL "+label)
		_failed+=1


func _coarse(x: float, z: float) -> float:
	var u := Vector2(x+9216.0,z+6144.0)/16.0
	var cell := Vector2i(u.floor())
	var f := u-Vector2(cell)
	var i := (cell.y*WIDTH+cell.x)*2
	var j := i+2*WIDTH
	return 0.1*lerpf(lerpf(_raw.decode_s16(i),_raw.decode_s16(i+2),f.x),
		lerpf(_raw.decode_s16(j),_raw.decode_s16(j+2),f.x),f.y)


func _deck(p: Vector2, level: float, _route: String) -> float:
	return _coarse(p.x,p.y)+0.25+level*4.0


func _water(p: Vector2, y: float) -> float:
	# Curved artificial wet surface cutting a heterogeneous chunk border.
	var inside := p.y>1373.0 and p.x>3520.0 and p.x<3720.0
	return minf(y,123.0+0.008*pow(p.y-1420.0,2)) if inside else y


func _mesh_grade(grade: RefCounted, tile: Vector2i, build_collision := true) -> Dictionary:
	grade.begin_patch()
	var div: int = grade.divisions_at(tile)
	var pitch := div+1
	var vertices := PackedVector3Array()
	vertices.resize(pitch*pitch)
	var normals := PackedVector3Array()
	normals.resize(pitch*pitch)
	var indices := PackedInt32Array()
	indices.resize(div*div*6)
	var step := 256.0/div
	var start := Time.get_ticks_usec()
	for z in range(pitch):
		for x in range(pitch):
			var i := z*pitch+x
			var sample: Vector4=grade.vertex_frame(tile,x,z,div)
			vertices[i]=Vector3(x*step,sample.w,z*step)
			normals[i]=Vector3(sample.x,sample.y,sample.z)
			if x<div and z<div:
				var base := (z*div+x)*6
				indices[base]=i
				indices[base+1]=i+1
				indices[base+2]=i+pitch
				indices[base+3]=i+1
				indices[base+4]=i+pitch+1
				indices[base+5]=i+pitch
	var made := Time.get_ticks_usec()
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var meshed := Time.get_ticks_usec()
	var slices: Array[ConcavePolygonShape3D] = []
	var max_slice_ms := 0.0
	if build_collision:
		for part: Rect2i in Grade.collider_slices(div):
			var before := Time.get_ticks_usec()
			slices.append(Grade.make_collider_slice(vertices,div,part))
			max_slice_ms=maxf(max_slice_ms,(Time.get_ticks_usec()-before)*0.001)
	return {"sample_ms":(made-start)*0.001,"mesh_ms":(meshed-made)*0.001,
		"max_slice_ms":max_slice_ms,"total_collision_ms":(Time.get_ticks_usec()-meshed)*0.001,
		"triangles":div*div*2,"mesh":mesh,"slices":slices,"vertices":vertices,"div":div}


func _run() -> void:
	var packed := FileAccess.get_file_as_bytes(SOURCE)
	var base_hash := FileAccess.get_sha256(SOURCE)
	var gis: Dictionary = JSON.parse_string(packed.decompress_dynamic(15*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	_raw=Marshalls.base64_to_raw(gis.heights)
	var low := Detail.new()
	var start := Time.get_ticks_usec()
	var usable := low.load_pack(0,base_hash)
	_check("Conservative bypasses optional detailed survey pack",usable and low.quality==0 and not low.covers(Vector2i(-1,-4)))
	var medium := Detail.new()
	usable=medium.load_pack(1,base_hash)
	var load_mid := (Time.get_ticks_usec()-start)*0.001
	var high := Detail.new()
	start=Time.get_ticks_usec()
	var high_loaded := high.load_pack(2,base_hash)
	var load_high := (Time.get_ticks_usec()-start)*0.001
	_check("Balanced and High validate base hash and resource structure",usable and high_loaded)
	var stale := Detail.new()
	_check("Wrong or missing source base fails closed",not stale.load_pack(2,"bad") and stale.quality==0 and stale.residual_at(Vector2(-54,-944))==0.0)
	_check("Missing opt-in higher-resolution resource fails closed",
		not stale.load_pack(2,base_hash,"res://not-a-terrain-resource.bin.gz") and stale.quality==0)
	_check("Native 1m gorge sample preserves real elevation difference",absf(high.residual_at(Vector2(-54,-944))-19.05)<0.029)
	_check("Outside-patch and exact border receive zero survey displacement",
		high.residual_at(Vector2(-1792,-1900))==0.0 and high.residual_at(Vector2(9000,4200))==0.0
		and is_zero_approx(high.residual_at(Vector2(-1791.98,-1900))))
	_check("Two-meter High tessellation only in authored budgeted cells",
		high.density_at(Vector2i(-1,-4))==128 and medium.density_at(Vector2i(-1,-4))==64
		and high.density_at(Vector2i(28,20))==0)
	_check("Actual Cobbs Hill park and Valley Park canal crossing are within measured coverage",
		high.covers(Vector2i(12,6)) and high.covers(Vector2i(-13,16)))
	_check("Ground normal weighting fades rather than steps at detail boundary",
		high.normal_weight(Vector2(-1792,-1900))==0.0 and high.normal_weight(Vector2(-1768,-1900))==1.0
		and absf(high.normal_weight(Vector2(-1780,-1900))-0.5)<0.00001)
	print("terrain pack load balanced_ms=",load_mid," high_ms=",load_high)
	var grades: Array=[]
	for q in range(3):
		var grade := Grade.new()
		grade.configure_detail(q,base_hash,_water)
		grade.build({},_coarse,_deck)
		grades.append(grade)
	var high_grade: RefCounted = grades[2]
	_check("Outside the road envelope grade uses measured lidar delta (only authored submeter noise remains)",absf(high_grade.sample(Vector2(-54,-944))-grades[0].sample(Vector2(-54,-944))-19.05)<0.03)

	# An unrelated overpass at the same coordinate remains separate from
	# terrain. Grade must not import apparent deck changes from lidar.
	var road := {"-1,-4":[[-99.0,-944.0,-11.0,-944.0,2.0,2.0,5.0,"I-490",1]]}
	for tier: int in [0,2]:
		var g: RefCounted=grades[tier]
		g.build(road,_coarse,_deck)
	_check("High datum never lifts terrain into an elevated protected road",absf(high_grade.sample(Vector2(-54,-944))-grades[0].sample(Vector2(-54,-944)))<0.0001)
	_check("Road mask releases into surveyed terrain rather than crossing the entire patch",
		absf(high_grade.sample(Vector2(-54,-908))-grades[0].sample(Vector2(-54,-908)))>0.30)
	# Production inter-cell seam, all points including intermediate heights
	# and normals. Omitted intermediate fine nodes interpolate the actual
	# other cell's edge profile, after the final water deformation.
	var tile := Vector2i(13,5)
	var div: int = high_grade.divisions_at(tile)
	var neighbor := tile+Vector2i.UP
	var nd: int = high_grade.divisions_at(neighbor)
	var max_gap := 0.0
	var max_n := 0.0
	for x in range(div+1):
		var u := float(x*nd)/div
		var j := mini(floori(u),nd-1)
		var a: Vector4 = high_grade.vertex_frame(tile,x,0,div)
		var b: Vector4 = high_grade.vertex_frame(neighbor,j,nd,nd)
		var c: Vector4 = high_grade.vertex_frame(neighbor,j+1,nd,nd)
		var expect := b.lerp(c,u-j)
		max_gap=maxf(max_gap,absf(a.w-expect.w))
		max_n=maxf(max_n,Vector3(a.x,a.y,a.z).distance_to(Vector3(expect.x,expect.y,expect.z)))
	_check("2/4/8m heterogeneous render edge, collision height, normals agree",div>nd and max_gap<0.0001 and max_n<0.0001)
	neighbor=tile+Vector2i.RIGHT
	nd=high_grade.divisions_at(neighbor)
	max_gap=0.0
	for z in range(maxi(div,nd)+1):
		var u := float(z*div)/maxi(div,nd)
		var v := float(z*nd)/maxi(div,nd)
		var i := mini(floori(u),div-1)
		var j := mini(floori(v),nd-1)
		var a: float=lerpf(high_grade.sample_vertex(tile,div,i,div),high_grade.sample_vertex(tile,div,i+1,div),u-i)
		var b: float=lerpf(high_grade.sample_vertex(neighbor,0,j,nd),high_grade.sample_vertex(neighbor,0,j+1,nd),v-j)
		max_gap=maxf(max_gap,absf(a-b))
	_check("Wet shared edge remains closed at all stitch points",max_gap<0.0001)

	for q in range(3):
		for sample_tile: Vector2i in [Vector2i(13,5),Vector2i(-13,16),Vector2i(25,20)]:
			var receipt := _mesh_grade(grades[q],sample_tile)
			print("FQ_DETAIL_BENCH tier=",q," tile=",sample_tile," triangles=",receipt.triangles,
				" sample_ms=",receipt.sample_ms," mesh_ms=",receipt.mesh_ms,
				" max_slice_ms=",receipt.max_slice_ms," total_collision_ms=",receipt.total_collision_ms)
	var sketch := _mesh_grade(high_grade,tile)
	var terrain := StaticBody3D.new()
	var face_count := 0
	for shape: ConcavePolygonShape3D in sketch.slices:
		var hitbox := CollisionShape3D.new()
		hitbox.shape=shape
		terrain.add_child(hitbox)
		face_count+=shape.get_faces().size()/3
	_check("Collision slices preserve every face and bound each native bake",
		sketch.slices.size()==16 and face_count==sketch.triangles)
	terrain.position=Vector3(tile.x*256.0,0.0,tile.y*256.0)
	add_child(terrain)
	var samples := Banks.new()
	samples.initialize(tile,sketch.div,sketch.vertices,high_grade)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_viewport().find_world_3d().direct_space_state
	var error := 0.0
	var matched := 0
	for point: Vector2 in [Vector2(3494,1490),Vector2(3494.3,1491.7),Vector2(3483.3,1381.0),Vector2(3475.62,1425.35)]:
		var ray := PhysicsRayQueryParameters3D.create(Vector3(point.x,400.0,point.y),Vector3(point.x,65.0,point.y))
		var hit := space.intersect_ray(ray)
		if hit.get("collider") == terrain:
			matched+=1
			error=maxf(error,absf(hit.position.y-samples.sample(point)))
	_check("Ray hits actual high-tier collision at same triangulated height as shoulder sampler",matched==4 and error<0.003)
	var external := _mesh_grade(high_grade,tile+Vector2i.LEFT,false)
	var original := Banks.new()
	original.initialize(tile+Vector2i.LEFT,external.div,external.vertices,high_grade)
	var outside := Vector2(3390.38,1410.22)
	_check("Road bank sampling across a boundary agrees with freshly mounted neighbor",absf(original.sample(outside)-samples.sample(outside))<0.0001)
	print("Rochester terrain detail: ",_passed," passed, ",_failed," failed.")
	get_tree().quit(0 if _failed==0 else 1)
