## Actual menu, Dev map pin, confirmation, worker prefetch, and landing physics.
extends "res://tools/verify_festquest_rochester.gd"

const Nav := preload("res://ff27/scripts/rochester/rochester_navigation.gd")


func _exercise() -> void:
	var tree := get_tree()
	var begin := Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-begin>90000:
			_check("real menu reaches Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var nav: CanvasLayer = map.get_node("RochesterNavigation")
	# Do not launch the independent full-city DOT audit while timing this
	# travel fixture. Its legacy uncancelled scan can extend Godot teardown;
	# production GL/physics, map input, loading and routing remain active.
	nav._minimap._audit_gate=Callable()
	nav._map_view._audit_gate=Callable()
	var player := MapContext.instance.player
	var controller := shell.get_node("OverworldController")
	for i: int in range(180):
		if not controller._booting and not controller._loading_screen.is_active():
			break
		await tree.process_frame
	await _key(KEY_B)
	_check("production build mode enables Dev travel",map.can_dev_fast_travel())
	get_viewport().notify_mouse_entered()
	if "--ordinary-curves" in OS.get_cmdline_user_args():
		await _travel(map,nav,player,Nav.GRAND_TETON_LABEL,Nav.GRAND_TETON_PILOT,false,false)
		await _travel(map,nav,player,Nav.AFFINITY_LABEL,Nav.AFFINITY_PILOT,false,false)
	elif "--sheppler-turnaround" in OS.get_cmdline_user_args():
		await _travel(map,nav,player,Nav.SHEPPLER_LABEL,Nav.SHEPPLER_PILOT,false,false)
	else:
		await _travel(map,nav,player,"Park Ave Playtest",Nav.PARK_AVENUE_PILOT,false)
		await _travel(map,nav,player,"I-490 Light Pilot",Nav.LIGHT_PILOT,true)
	tree.quit(0 if _fail==0 else 1)


func _travel(map:Node3D, nav:CanvasLayer, player:CharacterBody3D, label:String,
		destination:Vector2, upper:bool, require_cooked := true) -> void:
	var tree := get_tree()
	var start := Time.get_ticks_msec()
	var original := player.global_position
	var prior_ready: bool = map.ready_for_motion(Vector3(destination.x,0.0,destination.y))
	_check(label+" starts outside the resident ring",not prior_ready)
	await _key(KEY_M)
	nav._playtest_button.pressed.emit()
	_press(nav._playtest_choices,label)
	await tree.process_frame
	var view: Control = nav._map_view
	var point: Vector2 = view._to_view(destination)
	var hit: Dictionary = view._travel_at(point)
	_check(label+" marker resolves to the correct pin and altitude",
		not hit.is_empty() and hit.point==destination and bool(hit.upper)==upper)
	var click := view.get_global_transform_with_canvas()*point
	var viewport := get_viewport()
	var press := InputEventMouseButton.new()
	press.button_index=MOUSE_BUTTON_LEFT
	press.pressed=true
	press.position=click
	press.global_position=click
	press.button_mask=MOUSE_BUTTON_MASK_LEFT
	viewport.push_input(press,true)
	await tree.process_frame
	var release := press.duplicate() as InputEventMouseButton
	release.pressed=false
	release.button_mask=0
	viewport.push_input(release,true)
	await tree.process_frame
	_check(label+" icon opens confirmation without moving the player",
		nav._fast_travel_dialog.visible and player.global_position.distance_to(original)<0.06)
	if not nav._fast_travel_dialog.visible:
		return
	_press(nav._fast_travel_dialog,"Travel")
	var deadline := Time.get_ticks_msec()+35000
	while (nav._travel_busy or map._travel_pending) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	for _i: int in range(28):
		await tree.physics_frame
	var position := player.global_position
	var xy := Vector2(position.x,position.z)
	_check(label+" finishes within 3.2m and restores player control",
		xy.distance_to(destination)<3.2 and map.ready_for_motion(position)
		and player.is_input_enabled() and not nav.is_map_open() and not tree.paused)
	var landed := 0
	var bake := 0
	var center: Vector2i = map._tile_for(destination)
	for z: int in range(-1,2):
		for x: int in range(-1,2):
			var tile: Node3D = map._loaded.get(center+Vector2i(x,z))
			if not is_instance_valid(tile):
				continue
			landed+=1
			if tile.get_meta("rochester_ground_source","")=="baked":
				bake+=1
	if require_cooked:
		_check(label+" has all nine required tiles from the baked ground",landed==9 and bake==9)
	else:
		_check(label+" has all nine required tiles",landed==9)
	var exclude: Array[RID] = [player.get_rid()]
	var ray := PhysicsRayQueryParameters3D.create(position+Vector3.UP*0.4,
		Vector3(position.x,player.world_feet_y()-0.9,position.z),1,exclude)
	ray.hit_back_faces=false
	var floor := map.get_world_3d().direct_space_state.intersect_ray(ray)
	var grounded:=not floor.is_empty() and absf(player.world_feet_y()-floor.position.y)<0.27
	if upper:
		var lo: float = map._deck_height(xy,0.0,"S-590")
		_check(label+" lands on the actual upper road, not the underlying terrain",
			grounded and floor.collider.is_in_group("rochester_road_surface")
			and map.street_at(floor.position)=="I-490" and floor.position.y>lo+3.0)
	elif label in [Nav.GRAND_TETON_LABEL,Nav.AFFINITY_LABEL]:
		var street: String = "Grand Teton Street" if label==Nav.GRAND_TETON_LABEL else "Affinity Lane"
		_check(label+" lands on the named curved road",grounded and
			floor.collider.is_in_group("rochester_road_surface") and map.street_at(floor.position)==street)
	elif label==Nav.SHEPPLER_LABEL:
		_check(label+" traveler lands on the Sheppler Street road deck",grounded
			and floor.collider.is_in_group("rochester_road_surface")
			and map.street_at(floor.position)=="Sheppler Street")
	else:
		_check(label+" lands on an actual terrain or street collider",grounded
			and (floor.collider.is_in_group("rochester_road_surface") or floor.collider.is_in_group("rochester_ground_surface")))
	print("FQ_COOKED_PIN ",label," tile=",center," cold=",not prior_ready," baked=",bake,
		"/",landed," grounded=",grounded," move_ms=",Time.get_ticks_msec()-start)
