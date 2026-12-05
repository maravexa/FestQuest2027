## Temporary, articulated impact state for the same skinned avatar and wardrobe.
## Uses native PhysicalBone3D/SkeletonModifier3D; only hit actors allocate bodies.
extends Node

const RECOVER_RIDER_S := 2.65
const MAX_RIDER_S := 4.2
const GET_UP_TRANSFER_S := 0.32
const GET_UP_CLIP_S := 1.18
const GetUpPose := preload("res://ff27/scripts/rochester/rochester_get_up_pose.gd")

const PARTS := [
	[["pelvis","hips"], ["spine_03","upperchest","spine2"], 0.16, 14.0, 38.0],
	[["spine_03","upperchest","spine2"], ["neck_01","neck"], 0.16, 15.0, 43.0],
	[["head"], [], 0.107, 4.2, 53.0],
	[["upperarm_l","leftupperarm","leftarm"], ["lowerarm_l","leftlowerarm","leftforearm"], 0.066, 2.4, 75.0],
	[["lowerarm_l","leftlowerarm","leftforearm"], ["hand_l","lefthand"], 0.052, 1.5, 70.0],
	[["upperarm_r","rightupperarm","rightarm"], ["lowerarm_r","rightlowerarm","rightforearm"], 0.066, 2.4, 75.0],
	[["lowerarm_r","rightlowerarm","rightforearm"], ["hand_r","righthand"], 0.052, 1.5, 70.0],
	[["thigh_l","leftupperleg","leftupleg"], ["calf_l","leftlowerleg","leftleg"], 0.084, 6.3, 55.0],
	[["calf_l","leftlowerleg","leftleg"], ["foot_l","leftfoot"], 0.064, 3.6, 53.0],
	[["thigh_r","rightupperleg","rightupleg"], ["calf_r","rightlowerleg","rightleg"], 0.084, 6.3, 55.0],
	[["calf_r","rightlowerleg","rightleg"], ["foot_r","rightfoot"], 0.064, 3.6, 53.0],
]
const ROAD_LAYER := 1

var _rig: Skeleton3D
var _anim: AnimationPlayer
var _rig_physics: PhysicalBoneSimulator3D
var _bones: Array[PhysicalBone3D] = []
var _rider: CharacterBody3D
var _initial_rider_at := Vector3.ZERO
var _pelvis_offset := Vector3.UP
var _rider_layer := 0
var _rider_mask := 0
var _rider_had_input := true
var _map_id := 0
var _seconds := 0.0
var _eject_v := Vector3.ZERO
var _point := Vector3.ZERO
var _started := false
var _model: Node3D
var _actor: Node3D
var _actor_at_impact := Vector3.ZERO
var _animator: HumanoidAnimator
var _last_clip: StringName = &""
var _get_up_clip: StringName = &""
var _previous_anim_mode: int
var _stand_requested := false
var _standing := false
var _stand_done := false
var _stand_timer := 0.0
var _stand_from := Vector3.ZERO
var _stand_at := Vector3.ZERO
var _stand_old_yaw := 0.0
var _stand_yaw := 0.0
var _pose_bridge: SkeletonModifier3D



## Vehicle has already given the same avatar back to its on-foot camera.
## Caller supplies a free near-contact eject origin and bounded game velocity.
static func start_rider(rider: CharacterBody3D, impulse_velocity: Vector3,
		world_point: Vector3 = Vector3.INF) -> bool:
	if not is_instance_valid(rider) or not rider.is_inside_tree() or not impulse_velocity.is_finite():
		return false
	var model := rider.get_node_or_null("PlayerModel") as Node3D
	if not is_instance_valid(model) or rider.has_node("RochesterImpactRecovery"):
		return false
	var instance := new()
	instance.name = "RochesterImpactRecovery"
	rider.add_child(instance)
	var contact := world_point if world_point.is_finite() else rider.global_position + Vector3.UP*0.45
	if not instance.begin(model,contact,impulse_velocity):
		instance.queue_free()
		return false
	instance._rider = rider
	instance._initial_rider_at = rider.global_position
	instance._rider_layer = rider.collision_layer
	instance._rider_mask = rider.collision_mask
	instance._rider_had_input = rider.is_input_enabled() if rider.has_method("is_input_enabled") else true
	if MapContext.instance != null and is_instance_valid(MapContext.instance.active_map):
		instance._map_id = MapContext.instance.active_map.get_instance_id()
	if rider.has_method("set_rochester_knockdown"):
		rider.set_rochester_knockdown(true)
	elif rider.has_method("set_input_enabled"):
		rider.set_input_enabled(false)
	rider.velocity = Vector3.ZERO
	rider.collision_layer = 0
	rider.collision_mask = 0
	return true


func begin(model: Node3D, world_point: Vector3, impulse_velocity: Vector3) -> bool:
	if not impulse_velocity.is_finite() or not world_point.is_finite():
		return false
	_model=model
	_actor=model.get_parent_node_3d()
	_actor_at_impact=_actor.global_position
	_animator=model.find_child("HumanoidAnimator",true,false) as HumanoidAnimator
	if _animator!=null:
		_rig=_animator.get_skeleton()
		_anim=_animator.get_player()
		_get_up_clip=StringName(_animator.clip_for(HumanoidClipMap.GET_UP))
	else:
		var rigs := model.find_children("*","Skeleton3D",true,false)
		if not rigs.is_empty():
			_rig = rigs[0] as Skeleton3D
		_anim = model.get_node_or_null("StreetAnimation") as AnimationPlayer
		if is_instance_valid(_anim) and _anim.has_animation(HumanoidClipMap.GET_UP):
			_get_up_clip=HumanoidClipMap.GET_UP
	if not is_instance_valid(_rig) or _rig.has_node("RoadImpactPhysicalBones"):
		return false
	var names := {}
	for i in _rig.get_bone_count():
		var name := String(_rig.get_bone_name(i)).get_slice(":",String(_rig.get_bone_name(i)).get_slice_count(":")-1).to_lower()
		names[name.replace("mixamorig","").strip_edges()] = i
	var ids := PackedInt32Array()
	for part: Array in PARTS:
		ids.append(_bone_index(names,part[0]))
	if ids[0]<0 or ids[1]<0 or ids[2]<0 or _unique_bones(ids)<7:
		return false # Unsupported custom rig: caller leaves our normal fallback recovery intact.
	if is_instance_valid(_anim):
		_last_clip=_anim.assigned_animation
		_previous_anim_mode=_anim.callback_mode_process
		_anim.pause() # Keep the exact animation pose at impact until simulation takes over.
	_rig.force_update_all_bone_transforms()
	_rig_physics = PhysicalBoneSimulator3D.new()
	_rig_physics.name = "RoadImpactPhysicalBones"
	_rig.add_child(_rig_physics)
	var scale := clampf(_rig.global_basis.get_scale().abs().y, 0.1, 3.0)
	var base := _rig.to_global(_rig.get_bone_global_pose(ids[0]).origin)
	_pelvis_offset = base-model.get_parent_node_3d().global_position
	_eject_v = impulse_velocity.limit_length(16.0)
	_point = world_point
	for i in PARTS.size():
		var id := ids[i]
		if id<0:
			continue
		var part: Array = PARTS[i]
		var rest := _rig.get_bone_global_rest(id)
		var child := _bone_index(names,part[1])
		var radius := float(part[2])
		var axis := Vector3.UP*0.13
		if child >= 0:
			axis = rest.affine_inverse()*_rig.get_bone_global_rest(child).origin
		# Shorten torso overlap and let the hips' collider cover its own region.
		if i == 0:
			axis *= 0.55
		var body := PhysicalBone3D.new()
		body.name = "Impact_%s" % _rig.get_bone_name(id)
		body.set("bone_name", _rig.get_bone_name(id))
		body.collision_layer = 0
		body.collision_mask = ROAD_LAYER
		body.mass = float(part[3])
		body.friction = 0.72
		body.bounce = 0.06
		body.linear_damp = 1.4
		body.angular_damp = 1.1
		var offset_basis := Basis(Quaternion(Vector3.UP,axis.normalized())) if not axis.is_zero_approx() else Basis.IDENTITY
		body.body_offset = Transform3D(offset_basis,axis*0.48)
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = radius*scale
		capsule.height = maxf(capsule.radius*2.02,(axis.length()+radius*0.55)*scale)
		shape.shape = capsule
		body.add_child(shape)
		_rig_physics.add_child(body)
		if i != 0:
			body.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			body.set("joint_constraints/swing_span",float(part[4]))
			body.set("joint_constraints/twist_span",36.0)
		_bones.append(body)
	set_physics_process(true)
	return true


func _ready() -> void:
	set_physics_process(false)


static func _bone_index(names: Dictionary, candidates: Array) -> int:
	for candidate: String in candidates:
		if names.has(candidate):
			return int(names[candidate])
	return -1


static func _unique_bones(indices: PackedInt32Array) -> int:
	var found := {}
	for id: int in indices:
		if id >= 0:
			found[id] = true
	return found.size()


func _physics_process(dt: float) -> void:
	if _standing:
		if _rider_map_changed() or _rider_died():
			_release_rider()
			queue_free()
		else:
			_advance_get_up(dt)
		return
	if _stand_done:
		return
	if not is_instance_valid(_rig_physics):
		_release_rider()
		queue_free()
		return
	if not _started:
		# Defer one physics step so Godot's simulator cache sees the latched live pose.
		_rig_physics.physical_bones_start_simulation()
		for body: PhysicalBone3D in _bones:
			body.linear_velocity = _eject_v
		var center := _bones[0]
		var lever := (_point-center.global_position).limit_length(0.40)
		center.apply_impulse(_eject_v.limit_length(10.0)*center.mass*0.26,lever)
		_started = true
		return
	_seconds+=dt
	if _rider_map_changed():
		_release_rider()
		queue_free()
		return
	var pelvis:=_bones[0].global_position
	if is_instance_valid(_rider):
		if pelvis.is_finite() and pelvis.distance_to(_initial_rider_at)<60.0:
			# The ordinary on-foot camera follows the ejected body, not the bike.
			var at:=pelvis-_pelvis_offset*0.68
			_rider.global_position=_rider.global_position.lerp(at,clampf(dt*12.0,0.0,1.0))
		if not _rider_died() and _seconds>=RECOVER_RIDER_S \
				and (_bones[0].linear_velocity.length()<2.4 or _seconds>=MAX_RIDER_S):
			_stand_requested=true
	if _stand_requested:
		_begin_get_up(pelvis)



func core_position() -> Vector3:
	if _standing or _stand_done:
		return _actor.global_position+Vector3.UP*0.50
	return _bones[0].global_position if not _bones.is_empty() and is_instance_valid(_bones[0]) else Vector3.INF


func request_get_up() -> void:
	_stand_requested=true


func getting_up() -> bool:
	return _standing


func standing_complete() -> bool:
	return _stand_done


func _rider_died() -> bool:
	return is_instance_valid(_rider) and _rider.has_method("is_dead") and _rider.is_dead()


func _rider_map_changed() -> bool:
	return _map_id!=0 and (MapContext.instance==null or not is_instance_valid(MapContext.instance.active_map)
		or MapContext.instance.active_map.get_instance_id()!=_map_id)


func _find_standing_place(pelvis:Vector3) -> Vector3:
	if not pelvis.is_finite() or pelvis.distance_to(_actor_at_impact)>=60.0:
		return Vector3.INF
	var capsule_owner:Node=_rider if is_instance_valid(_rider) else _actor.get_node_or_null("PedestrianHitbox")
	var shape:CollisionShape3D
	if is_instance_valid(capsule_owner):
		shape=capsule_owner.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if shape==null:
			for child:Node in capsule_owner.get_children():
				if child is CollisionShape3D and child.shape is CapsuleShape3D:
					shape=child
					break
	var offset:=0.92 if is_instance_valid(_rider) else 0.0
	if shape!=null and shape.shape is CapsuleShape3D:
		offset=(shape.shape as CapsuleShape3D).height*0.5-shape.position.y
	var space:=_actor.get_world_3d().direct_space_state
	for close:Vector3 in [Vector3.ZERO,Vector3.RIGHT*0.7,Vector3.LEFT*0.7,Vector3.FORWARD*0.7,Vector3.BACK*0.7]:
		var at:=pelvis+close
		var q:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*0.22,at-Vector3.UP*2.6,ROAD_LAYER)
		var hit:=space.intersect_ray(q)
		if hit.is_empty() or (hit.normal as Vector3).y<0.60:
			continue
		var candidate:Vector3=hit.position+Vector3.UP*(offset+0.035)
		if shape!=null:
			var volume:=PhysicsShapeQueryParameters3D.new()
			volume.shape=shape.shape
			volume.transform=Transform3D(_actor.global_basis,candidate)*shape.transform
			volume.collision_mask=ROAD_LAYER
			if not space.intersect_shape(volume,1).is_empty():
				continue
		return candidate
	return Vector3.INF


func _begin_get_up(pelvis:Vector3) -> void:
	var at:=_find_standing_place(pelvis)
	if not at.is_finite():
		if _seconds<MAX_RIDER_S+0.55:
			return
		at=_find_standing_place(_actor_at_impact+Vector3.UP*0.15)
	if not at.is_finite():
		# Failsafe for an unloaded floor or changing layer. Release at the
		# original standing root after blending; never hold input forever.
		at=_actor_at_impact
	var landed:Dictionary={}
	for bone:PhysicalBone3D in _bones:
		landed[bone.get_bone_id()]=bone.global_transform*bone.body_offset.affine_inverse()
	var hip_id:=_bones[0].get_bone_id()
	var chest_id:=_bones[1].get_bone_id()
	var laid_direction:Vector3=landed[chest_id].origin-landed[hip_id].origin
	_stop_simulation()
	_stand_from=_actor.global_position
	_stand_at=at
	_stand_old_yaw=_model.rotation.y
	_stand_yaw=_stand_old_yaw
	if is_instance_valid(_anim):
		_anim.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_anim.speed_scale=1.0
		var clip:=_get_up_clip if not _get_up_clip.is_empty() else _last_clip
		if not clip.is_empty() and _anim.has_animation(clip):
			_anim.play(clip,0.0)
			_anim.seek(0.0,true)
			_rig.force_update_all_bone_transforms()
			var direction:Vector3=_rig.global_basis*(_rig.get_bone_global_pose(chest_id).origin-_rig.get_bone_global_pose(hip_id).origin)
			if Vector2(direction.x,direction.z).length()>0.14 and Vector2(laid_direction.x,laid_direction.z).length()>0.14:
				_stand_yaw+=wrapf(atan2(laid_direction.x,laid_direction.z)-atan2(direction.x,direction.z),-PI,PI)
	_pose_bridge=GetUpPose.new()
	_pose_bridge.name="GetUpPoseTransfer"
	_pose_bridge.prepare(landed)
	_rig.add_child(_pose_bridge)
	_standing=true
	_stand_timer=0.0


func _advance_get_up(dt:float) -> void:
	_stand_timer+=dt
	var transfer_time:=GET_UP_TRANSFER_S if not _get_up_clip.is_empty() else 0.82
	var fraction:=smoothstep(0.0,transfer_time,_stand_timer)
	_actor.global_position=_stand_from.lerp(_stand_at,fraction)
	_model.rotation.y=lerp_angle(_stand_old_yaw,_stand_yaw,fraction)
	if is_instance_valid(_pose_bridge):
		_pose_bridge.weight=1.0-fraction
	if is_instance_valid(_anim) and not _get_up_clip.is_empty():
		var t:=clampf((_stand_timer-transfer_time)/GET_UP_CLIP_S,0.0,1.0)
		_anim.seek(t*_anim.get_animation(_get_up_clip).length,true)
	if _stand_timer<transfer_time+(GET_UP_CLIP_S if not _get_up_clip.is_empty() else 0.0):
		return
	_standing=false
	_stand_done=true
	if is_instance_valid(_rider):
		_release_rider()
		queue_free()
	else:
		set_physics_process(false)



func _stop_simulation() -> void:
	if is_instance_valid(_rig_physics):
		_rig_physics.physical_bones_stop_simulation()
		_rig_physics.active=false
		_rig_physics.queue_free()
		_rig_physics=null


func dispose() -> void:
	set_physics_process(false)
	_stop_simulation()
	if is_instance_valid(_pose_bridge):
		_pose_bridge.active=false
		_pose_bridge.queue_free()
		_pose_bridge=null
	if is_instance_valid(_anim):
		_anim.callback_mode_process=_previous_anim_mode
		_anim.speed_scale=1.0


func _exit_tree() -> void:
	dispose()


func _release_rider() -> void:
	if not is_instance_valid(_rider):
		return
	_rider.collision_layer=_rider_layer
	_rider.collision_mask=_rider_mask
	_rider.velocity=Vector3.ZERO
	dispose()
	if is_instance_valid(_animator) and _rider_died():
		_animator.set_dead(true)
	elif is_instance_valid(_animator) and _stand_done:
		# Restore the shared animator as owner instead of replaying GET_UP
		# from its newly assigned clip on first resumed locomotion.
		_animator.begin_ground_locomotion()
	elif is_instance_valid(_anim) and not _last_clip.is_empty():
		_anim.play(_last_clip)
	if _rider.has_method("set_rochester_knockdown"):
		_rider.set_rochester_knockdown(false)
	elif _rider_had_input and _rider.has_method("set_input_enabled"):
		_rider.set_input_enabled(true)
	_rider=null


## The respawn or layer transition owns the new position, not this reaction.
func cancel_rider_recovery() -> void:
	_release_rider()
	queue_free()
