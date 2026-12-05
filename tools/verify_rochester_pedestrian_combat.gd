## Uses the real player's left-click path in the production Rochester scene.
## Only the lane coordinates for the otherwise normal ambient walker are fixed.
extends "res://tools/verify_festquest_rochester_ride_contacts.gd"

const StreetWalkers = preload("res://ff27/scripts/rochester/rochester_ambient_pedestrians.gd")
const StreetFight = preload("res://ff27/scripts/rochester/rochester_pedestrian_fight.gd")
var _test_actor:Dictionary
var _test_player:CharacterBody3D
var _capture_enabled:=false


func _exercise() -> void:
	var tree:=get_tree()
	# A heavy native redraw must not let several simulation ticks pass
	# between test observations. Leave game runtime defaults untouched.
	Engine.max_physics_steps_per_frame=1
	_capture_enabled=OS.get_environment("FQ_PEDESTRIAN_CAPTURE")=="1" and DisplayServer.get_name()!="headless"
	var boot:=Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()-boot>115000:
			_check("normal menus reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	_test_player=player
	var start:Vector3=map.get_node("Sedan").global_position
	var course:=Vector3(start.x,map.elevation_at(start.x,start.z)+21.0,start.z)
	var deck:=_make_surface(map,course,[Vector2(-18.0,0.0),Vector2(25.0,0.0)])
	if _capture_enabled:
		var visual:=MeshInstance3D.new()
		var plane:=PlaneMesh.new()
		plane.size=Vector2(16,43)
		visual.mesh=plane
		deck.add_child(visual)
		visual.position=Vector3(0,-0.003,-3.5)
	player.global_position=course+Vector3.UP*0.93
	player.velocity=Vector3.ZERO
	player.camera_gimbal.rotation=Vector3.ZERO
	player.camera_arm.rotation.x=0.0
	PlayerVitals.revive_full()
	Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	var walkers:=StreetWalkers.new()
	map.add_child(walkers)
	walkers.configure(null)
	walkers.register_walks(map,[PackedVector3Array([course-Vector3.RIGHT*4.0,course+Vector3.RIGHT*4.0])])
	walkers.tick(1.0/60.0,course)
	await _frames(6)
	if walkers._actors.is_empty():
		_check("normal actors registered on deterministic validation lane",false)
		tree.quit(1)
		return
	var a:Dictionary=walkers._actors.values()[0]
	_test_actor=a
	var person:Node3D=a.node
	var view:Node3D=a.view
	var animator:=view.get_node("StreetAnimation") as AnimationPlayer
	_check("actual downtown player and civilian start at 100 HP with shared Character Creator punches",
		PlayerVitals.current_health==100 and a.health==100.0 and animator.has_animation(HumanoidClipMap.PUNCH_JAB)
		and animator.has_animation(HumanoidClipMap.PUNCH_CROSS))
	_check("actual standing player and no equipped test weapon",player.can_receive_rochester_melee()
		and not player._melee._is_weapon_equipped())

	person.global_position=course+Vector3.FORWARD*5.0+Vector3.UP*0.02
	await _frames(2)
	await _click()
	await _frames(27)
	_check("real out-of-range left click is a miss, with no unprovoked aggro",
		a.health==100.0 and not a.has("fight") and PlayerVitals.current_health==100)

	person.global_position=course+Vector3.FORWARD*1.28+Vector3.UP*0.02
	var wall:=_wall(map,course+Vector3.FORWARD*0.65)
	await _frames(3)
	await _click()
	await _frames(26)
	_check("solid wall blocks the same otherwise overlapping left-click sphere",
		a.health==100.0 and not a.has("fight") and PlayerVitals.current_health==100)
	wall.queue_free()
	await _frames(3)
	await _click()
	for i in 40:
		if a.health<100.0:
			break
		await tree.physics_frame
	var tagged_at:=Engine.get_physics_frames()
	var fist:=OverworldMelee.FIST_BASE_DAMAGE
	print("FQ_COMBAT_CLICK hp=",a.health," stamina=",PlayerVitals.current_stamina,
		" player=",player.global_position," target=",person.global_position," pitch=",player._look_pitch(),
		" yaw=",player.player_model.rotation.y," mouse=",Input.mouse_mode)
	_check("one unarmed click damages the original capsule only once and starts retaliation",
		a.health==100.0-fist and a.has("fight") and a.view==view
		and walkers.render_stats().hostile==1 and is_instance_valid(a.get("health_bar")))
	if not a.has("fight"):
		tree.quit(1)
		return
	_check("the initial recoil leaves the player time to react",PlayerVitals.current_health==100)
	if _capture_enabled:
		await _capture("pedestrian-hit-and-aggro")
	var wound_up_at:=-1
	for i in 100:
		if not a.has("fight"):
			break
		if wound_up_at<0 and a.fight.windup_left>0.0:
			wound_up_at=Engine.get_physics_frames()
			if _capture_enabled:
				await _capture("pedestrian-counterattack-windup")
		if PlayerVitals.current_health<100:
			break
		await tree.physics_frame
	var landed_at:=Engine.get_physics_frames()
	var hz:=float(Engine.physics_ticks_per_second)
	print("FQ_PEDESTRIAN_RETALIATION player_hp=",PlayerVitals.current_health," total_s=",(landed_at-tagged_at)/hz,
		" windup_s=",(landed_at-wound_up_at)/hz," clip=",animator.current_animation)
	_check("civilian telegraphs with the shared punch animation and hits the player once",
		wound_up_at>=tagged_at and float(landed_at-wound_up_at)/hz>=StreetFight.WINDUP-2.0/hz
		and animator.current_animation in [HumanoidClipMap.PUNCH_JAB,HumanoidClipMap.PUNCH_CROSS]
		and PlayerVitals.current_health==100-fist)
	if _capture_enabled:
		await _capture("pedestrian-punches-back")
	var injured:=PlayerVitals.current_health
	var started_again:=false
	for i in 80:
		await tree.physics_frame
		if a.has("fight") and a.fight.windup_left>0.0:
			started_again=true
			break
	player.global_position=course+Vector3.RIGHT*3.0+Vector3.UP*0.93
	await _frames(19)
	_check("player leaves the next landed punch range during windup",started_again and PlayerVitals.current_health==injured)

	var old_position:=person.global_position
	await _frames(24)
	_check("civilian actually pursues the player on the collision surface",
		person.global_position.x>old_position.x+0.15 and absf(person.global_position.y-course.y)<0.06)
	player.global_position=course+Vector3.RIGHT*(StreetFight.LEASH+3.0)+Vector3.UP*0.93
	await _frames(6)
	_check("retaliation ends beyond its leash without swapping identity or healing the pedestrian",
		not a.has("fight") and walkers.render_stats().hostile==0 and a.health==100.0-fist
		and a.view==view and a.hitbox.impact_enabled)

	# Stage the same test actor at a pre-injured value to avoid thirty
	# repetitions of the identical hit transaction. The lethal hit is live.
	a.health=float(fist)
	person.global_position=course+Vector3.FORWARD*1.28+Vector3.UP*0.02
	player.global_position=course+Vector3.UP*0.93
	player.camera_gimbal.rotation=Vector3.ZERO
	player.camera_arm.rotation.x=0.0
	await _frames(3)
	await _click()
	await _frames(19)
	_check("lethal unarmed hit leaves the same avatar ragdolled at zero, with no standing melee capsule",
		a.health==0.0 and a.has("ragdoll") and not a.hitbox.impact_enabled and not a.has("fight") and a.view==view)
	await _click()
	await _frames(25)
	_check("dead pedestrian can't retaliate or receive a second knockdown",
		a.health==0.0 and PlayerVitals.current_health==injured and walkers.render_stats().ragdolls==1)
	if _capture_enabled:
		await _capture_living_recovery(map,course)
	tree.quit(0 if _fail==0 else 1)


func _capture_living_recovery(map:Node3D,course:Vector3) -> void:
	# A second ambient walker stays on the visible test deck; no recovery
	# state is set directly. Use the same production contact callbacks.
	var walkers:=StreetWalkers.new()
	map.add_child(walkers)
	walkers.configure(null)
	var area:=course+Vector3(2.4,0,2.0)
	walkers.register_walks(map,[PackedVector3Array([area-Vector3.FORWARD*1.7,area+Vector3.FORWARD*1.7])])
	walkers.tick(1.0/60.0,area)
	await _frames(3)
	if walkers._actors.is_empty():
		_check("native recovery actor exists",false)
		return
	var a:Dictionary=walkers._actors.values()[0]
	var person:Node3D=a.node
	var camera:=Camera3D.new()
	map.add_child(camera)
	camera.fov=46.0
	_frame_recovery(camera,person.global_position)
	camera.make_current()
	var contact:=person.global_position+Vector3.UP*0.85
	var accepted:bool=a.hitbox.receive_rochester_impact(contact,Vector3.FORWARD*5.0,5.0)
	var rise:=0
	for i in 390:
		await _frames(1)
		walkers.tick(1.0/60.0,area)
		if not is_instance_valid(a.get("ragdoll")):
			break
		if a.ragdoll.getting_up():
			rise+=1
			if rise==46:
				_frame_recovery(camera,person.global_position)
				await _capture("pedestrian-same-rig-get-up")
	print("FQ_NATIVE_GET_UP NPC accepted=",accepted," ticks=",rise," rearmed=",a.hitbox.impact_enabled)
	_check("native civilian takes contact, visibly rises, and re-arms its capsule",accepted and rise>=60 and a.hitbox.impact_enabled)
	walkers.queue_free()
	_test_player.global_position=course+Vector3.UP*0.93
	_test_player.velocity=Vector3.ZERO
	await _frames(3)
	_frame_recovery(camera,_test_player.global_position-Vector3.UP*0.93)
	accepted=_test_player.receive_rochester_impact(_test_player.global_position,Vector3.BACK*5.0,5.0)
	rise=0
	var held:=true
	for i in 390:
		await _frames(1)
		var recover:=_test_player.get_node_or_null("RochesterImpactRecovery")
		if not is_instance_valid(recover):
			break
		if recover.getting_up():
			rise+=1
			held=held and not _test_player.is_input_enabled()
			if rise==46:
				_frame_recovery(camera,_test_player.global_position-Vector3.UP*0.93)
				await _capture("player-same-rig-get-up")
	print("FQ_NATIVE_GET_UP player accepted=",accepted," ticks=",rise," held=",held," restored=",_test_player.is_input_enabled())
	_check("native player rises before controls return",accepted and rise>=60 and held and _test_player.is_input_enabled())


func _frame_recovery(camera:Camera3D,at:Vector3) -> void:
	camera.global_position=at+Vector3(-3.4,2.15,2.55)
	camera.look_at(at+Vector3.UP*0.64)


func _process(dt: float) -> void:
	# The production tick does this while updating the sidewalk path. Preserve
	# test coordinates while advancing the same Character Creator pose.
	if _test_actor.has("fight"):
		_test_actor.view.update_gait(_test_actor.fight.walking,dt,1.0)


func _click() -> void:
	# Headless has no keyboard focus or capturable pointer. Feed that one case
	# through the real hand press/release seam; native runs receive mouse events.
	if DisplayServer.get_name()=="headless":
		_test_player._face_camera_forward()
		_test_player._hand_right.on_press()
		await _frames(1)
		_test_player._hand_right.on_release()
		return
	var down:=InputEventMouseButton.new()
	down.button_index=MOUSE_BUTTON_LEFT
	down.pressed=true
	Input.parse_input_event(down)
	await _frames(1)
	var up:=InputEventMouseButton.new()
	up.button_index=MOUSE_BUTTON_LEFT
	up.pressed=false
	Input.parse_input_event(up)


func _capture(label: String) -> void:
	if DisplayServer.get_name()=="headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/"+label+".png")


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
		await get_tree().process_frame


func _wall(map: Node3D, at: Vector3)->StaticBody3D:
	var wall:=StaticBody3D.new()
	var geometry:=BoxShape3D.new()
	geometry.size=Vector3(2,2.1,0.16)
	var collision:=CollisionShape3D.new()
	collision.shape=geometry
	wall.add_child(collision)
	map.add_child(wall)
	wall.global_position=at+Vector3.UP*1.05
	return wall
