## Production-entry verification of multiple automatically generated junctions.
extends "res://tools/verify_festquest_rochester.gd"

const POINTS := [Vector2(-92.0,-284.0), Vector2(2150.62,392.96), Vector2(-964.0,560.0),
	Vector2(1460.0,1260.0)]
const Corners = preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const Ribbon = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const Space = preload("res://ff27/scripts/roads/rochester_footway_space.gd")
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
	var mouths := 0
	var road_sides := 0
	var cleared := 0
	var narrow := 0
	var recovered := 0
	var live := 0
	var exact_samples := 0
	var exact_hits := 0
	var widest_error := 0.0
	if is_instance_valid(body):
		for arc: Dictionary in patch.get("corners",[]):
			var sections := Corners.sections(arc,map._roads,patch.faces)
			if sections.size()<2:
				continue
			live += 1
			recovered += int(sections[0].recovered)
			var walk := SurfaceTool.new()
			var curb := SurfaceTool.new()
			walk.begin(Mesh.PRIMITIVE_TRIANGLES)
			curb.begin(Mesh.PRIMITIVE_TRIANGLES)
			var built := Corners.emit(walk,curb,[{"corners":[arc],"faces":patch.faces}],Vector2.ZERO,null,null,map._roads)
			if built>0:
				var mesh: ArrayMesh = walk.commit()
				if mesh!=null and mesh.get_surface_count()>0:
					var positions:PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
					for j:int in range(0,positions.size(),3):
						var a := positions[j]
						var b := positions[j+1]
						var c := positions[j+2]
						if absf(_xz(b-a).cross(_xz(c-a))) < 0.001:
							continue
						var at := (a+b+c)/3.0
						var hit := _hit_same_road(map,player,body,at,false)
						if not hit:
							var miss_query:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*.46,at-Vector3.UP*.46,1,
								[player.get_rid(),map.get_node("Sedan").get_rid(),map.get_node("Motorcycle").get_rid()])
							var miss:=map.get_world_3d().direct_space_state.intersect_ray(miss_query)
							print("FQ_OXFORD exact contact miss ",arc.start_row[9],"=>",arc.end_row[9]," at ",at,
								"; collider=",miss.get("collider"),"; hit=",miss.get("position"))
						exact_samples += 1
						exact_hits += int(hit)
			for first: bool in [true,false]:
				var wanted: Dictionary = sections[0] if first else sections[-1]
				var row: Array = arc.start_row if first else arc.end_row
				var approach: Array = map._sample_production_sections(row,{})
				if approach.size()<2:
					continue
				var edge: Dictionary = approach[0]
				if minf(approach[-1].left.distance_squared_to(wanted.low),approach[-1].right.distance_squared_to(wanted.low)) < minf(edge.left.distance_squared_to(wanted.low),edge.right.distance_squared_to(wanted.low)):
					edge = approach[-1]
				var side := 1 if edge.left.distance_squared_to(wanted.low)<edge.right.distance_squared_to(wanted.low) else -1
				var band := Ribbon._section(edge,edge,0.0,side,Vector3.ZERO)
				var room := Corners.mouth_room(row,band[0],wanted.out,map._roads)
				band = Space.fit(band,room)
				narrow += int(is_finite(room) and _xz(band[2]-band[0]).length()<1.8)
				var error := maxf(wanted.low.distance_to(band[0]),maxf(wanted.inner.distance_to(band[1]),wanted.outer.distance_to(band[2])))
				widest_error=maxf(widest_error,error)
				if error<0.001:
					mouths += 1
				# A paved point just inside each port must remain ordinary
				# roadway rather than a corner sidewalk or terrain collider.
				var pavement:Vector3 = wanted.low-Vector3(wanted.out.x,0.0,wanted.out.y)*0.30
				var ray:=PhysicsRayQueryParameters3D.create(pavement+Vector3.UP*0.45,pavement-Vector3.UP*0.3,1,[player.get_rid()])
				var hit:=map.get_world_3d().direct_space_state.intersect_ray(ray)
				road_sides+=1
				if not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface"):
					cleared+=1
	_check("Oxford has five physical corner returns including a recovered tight bend",live==5 and recovered>=1)
	_check("Oxford mouths agree with both approach strips (%d/10 exact, %.3f mm max, %d constrained)"%
		[mouths,widest_error*1000.0,narrow],mouths==10 and widest_error<.001 and narrow>=1)
	_check("exact emitted Oxford walking triangles have unobstructed collision (%d/%d)"%
		[exact_hits,exact_samples],exact_samples>20 and exact_hits==exact_samples)
	_check("walk solution does not cover the drivable side of any shared mouth (%d/%d)" %
		[cleared,road_sides], road_sides == 10 and cleared == road_sides)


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
