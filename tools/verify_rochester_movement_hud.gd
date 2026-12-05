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
		and card.actual.text=="0.0 MPH" and card.vehicle_name.text=="Walk"
		and not card._signpost.visible and not card._cruise.visible and not card._help.visible)
	Input.action_press("move_forward")
	for i in range(26):
		await tree.physics_frame
	map._update_drive_hud(player)
	var observed:=Vector2(player.get_real_velocity().x,player.get_real_velocity().z).length()*3600.0/1609.344
	_check("actual walk is 3 MPH and HUD matches live travel (%.2f)" % observed,absf(observed-3.0)<0.30
		and card.actual.text=="%.1f MPH"%observed)
	await _screenshot("walking.png")
	Input.action_release("move_forward")
	await _verify_gait_and_chrome(shell.get_node("OverworldController"),map,player,card)
	_check("map opens from ordinary controls",map.open_rochester_map())
	map._update_drive_hud(player)
	_check("open map suppresses movement HUD",not card.visible)
	map._navigation.close_map()
	await tree.process_frame
	await tree.process_frame
	var ride:CharacterBody3D=map.get_node("Sedan")
	player.global_position=ride.to_global(Vector3(-1.55,0.56,0.18))
	await tree.physics_frame
	await _action("interact")
	await tree.process_frame
	for step in range(280):
		if not ride.is_access_transition():
			break
		await tree.physics_frame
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
	for step in range(280):
		if not ride.is_access_transition():
			break
		await tree.physics_frame
	_check("E exits the parked sedan",ride.driver==null and map._occupied==null)
	map._update_drive_hud(player)
	_check("dismount returns to compact on-foot HUD without stale limit or cruise",
		card.visible and card.vehicle_name.text=="Walk" and not card._cruise.visible and not card._signpost.visible)
	tree.quit(0 if _fail==0 else 1)


func _verify_gait_and_chrome(controller: Node, map: Node3D, player: CharacterBody3D, card: PanelContainer) -> void:
	var tree := get_tree()
	var start := player.global_position
	var start_basis: Basis=player.camera_gimbal.basis
	_check("default gait action is Shift",KeybindManager.get_keycode(&"sprint")==KEY_SHIFT)
	_emit_gait_key(KEY_SHIFT,true)
	_emit_gait_key(KEY_SHIFT,false)
	_check("a Shift tap latches Jog",player.on_foot_gait_name()=="Jog")
	Input.action_press("move_forward")
	await _await_gait_ticks(22)
	map._update_drive_hud(player)
	var jog_mph: float = player.on_foot_speed_mps()*3600.0/1609.344
	_check("actual jog is 9 MPH and HUD names it (%.2f)" % jog_mph,
		absf(jog_mph-9.0)<0.35 and card.vehicle_name.text=="Jog")
	_emit_gait_key(KEY_SHIFT,true)
	await tree.create_timer(0.32).timeout
	await _await_gait_ticks(14)
	map._update_drive_hud(player)
	var sprint_mph: float = player.on_foot_speed_mps()*3600.0/1609.344
	_check("actual held sprint is 15 MPH and HUD names it (%.2f)" % sprint_mph,
		absf(sprint_mph-15.0)<0.45 and card.vehicle_name.text=="Sprint")
	_emit_gait_key(KEY_SHIFT,false)
	await _await_gait_ticks(12)
	_check("releasing sprint returns to latched Jog without a tap toggle",player.on_foot_gait_name()=="Jog")
	Input.action_release("move_forward")
	player.global_position=start
	player.camera_gimbal.basis=start_basis
	player.velocity=Vector3.ZERO
	await _await_gait_ticks(8)

	_emit_gait_key(KEY_SHIFT,true)
	controller._open_pause()
	var menu: OverworldPauseMenu=controller._pause_menu
	var frame: StyleBoxFlat=menu._frame.get_theme_stylebox("panel")
	_check("real Overworld pause uses cyan frame and heading",tree.paused and menu.visible
		and frame.border_color==OverworldPauseMenu.OVERWORLD_ACCENT
		and menu._title.get_theme_color("font_color")==OverworldPauseMenu.OVERWORLD_ACCENT)
	await _screenshot("overworld-pause.png")
	# The same packed shell serves the hosted VR games. Reopen the same panel
	# with the VR flag and prove the accent is reset, not globally mutated.
	menu.popup(false,true)
	frame=menu._frame.get_theme_stylebox("panel")
	_check("reused hosted VR pause keeps gold and Return to Overworld",
		frame.border_color==MenuStyle.POPUP_BORDER_GOLD and menu._leave_vr_button.visible)
	controller._on_pause_resume()
	_emit_gait_key(KEY_SHIFT,false)
	_check("pause interrupts the gesture without toggling pace",player.on_foot_gait_name()=="Jog")

	_emit_gait_key(KEY_SHIFT,true)
	KeybindManager.rebind(&"sprint",KEY_F11)
	_emit_gait_key(KEY_SHIFT,false)
	_check("rebind while Shift down does not toggle pace",player.on_foot_gait_name()=="Jog")
	_emit_gait_key(KEY_F11,true)
	_emit_gait_key(KEY_F11,false)
	_check("the rebound action taps back to Walk",player.on_foot_gait_name()=="Walk")
	KeybindManager.reset_action(&"sprint")
	map._update_drive_hud(player)
	_check("Walk HUD follows selected pace after rebinding",card.vehicle_name.text=="Walk")


func _emit_gait_key(key: Key, down: bool) -> void:
	var event:=InputEventKey.new()
	event.keycode=key
	event.physical_keycode=key
	event.shift_pressed=key==KEY_SHIFT and down
	event.pressed=down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _await_gait_ticks(count: int) -> void:
	for i in range(count):
		await get_tree().physics_frame


func _screenshot(name: String)->void:
	if OS.get_environment("FQ_NATIVE_MOVEMENT_HUD")!="1":
		return
	for i in range(2):
		await RenderingServer.frame_post_draw
	var p:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	_check(name+" actual production viewport captured",
		get_viewport().get_texture().get_image().save_png(p+"/"+name)==OK)
