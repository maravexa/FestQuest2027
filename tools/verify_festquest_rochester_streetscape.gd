## Real prepared West Main/Fitzhugh tile, footpath support, and end isolation.
extends "res://tools/verify_festquest_rochester.gd"

const Patch = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const Street = preload("res://ff27/scripts/roads/rochester_streetscape.gd")


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot > 45_000:
			_check("production menu reaches Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var cell: Node3D = map._loaded.get(Patch.TILE)
	var baked: Dictionary = map._west_main_streetscape
	_check("production Rochester bakes four sidewalk corners at West Main and Fitzhugh",
		baked.get("corners",0) == 4 and is_instance_valid(cell) and cell.has_node("RochesterSidewalkCollider"))
	if baked.is_empty() or not is_instance_valid(cell):
		tree.quit(1)
		return
	var curb: MeshInstance3D = cell.get_node("RochesterCurbs")
	_check("curbs have physical-looking vertical depth but no blocking wall collider",
		curb.mesh.get_aabb().size.y > 0.26 and curb.get_child_count() == 0)
	var sidewalk: MeshInstance3D = cell.get_node("RochesterSidewalk")
	var sidewalk_mat := sidewalk.material_override as ShaderMaterial
	var curb_mat := curb.material_override as ShaderMaterial
	var shoulder: ShaderMaterial = cell.get_node("RochesterSidewalkGradeJoin").material_override
	var terrain: ShaderMaterial = cell.get_node("RochesterGround").material_override
	var grass: Texture2D = terrain.get_shader_parameter("grass_color")
	var soil: Texture2D = terrain.get_shader_parameter("dirt_color")
	var concrete: Texture2D = sidewalk_mat.get_shader_parameter("scan")
	var sidewalk_mesh: ArrayMesh = cell.get_node("RochesterSidewalk").mesh
	var uvs: PackedVector2Array = sidewalk_mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	_check("walks/curbs use explicit road-relative metres with the unjointed scan; rear ground joins share the terrain finish",
		uvs.size() > 20 and sidewalk_mat.shader == curb.material_override.shader
		and curb.material_override.get_shader_parameter("scan") == concrete and concrete.resource_path.ends_with("smooth_concrete_floor.webp")
		and shoulder == terrain)
	var arrays := sidewalk_mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var aligned := 0
	for i in range(0,indices.size(),3):
		var a := indices[i]
		var b := indices[i+1]
		var c := indices[i+2]
		var ab := Vector2(points[b].x-points[a].x,points[b].z-points[a].z)
		var ac := Vector2(points[c].x-points[a].x,points[c].z-points[a].z)
		for arm: Dictionary in baked.arms:
			var auv := Vector2(ab.dot(arm.right),ab.dot(arm.dir))
			var cuv := Vector2(ac.dot(arm.right),ac.dot(arm.dir))
			if (uvs[b]-uvs[a]).distance_to(auv) < 0.001 and (uvs[c]-uvs[a]).distance_to(cuv) < 0.001:
				aligned += 1
				break
	_check("sidewalk joints use one road-aligned metre frame per triangle (%d / %d)" %
		[aligned,indices.size()/3], aligned > 0 and aligned == indices.size()/3)
	_check("resident ground and skirt share the grass/soil material; far terrain stays untextured",
		terrain == cell.get_node("RochesterTerrainSkirt").material_override
		and map.get_node("RochesterDistantTerrain").get_child(0).material_override != terrain)
	for texture: Texture2D in [concrete, grass, soil]:
		_check("1024-square texture has GPU mipmaps: " + texture.resource_path.get_file(),
			texture.get_size() == Vector2(1024,1024) and texture.get_image().has_mipmaps())
	var walk: StaticBody3D = cell.get_node("RochesterSidewalkCollider")
	var top: ConcavePolygonShape3D = walk.get_child(0).shape
	var contact_count: int = baked.walks.size()+baked.shoulders.size()+baked.curb_grades.size()
	_check("one top-only sidewalk collision body contains sidewalks and graded shoulders",
		not top.backface_collision and top.get_faces().size() == contact_count
		and walk.is_in_group("rochester_ground_surface") and walk.is_in_group("rochester_sidewalk_surface"))
	var visible_triangles := 0
	for part in ["walks","curbs","shoulders","scoring","crossings"]:
		visible_triangles += int(baked[part].size())/3
	_check("one tile adds only %d local triangles, with four facet-aligned painted crosswalks" % visible_triangles,
		visible_triangles <= 3200 and baked.crossing_layouts.size()==4 and baked.crossings.size()>4*9*6)
	_check("crosswalks are a paint layer and never a separate driving surface",
		cell.get_node("RochesterCrosswalks").get_child_count() == 0)
	await tree.physics_frame
	await tree.physics_frame
	var supported := 0
	var ramp_supported:=0
	var out_of_profile:=0
	var road_supported := 0
	var shoulders_supported := 0
	var cut_depth_min := INF
	var cut_depth_max := -INF
	var curb_ground_delta := 0.0
	var curb_ground_count := 0
	var least_rise := INF
	var greatest_rise := -INF
	var outer_corners := 0
	for arm: Dictionary in baked.arms:
		var along: Vector2 = arm.dir
		var right: Vector2 = arm.right
		var center: Vector2 = arm.point+along*6.0
		var deck: float = map._deck_height(center,0.0,arm.route)
		var asphalt := _ray(map,center,deck)
		road_supported += int(not asphalt.is_empty() and asphalt.collider.is_in_group("rochester_road_surface"))
		if not asphalt.is_empty():
			var depth: float = map.elevation_at(center.x,center.y)-asphalt.position.y
			cut_depth_min = minf(cut_depth_min,depth)
			cut_depth_max = maxf(cut_depth_max,depth)
		for side in [-1.0,1.0]:
			var path_start: float = arm.corner_left if side < 0.0 else arm.corner_right
			for advance in [0.5,1.9,4.25,7.1,11.0]:
				var p: Vector2 = arm.point+along*(path_start+advance)
				var height: float = map._deck_height(p,0.0,arm.route)
				var sidewalk_hit := _ray(map,p+right*side*(Street.VEHICLE_HALF_WIDTH_M+0.8),height)
				if not sidewalk_hit.is_empty() and sidewalk_hit.collider.is_in_group("rochester_sidewalk_surface"):
					supported += 1
					var expected:=Street.ramp_lip(path_start+advance,path_start)
					var actual:float=sidewalk_hit.position.y-height
					ramp_supported+=int(expected<0.085 and actual<0.095)
					out_of_profile+=int(absf(actual-expected)>0.055)
					least_rise = minf(least_rise,sidewalk_hit.position.y-height)
					greatest_rise = maxf(greatest_rise,sidewalk_hit.position.y-height)
			var skirt := _ray(map,center+right*side*(Street.VEHICLE_HALF_WIDTH_M+2.35),deck)
			shoulders_supported += int(not skirt.is_empty() and skirt.collider.is_in_group("rochester_ground_surface"))
			var rim := _ray(map,center+right*side*(Street.VEHICLE_HALF_WIDTH_M+1.92),deck)
			if not skirt.is_empty() and not rim.is_empty():
				curb_ground_count += 1
				curb_ground_delta = maxf(curb_ground_delta,absf(rim.position.y-skirt.position.y))
			var base: Vector2 = arm.point+along*(path_start+0.28)
			var near_y: float = map._deck_height(base,0.0,arm.route)
			var near := _ray(map,base+right*side*(Street.VEHICLE_HALF_WIDTH_M+1.2),near_y)
			outer_corners += int(not near.is_empty() and near.collider.is_in_group("rochester_sidewalk_surface"))
	_check("all 40 sampled footpath points support walking with %.3f to %.3f m rise" % [least_rise,greatest_rise],
		supported == 40 and ramp_supported>=4 and out_of_profile==0 and least_rise>=0.008 and greatest_rise<0.22)
	_check("eight near-corner footpath ports and all four asphalt arms have separate solid support",
		outer_corners == 8 and road_supported == 4)
	_check("graded shoulders connect to supported walkable terrain at every sampled side", shoulders_supported == 8)
	_check("four West Main approaches sit %.2f–%.2f m below the source terrain" % [cut_depth_min,cut_depth_max],
		cut_depth_min>0.12 and cut_depth_max<0.40)
	_check("eight curb backs meet adjacent ground within %.2f m over 0.43 m" % curb_ground_delta,
		curb_ground_count==8 and curb_ground_delta<0.17)
	var freeway := Vector2(5296.48,1229.01)
	_check("street cut does not apply to either protected I-490/S-590 carriageway",
		is_zero_approx(map._grade.cut_at(freeway,1.0,"I-490")) and
		is_zero_approx(map._grade.cut_at(freeway,0.0,"S-590")))
	var pilot_tiles := 0
	for tile: Vector2i in map._loaded:
		pilot_tiles += int(map._loaded[tile].has_node("RochesterSidewalk"))
	_check("only the one West Main pilot cell carries the new component", pilot_tiles == 1)
	await _capture(map,shell)
	tree.quit(0 if _fail == 0 else 1)


func _ray(map: Node3D, point: Vector2, height: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(point.x,height+1.0,point.y),
		Vector3(point.x,height-1.1,point.y),1,[MapContext.instance.player.get_rid(),map.get_node("Sedan").get_rid(),map.get_node("Motorcycle").get_rid()])
	return map.get_world_3d().direct_space_state.intersect_ray(q)


func _capture(map: Node3D, shell: Node) -> void:
	if OS.get_environment("FQ_STREETSCAPE_CAPTURE") != "1":
		return
	var controller := shell.get_node("OverworldController")
	for i in range(180):
		if not controller._booting and not controller._loading_screen.is_active():
			break
		await get_tree().process_frame
	var camera := Camera3D.new()
	camera.fov = 64.0
	map.add_child(camera)
	camera.position = Vector3(-105.0,map.elevation_at(-105.0,-272.5)+2.6,-272.5)
	camera.look_at(Vector3(-83.0,map.elevation_at(-83.0,-283.0)+0.7,-283.0))
	camera.make_current()
	for i in range(8):
		await RenderingServer.frame_post_draw
	var shot := get_viewport().get_texture().get_image()
	_check("streetscape captured from the actual West Main map at " + str(shot.get_size()),
		shot.save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/west-main-streetscape.png") == OK)
