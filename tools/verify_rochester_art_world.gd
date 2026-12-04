## Exercises the environment's assembled nodes through the shipping entry, not
## a manually built texture or asset showcase.
extends "res://tools/verify_festquest_rochester.gd"

func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot>75_000:
			_check("shipping menu enters the art-upgraded world",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	_check("shipping entry opens the Rochester world with both test rides",map.has_node("Sedan") and map.has_node("Motorcycle"))
	await _inspect(map,player,Vector2(-119.7,-265.8),"West Main")
	await _inspect(map,player,Vector2(2120,403),"Park/Oxford")
	tree.quit(int(_fail>0))

func _inspect(map:Node3D,player:CharacterBody3D,point:Vector2,label:String)->void:
	var tile: Vector2i = map._tile_for(point)
	var ground: float = map.elevation_at(point.x,point.y)
	player.global_position=Vector3(point.x,ground+1.5,point.y)
	for i in range(500):
		await get_tree().process_frame
		if map._center==tile and map._queue.is_empty() and i>3:
			break
	var cell: Node3D=map._loaded.get(tile)
	_check(label+" streamed via production tile loading",is_instance_valid(cell))
	if not is_instance_valid(cell):
		return
	var greenery: Node3D=cell.get_node_or_null("RochesterGreenery")
	var n := 0
	var kinds := {}
	if is_instance_valid(greenery):
		for row: Dictionary in greenery.get_meta("placements",[]):
			if not is_finite(row.y):
				continue
			n+=1
			kinds[row.kind]=true
	_check(label+" populated with bounded, varied foliage in the streamed cell",n>=4 and n<=36 and kinds.size()>=2)
	var lot_cells := 0
	var massing_cells := 0
	var checked_landing := false
	var all_reserved := true
	for id: Vector2i in map._loaded:
		var near: Node3D=map._loaded[id]
		lot_cells+=int(near.has_node("RochesterBuildingShells"))
		var mass := near.get_node_or_null("RochesterLegacyCityBlocks") as GeometryInstance3D
		var mesh: Mesh = mass.multimesh.mesh if mass is MultiMeshInstance3D else (mass.mesh if mass is MeshInstance3D else null)
		if mesh!=null and mesh.get_surface_count()==1:
			massing_cells+=1
			var forms: Array = mass.get_meta("authored_blocks",[])
			if not forms.is_empty():
				var form: Transform3D = forms[0]
				var point_on_roof := mass.to_global(form.origin)
				checked_landing = true
				all_reserved = all_reserved and not map.dev_landing_visual_clear(Vector2(point_on_roof.x,point_on_roof.z),0.35)
	_check(label+" has lot-authored buildings, and downtown background uses batch meshes",
		lot_cells>0 and (label!="West Main" or massing_cells>0))
	if label=="West Main":
		_check("developer landing still reserves the merged background building footprints",checked_landing and all_reserved)
