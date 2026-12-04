## Production-entry verification of multiple automatically generated junctions.
extends "res://tools/verify_festquest_rochester.gd"

const POINTS := [Vector2(-92.0,-284.0), Vector2(2150.62,392.96), Vector2(-964.0,560.0),
	Vector2(1460.0,1260.0)]
const Corners = preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const SAMPLE_BARY := [Vector3(0.36,0.29,0.35),Vector3(0.16,0.37,0.47)]


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot > 48_000:
			_check("normal title/creator reaches Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	var network: Variant = map.get("_network_junctions")
	_check("the production map publishes generic road junction batches", network is RefCounted)
	if not network is RefCounted:
		tree.quit(1)
		return
	var grouped: Dictionary = network.by_tile
	var packed_count := 0
	for patches: Array in grouped.values():
		packed_count += patches.size()
	_check("network coverage is independent of one showcased junction (%d junctions across %d cells)" %
		[packed_count,grouped.size()],packed_count >= 40 and grouped.size() >= 12)
	print("FQ_NETWORK_COUNTS ", JSON.stringify(network.stats))

	var distinct := {}
	var verified := 0
	var wet := 0
	for spot: Vector2 in POINTS:
		var closest := _nearest_unchecked(grouped,spot,distinct)
		if closest.is_empty():
			continue
		var tile: Vector2i = closest.tile
		var patch: Dictionary = closest.patch
		distinct[tile] = true
		var center: Vector3 = patch.center
		# Teleport the test actor only. Still use ordinary tile requeue/build for
		# the new location and real PhysicsServer collision for the checks.
		player.global_position = center + Vector3.UP*2.3
		await _wait_for_tile(map, tile)
		var cell: Node3D = map._loaded.get(tile)
		_check("production streaming builds a generic junction in cell %s" % str(tile),is_instance_valid(cell))
		if not is_instance_valid(cell):
			continue
		var box: StaticBody3D = cell.get_node_or_null("RochesterRoadCollider")
		if box == null:
			_check("real junction road collider exists",false)
			continue
		var shape: ConcavePolygonShape3D = box.get_child(0).shape
		var faces: PackedVector3Array = shape.get_faces()
		var patch_faces: PackedVector3Array = patch.faces
		var good := 0
		var contact := 0
		var from_below_blocked := 0
		for i in range(0,patch_faces.size(),3):
			var a := patch_faces[i]
			var b := patch_faces[i+1]
			var c := patch_faces[i+2]
			var face_area := absf(_xz(b-a).cross(_xz(c-a))) * 0.5
			if face_area < 0.012:
				continue
			for blend: Vector3 in SAMPLE_BARY:
				var p := a*blend.x+b*blend.y+c*blend.z
				var overlays := _faces_at(faces,p-cell.global_position)
				good += int(overlays == 1)
				contact += int(_hit_same_road(map,player,box,p,false))
				from_below_blocked += int(_hit_same_road(map,player,box,p,true))
				wet += 1
				if overlays == 1 and _hit_same_road(map,player,box,p,false):
					verified += 1
		_check("cell %s patch has consistent upward road collision, no obstruction from below (%d unique, %d hit, %d underside)" %
			[str(tile),good,contact,from_below_blocked],good == contact and good > 5 and from_below_blocked == 0)
		if _xz(center).distance_to(POINTS[1]) < 0.05:
			_verify_walk_returns(map,player,cell,patch)
	_check("real contact and paint-support faces verified outside the first Downtown block (%d/%d)" %
		[verified,wet],distinct.size() >= 3 and verified > 28 and verified == wet)
	tree.quit(0 if _fail == 0 else 1)


func _verify_walk_returns(map: Node3D, player: CharacterBody3D, cell: Node3D, patch: Dictionary) -> void:
	var body := cell.get_node_or_null("RochesterNetworkSidewalkCollider") as StaticBody3D
	var hits := 0
	var samples := 0
	if is_instance_valid(body):
		for arc: Dictionary in patch.get("corners",[]):
			var sections := Corners.sections(arc)
			for i in range(1,sections.size()):
				var a: Dictionary = sections[i-1]
				var b: Dictionary = sections[i]
				var p: Vector3 = a.inner.lerp(a.outer,0.35).lerp(b.inner.lerp(b.outer,0.35),0.5)
				hits += int(_hit_same_road(map,player,body,p,false))
				samples += 1
	_check("actual Park/Oxford rounded sidewalk curves have solid continuous contact (%d/%d)" %
		[hits,samples], samples > 7 and hits >= samples - 1)


func _wait_for_tile(map: Node3D, tile: Vector2i) -> void:
	var start := Time.get_ticks_msec()
	while not map._loaded.has(tile) and Time.get_ticks_msec()-start < 16_000:
		await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame


func _nearest_unchecked(grouped: Dictionary, p: Vector2, checked: Dictionary) -> Dictionary:
	var best := INF
	var match_data := {}
	for key: String in grouped:
		for patch: Dictionary in grouped[key]:
			var c: Vector3 = patch.center
			var xz := _xz(c)
			var ij := key.split(",")
			var t := Vector2i(int(ij[0]), int(ij[1]))
			var distance := xz.distance_squared_to(p)
			if distance < best and not checked.has(t) and t != Vector2i(-1,-2):
				best = distance
				match_data = {"tile": t, "patch": patch}
	return match_data


func _faces_at(faces: PackedVector3Array, p: Vector3) -> int:
	var hits := 0
	var q := _xz(p)
	for i in range(0,faces.size(),3):
		var a := faces[i]
		var b := faces[i+1]
		var c := faces[i+2]
		if minf(a.y,minf(b.y,c.y)) > p.y + 0.4 or maxf(a.y,maxf(b.y,c.y)) < p.y - 0.4:
			continue
		var d1 := _xz(b-a).cross(q-_xz(a))
		var d2 := _xz(c-b).cross(q-_xz(b))
		var d3 := _xz(a-c).cross(q-_xz(c))
		if (d1 > 0.00001 and d2 > 0.00001 and d3 > 0.00001) 				or (d1 < -0.00001 and d2 < -0.00001 and d3 < -0.00001):
			hits += 1
	return hits


func _hit_same_road(map: Node3D, player: CharacterBody3D, box: StaticBody3D, p: Vector3, up: bool) -> bool:
	var offset := Vector3.UP*0.46
	var request := PhysicsRayQueryParameters3D.create(p-offset if up else p+offset,
		p+offset if up else p-offset,1,[player.get_rid(),map.get_node("Sedan").get_rid(),map.get_node("Motorcycle").get_rid()])
	request.hit_back_faces = false
	var hit := map.get_world_3d().direct_space_state.intersect_ray(request)
	return not hit.is_empty() and hit.collider == box and hit.position.distance_to(p) < 0.055


func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)
