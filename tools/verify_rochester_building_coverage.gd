extends Node
## Data, collision, ownership and renderer-budget checks for broad footprint coverage.
const Coverage := preload("res://ff27/scripts/rochester/rochester_building_coverage.gd")
const Waterfront := preload("res://ff27/scripts/rochester/rochester_waterfront.gd")
const Pace := preload("res://ff27/scripts/rochester/rochester_massing.gd")
var _fails := 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var path := "res://ff27/data/rochester/rochester.gis.gz"
	var base := FileAccess.get_file_as_bytes(path)
	var docs: Dictionary = JSON.parse_string(base.decompress_dynamic(16*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var roads: Dictionary = docs.roads
	var waterfront := Waterfront.new()
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(base)
	_check("merge official north/Charlotte road layer for clearance fixtures",waterfront.merge(hashing.finish().hex_encode(),roads))
	var broad := Coverage.new()
	var started := Time.get_ticks_usec()
	var imported := broad.prepare(roads)
	_check("pack read and active road index succeeds",imported)
	if not imported:
		get_tree().quit(1)
		return
	print("FQ_BUILDING_PACK init_ms=",(Time.get_ticks_usec()-started)*0.001)
	var report: Dictionary = broad.report()
	var totals: Dictionary = report.get("accepted_by_area",{})
	_check("whole metro data, not a curated city patch",report.get("accepted_shells",0)>50000 and totals.size()>=9 and totals.get("Charlotte port",0)>200 and totals.get("Park / Oxford",0)>200)
	_check("bounded coverage claims banks, parks and blank open-water tiles",broad.owns(Vector2i(18,-51)) and broad.rows_in(Vector2i(18,-51)).is_empty() and not broad.owns(Vector2i(0,-54)))
	_check("both ground and elevated road overlap was rejected offline",report.bake_outcomes.get("street_or_walk_clearance",0)>1000 and report.bake_outcomes.get("bridge_clearance",0)>0 and report.bake_outcomes.get("water",0)>0)
	var nominal := func(_p:Vector2) -> float: return 154.0
	var clear := Callable()
	var fake_scene := Node3D.new()
	add_child(fake_scene)
	var samples := [Vector2i(0,-2),Vector2i(8,1),Vector2i(1,-40),Vector2i(0,-44),Vector2i(-12,-4)]
	for tile: Vector2i in samples:
		var mount := Node3D.new()
		mount.position=Vector3(tile.x*256.0,0,tile.y*256.0)
		fake_scene.add_child(mount)
		var t0:=Time.get_ticks_usec()
		var local := await broad.mount_tile(mount,tile,nominal,clear,clear,clear)
		var build_ms := (Time.get_ticks_usec()-t0)*0.001
		var rows := broad.rows_in(tile)
		var model := mount.get_node_or_null("RochesterLegacyCityBlocks") as MultiMeshInstance3D
		var body := mount.get_node_or_null("RochesterLegacyBuildingCollider") as StaticBody3D
		var valid := local and not rows.is_empty() and model!=null and body!=null
		_check("footprint-backed visible/collidable lot coverage in tile %s" % [tile],valid)
		if not valid:
			continue
		var visual := mount.find_children("*","MultiMeshInstance3D",true,false)
		var forms: Array = model.get_meta("authored_blocks",[])
		var shards := 0
		for batch: MultiMeshInstance3D in visual:
			shards+=batch.multimesh.instance_count
		_check("tile %s has %d shells in %d draw batches" % [tile,shards,visual.size()],
			shards==forms.size() and shards==body.get_child_count() and shards<=60 and visual.size()<=4)
		print("FQ_BUILDING_TILE ",tile," raw=",rows.size()," actual=",shards," batches=",visual.size()," build_ms=",build_ms)
		var orientations := 0
		for i in forms.size():
			var t: Transform3D=forms[i]
			var collider:=body.get_child(i) as CollisionShape3D
			if absf(t.basis.x.z) > 0.1:
				orientations+=1
			_check("rotated format collider matches shell %s:%d" % [tile,i],collider.position.is_equal_approx(t.origin)
				and (collider.shape as BoxShape3D).size.is_equal_approx(t.basis.get_scale())
				and collider.basis.is_equal_approx(t.basis.orthonormalized()))
		_check("tile rotates to real source footprints %s" % [tile],orientations>0)
		if tile==samples[1]:
			var first: Transform3D=forms[0]
			var target:=mount.to_global(first.origin)
			await get_tree().physics_frame
			await get_tree().physics_frame
			var space: PhysicsDirectSpaceState3D=mount.get_world_3d().direct_space_state
			var ray:=PhysicsRayQueryParameters3D.create(target+Vector3.UP*55.0,target+Vector3.DOWN*55.0)
			var hit:=space.intersect_ray(ray)
			_check("physics ray strikes current building hull",not hit.is_empty() and hit.collider==body)
			mount.queue_free()
			await get_tree().process_frame
			await get_tree().physics_frame
			await get_tree().physics_frame
			_check("unloading tile releases footprint physics and facade",not is_instance_valid(mount) and space.intersect_ray(ray).is_empty())
	# Bound worst authored workload independent of scene layout; use a full
	# source tile away from root's render workload and keep repeated timings.
	var hot := Vector2i(1,-13)
	var elapsed: Array[float] = []
	for _i in range(8):
		var n := Node3D.new()
		fake_scene.add_child(n)
		var t0:=Time.get_ticks_usec()
		await broad.mount_tile(n,hot,nominal,clear,clear,clear)
		elapsed.append((Time.get_ticks_usec()-t0)*0.001)
		n.free()
	elapsed.sort()
	print("FQ_BUILDING_STRESS tile=",hot," raw=",broad.rows_in(hot).size()," median_ms=",elapsed[3]," max_ms=",elapsed[-1])
	var tile: Vector2i = samples[0]
	var no_water := Node3D.new()
	fake_scene.add_child(no_water)
	await broad.mount_tile(no_water,tile,nominal,clear,clear,func(_poly:PackedVector2Array)->bool:return true)
	_check("active water veto blocks all occupants without legacy leakage",no_water.get_child_count()==0)
	var style: ShaderMaterial=Pace.coverage_material()
	Pace.set_emission_strength(0.92)
	_check("coverage inherits the city window circuit instead of new light nodes",is_equal_approx(float(style.get_shader_parameter("window_strength")),0.92))
	get_tree().quit(0 if _fails==0 else 1)


func _check(label: String, result: bool) -> void:
	print("FQ_BUILDING ", "PASS " if result else "FAIL ",label)
	if not result:
		_fails+=1
