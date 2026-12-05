## Real Character Creator rigs, physical capsules and native articulated simulation.
extends Node3D

const Walkers := preload("res://ff27/scripts/rochester/rochester_ambient_pedestrians.gd")
const Hitbox := preload("res://ff27/scripts/rochester/rochester_pedestrian_hitbox.gd")
const Ragdoll := preload("res://ff27/scripts/rochester/rochester_humanoid_ragdoll.gd")
const Player := preload("res://ff27/scripts/player_controller.gd")
var _fail := 0


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	_fail += int(not ok)


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame
		await get_tree().process_frame


func _run() -> void:
	var floor := StaticBody3D.new()
	var base := CollisionShape3D.new()
	var plane := BoxShape3D.new()
	plane.size = Vector3(64,0.4,64)
	base.shape = plane
	floor.add_child(base)
	add_child(floor)
	floor.position.y = -0.2
	var walkers := Walkers.new()
	add_child(walkers)
	walkers.configure(null)
	var path := PackedVector3Array([Vector3(-8,0,0),Vector3(8,0,0)])
	walkers.register_walks(self,[path])
	walkers.tick(1.0/60.0,Vector3.ZERO)
	await _step(4)
	if walkers._actors.is_empty():
		_check("existing sidewalk walker spawned",false)
		get_tree().quit(1)
		return
	var a: Dictionary = walkers._actors.values()[0]
	var actor: Node3D = a.node
	var center := actor.global_position+Vector3.UP*0.8
	var physics := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(center-Vector3.FORWARD,center+Vector3.FORWARD,Hitbox.LAYER)
	var traced := physics.intersect_ray(ray)
	_check("rendered pedestrian has a real dedicated PhysicsBody3D capsule",
		a.hitbox is AnimatableBody3D and traced.get("collider")==a.hitbox)
	_check("graze leaves health and collision unchanged",
		not a.hitbox.receive_rochester_impact(center,Vector3(0,0,1),1.2) and a.health==100.0)
	var debris := RigidBody3D.new()
	debris.collision_layer = 0
	debris.collision_mask = Hitbox.LAYER
	debris.contact_monitor = true
	debris.max_contacts_reported = 3
	debris.continuous_cd = true
	var proxy := CollisionShape3D.new()
	var tip := SphereShape3D.new()
	tip.radius = 0.21
	proxy.shape = tip
	debris.add_child(proxy)
	debris.position = center+Vector3(0.0,0.45,-1.2)
	debris.linear_velocity = Vector3(0.0,-1.4,9.0)
	debris.body_entered.connect(func(contact: Node) -> void:
		if contact.has_method("receive_rochester_impact"):
			contact.call_deferred("receive_rochester_impact",center,Vector3(0.0,-1.4,9.0),9.0))
	add_child(debris)
	for i in 30:
		if a.has("ragdoll"):
			break
		await get_tree().physics_frame
	debris.queue_free()
	_check("falling rigid prop contact knocks down the original rig and latches damage once",
		a.has("ragdoll") and a.health<100.0 and not a.hitbox.receive_rochester_impact(center,Vector3(0,0,9.0),9.0)
		and walkers.render_stats().impacts==1)
	if not a.has("ragdoll"):
		get_tree().quit(1)
		return
	var rag := a.ragdoll as Node
	await _step(6)
	var keys: Dictionary = {}
	for b: PhysicalBone3D in rag._bones:
		keys[b.get_bone_id()] = b.is_simulating_physics()
	_check("11 independently simulated, correctly mapped limbs reuse the same Character Creator view",
		keys.size()==11 and not keys.has(-1) and not keys.values().has(false) and a.view.get_parent()==actor)
	var first: Vector3 = rag.core_position()
	var upper := rag._bones[0] as PhysicalBone3D
	var calf := rag._bones.back() as PhysicalBone3D
	var skeleton := rag._rig as Skeleton3D
	var visual := {"max_error":0.0,"count":0,"first":Vector3.INF,"last":Vector3.INF}
	var capture_skinned_pose := func() -> void:
		var pelvis_id := upper.get_bone_id()
		var render_pose := skeleton.global_transform*skeleton.get_bone_global_pose(pelvis_id)
		var simulation_pose := upper.global_transform*upper.body_offset.affine_inverse()
		if not (visual.first as Vector3).is_finite():
			visual.first = render_pose.origin
		visual.last = render_pose.origin
		visual.count += 1
		visual.max_error = maxf(float(visual.max_error),render_pose.origin.distance_to(simulation_pose.origin))
	skeleton.skeleton_updated.connect(capture_skinned_pose)
	var limb_basis := upper.global_basis.orthonormalized().inverse()*calf.global_basis.orthonormalized()
	await _step(105)
	var last: Vector3 = rag.core_position()
	var pose_motion := limb_basis.get_rotation_quaternion().angle_to((upper.global_basis.orthonormalized().inverse()*calf.global_basis.orthonormalized()).get_rotation_quaternion())
	skeleton.skeleton_updated.disconnect(capture_skinned_pose)
	print("Skinned pelvis follows simulation samples=%d max_error=%.3f" % [visual.count,visual.max_error])
	_check("final skinned pose follows simulated bones; cloth is not left in the standing pose",
		visual.count>=18 and (visual.first as Vector3).distance_to(visual.last)>0.6 and visual.max_error<0.15)
	var minimum := INF
	for bone: PhysicalBone3D in rag._bones:
		minimum = minf(minimum,bone.global_position.y)
	print("NPC torso first=%s settled=%s articulation=%.3f min_y=%.3f" % [first,last,pose_motion,minimum])
	_check("impact travels forward and articulated body stays above the physical surface",
		last.z>first.z+0.12 and last.y<first.y-0.28 and minimum>-0.08 and pose_motion>0.05)
	var npc_rising:=0
	var npc_still_disabled:=true
	var npc_used_clip:=false
	var npc_previous:=last
	var npc_max_step:=0.0
	var npc_pose_events:=0
	var npc_min_pelvis:=INF
	var npc_max_pelvis:=-INF
	for i in 360:
		walkers.tick(1.0/60.0,Vector3.ZERO)
		await get_tree().physics_frame
		if not is_instance_valid(rag):
			break
		if rag.getting_up():
			npc_rising+=1
			npc_still_disabled=npc_still_disabled and not a.hitbox.impact_enabled
			npc_used_clip=npc_used_clip or a.view.get_node("StreetAnimation").assigned_animation==HumanoidClipMap.GET_UP
			var body_now:Vector3=actor.global_position
			if npc_pose_events>1:
				npc_max_step=maxf(npc_max_step,body_now.distance_to(npc_previous))
			npc_previous=body_now
			var up_pos:float=a.view.get_node("StreetAnimation").current_animation_position
			npc_min_pelvis=minf(npc_min_pelvis,up_pos)
			npc_max_pelvis=maxf(npc_max_pelvis,up_pos)
			npc_pose_events+=1
	print("FQ_GET_UP_NPC ticks=",npc_rising," clip_span=",npc_max_pelvis-npc_min_pelvis," max_root_step=",npc_max_step)
	_check("NPC visibly plays the retargeted get-up before rearming standing collision",
		npc_rising>=50 and npc_used_clip and npc_still_disabled and npc_max_pelvis-npc_min_pelvis>0.5 and npc_max_step<0.27)
	_check("existing avatar and route resume, health damage remains, and contact is rearmed",
		not a.has("ragdoll") and a.hitbox.impact_enabled and a.health<100.0 and a.view.get_parent()==actor)

	var rider := CharacterBody3D.new()
	var standing := CollisionShape3D.new()
	var body := CapsuleShape3D.new()
	body.radius = 0.3
	body.height = 1.8
	standing.shape = body
	rider.add_child(standing)
	var model := Node3D.new()
	model.name = "PlayerModel"
	rider.add_child(model)
	add_child(rider)
	rider.position = Vector3(-4.0,1.3,4.0)
	var animator := PlayerAvatar.build_entry(model,CharacterRoster.get_builtin(&"makehuman"))
	PlayerAvatar.apply_loadout(model,{EquipmentData.Slot.ARMOR:"mh_toigo_basic_tucked_t_shirt",
		EquipmentData.Slot.LEGS:"mh_cortu_cargo_pants",EquipmentData.Slot.FEET:"mh_toigo_ankle_boots_male"})
	var clothes := model.find_children("CharOutfit_*","Node",true,false)
	await _step(3)
	_check("ejection ragdolls real avatar and holds player collision during recovery",
		is_instance_valid(animator) and Ragdoll.start_rider(rider,Vector3(4.0,1.7,0.0))
		and rider.collision_layer==0 and rider.collision_mask==0)
	await _step(24)
	_check("player root follows the ejected avatar without keeping the bike attached",rider.global_position.x>-3.65)
	var rider_rising:=0
	var rider_used_clip:=false
	var rider_still_disabled:=true
	var rider_max_step:=0.0
	var rider_previous:=rider.global_position
	var rider_clip_min:=INF
	var rider_clip_max:=-INF
	for i in 345:
		await _step(1)
		var recovery:=rider.get_node_or_null("RochesterImpactRecovery")
		if not is_instance_valid(recovery):
			break
		if recovery.getting_up():
			rider_rising+=1
			rider_still_disabled=rider_still_disabled and rider.collision_layer==0 and rider.collision_mask==0
			rider_used_clip=rider_used_clip or String(animator.get_player().assigned_animation).to_lower().contains("laytoidle")
			var at:Vector3=rider.global_position
			rider_max_step=maxf(rider_max_step,at.distance_to(rider_previous))
			var clip_pos:=animator.get_player().current_animation_position
			rider_clip_min=minf(rider_clip_min,clip_pos)
			rider_clip_max=maxf(rider_clip_max,clip_pos)
		rider_previous=rider.global_position
	print("FQ_GET_UP_RIDER ticks=",rider_rising," clip_span=",rider_clip_max-rider_clip_min," max_root_step=",rider_max_step)
	_check("rider visibly plays the same get-up with no single-frame reposition or early collision",
		rider_rising>=50 and rider_used_clip and rider_still_disabled and rider_clip_max-rider_clip_min>0.5 and rider_max_step<0.27)
	print("Rider final ",rider.global_position," layer ",rider.collision_layer," fitted pieces ",clothes.size())
	_check("rider returns to a valid standing rest point with the same capsule and wardrobe",
		not rider.has_node("RochesterImpactRecovery") and rider.collision_layer==1 and rider.collision_mask==1
		and rider.global_position.y>0.85 and rider.global_position.y<1.34 and rider.global_position.x>-3.45
		and is_instance_valid(animator) and clothes.size()>=3 and clothes==model.find_children("CharOutfit_*","Node",true,false))
	await _verify_player_receiver()
	get_tree().quit(1 if _fail>0 else 0)


func _verify_player_receiver() -> void:
	var context := MapContext.new()
	add_child(context)
	var world := OverworldMap.new()
	world.map_id = &"fq_rochester"
	add_child(world)
	PlayerCharacter.set_selected_id(&"makehuman")
	var player := Player.new()
	var capsule := CollisionShape3D.new()
	var standing := CapsuleShape3D.new()
	standing.radius = 0.3
	standing.height = 1.8
	capsule.shape = standing
	player.add_child(capsule)
	var model := Node3D.new()
	model.name = "PlayerModel"
	player.add_child(model)
	var gimbal := Node3D.new()
	gimbal.name = "CameraGimbal"
	var arm := SpringArm3D.new()
	arm.name = "CameraArm"
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	arm.add_child(camera)
	gimbal.add_child(arm)
	player.add_child(gimbal)
	var ray := RayCast3D.new()
	ray.name = "InteractionRaycast"
	player.add_child(ray)
	player.position = Vector3(4.0,1.0,-4.0)
	add_child(player)
	context.register_player(player)
	await _step(3)
	var start_hp := PlayerVitals.current_health
	_check("actual on-foot Rochester player publishes dedicated traffic bit without changing terrain layer",
		player.collision_layer == (1|(1<<13)))
	_check("actual player receives health damage and a single ragdoll from a qualified contact",
		player.receive_rochester_impact(player.global_position,Vector3.FORWARD*6.0,6.0)
		and PlayerVitals.current_health<start_hp and not player.is_input_enabled()
		and not player.receive_rochester_impact(player.global_position,Vector3.FORWARD*6.0,6.0))
	var recovery := player.get_node_or_null("RochesterImpactRecovery")
	if is_instance_valid(recovery):
		player.set_input_enabled(false) # A menu can still own the independent base gate.
		recovery.cancel_rider_recovery()
		_check("recovery never overrides an input gate held by a menu",not player.is_input_enabled())
		player.set_input_enabled(true)
	world.map_id = &"vampirates"
	await _step(3)
	_check("traffic collision bit and receiver are absent in VR even with normal input",
		player.collision_layer==1 and not player.receive_rochester_impact(player.global_position,Vector3.FORWARD*6.0,6.0))
	world.map_id=&"fq_rochester"
	PlayerVitals.current_health=1
	await _step(3)
	var lethal:=player.receive_rochester_impact(player.global_position,Vector3.FORWARD*6.0,6.0)
	var reached_zero:=PlayerVitals.current_health==0
	PlayerVitals.heal(5) # An already-running regen perk must not override Retry.
	await _step(290)
	var death_recovery:=player.get_node_or_null("RochesterImpactRecovery")
	_check("a lethal player impact never enters the living get-up or reopens standing controls",
		lethal and reached_zero and PlayerVitals.current_health==5 and not player.is_input_enabled()
		and is_instance_valid(death_recovery) and not death_recovery.getting_up())
	PlayerVitals.revive_full()
	player.revive()
	_check("the existing respawn clears the inactive ragdoll and restores input",player.is_input_enabled())
