## Production menu, actual player velocity, the existing map modal/mount, and
## compact readout presentation. Run in an isolated profile.
extends "res://tools/verify_festquest_rochester.gd"

func _exercise()->void:
	var tree:=get_tree()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:MapRouter=shell.get_node("MapRouter")
	var start:=Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester" or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()-start>65_000:
			_check("normal menus enter Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var card:PanelContainer=map._drive_readout
	for i in range(20):
		await tree.physics_frame
	map._update_drive_hud(player)
	_check("on-foot MPH appears at idle; no road limit or cruise row",card.visible
		and card.actual.text=="0.0 MPH" and card.vehicle_name.text=="On Foot"
		and not card._signpost.visible and not card._cruise.visible and not card._help.visible)
	Input.action_press("move_forward")
	for i in range(26):
		await tree.physics_frame
	map._update_drive_hud(player)
	var observed:=Vector2(player.get_real_velocity().x,player.get_real_velocity().z).length()*3600.0/1609.344
	_check("readout matches real horizontal walking speed to one decimal",observed>1.0 and observed<4.0
		and card.actual.text=="%.1f MPH"%observed)
	await _screenshot("walking.png")
	Input.action_release("move_forward")
	_check("map opens from ordinary controls",map.open_rochester_map())
	map._update_drive_hud(player)
	_check("open map suppresses movement HUD",not card.visible)
	map._navigation.close_map()
	await tree.process_frame
	await tree.process_frame
	var ride:CharacterBody3D=map.get_node("Sedan")
	player.global_position=ride.global_position+Vector3(2.3,1.4,0.0)
	await tree.physics_frame
	await _action("interact")
	await tree.process_frame
	_check("actual E mounts the sedan after the map closes",ride.driver==player and map._occupied==ride)
	if ride.driver!=player:
		tree.quit(1)
		return
	map._update_drive_hud(player)
	_check("mount replaces the walking display with the regular vehicle panel",card.visible
		and card.vehicle_name.text=="Sedan" and card._signpost.visible
		and card.limit_caption.text=="DEFAULT LIMIT" and card._help.visible)
	_check("cruise hint exposes the configured action",card._help.text.contains(
		KeybindManager.get_key_label(&"rochester_cruise_cap")+" cap"))
	var parking:Transform3D=ride.global_transform
	await _action("rochester_cruise_cap")
	map._update_drive_hud(player)
	_check("cruise uses the local road default without relabeling it posted",
		card._cruise.visible and card._cruise.text=="Cruise cap: 30 MPH" and card.limit_value.text=="25 MPH")
	var signed_point:=_mid_of_road_id(map,"437632775")
	ride.global_position=signed_point+Vector3.UP*0.38
	player.global_position=ride.global_position+Vector3.UP*1.0
	await tree.physics_frame
	map._update_drive_hud(player)
	_check("actual posted road lookup drives the active cap badge",card._cruise.visible
		and card.limit_value.text=="40 MPH" and card._cruise.text=="Cruise cap: 45 MPH"
		and card.actual.text!="45 MPH")
	if OS.get_environment("FQ_NATIVE_MOVEMENT_HUD")=="1":
		for i in range(200):
			await tree.process_frame
			if i>=10 and map.ready_for_motion(ride.global_position):
				break
		await _screenshot("cruise.png")
	ride.global_transform=parking
	player.global_position=ride.global_position+Vector3.UP*1.0
	# The teleport samples the real posted segment, so let the parked car and
	# its warm collision tiles settle again before testing a legitimate exit.
	for i in range(180):
		await tree.physics_frame
		if i>=8 and ride.is_on_floor() and not ride._crest_airborne:
			break
	await _action("interact")
	await tree.process_frame
	_check("E exits the parked sedan",ride.driver==null and map._occupied==null)
	map._update_drive_hud(player)
	_check("dismount returns to compact on-foot HUD without stale limit or cruise",
		card.visible and card.vehicle_name.text=="On Foot" and not card._cruise.visible and not card._signpost.visible)	
	tree.quit(0 if _fail==0 else 1)


func _screenshot(name: String)->void:
	if OS.get_environment("FQ_NATIVE_MOVEMENT_HUD")!="1":
		return
	for i in range(2):
		await RenderingServer.frame_post_draw
	var p:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	_check(name+" actual production viewport captured",
		get_viewport().get_texture().get_image().save_png(p+"/"+name)==OK)
