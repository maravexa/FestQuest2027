## Rochester-only two-link IK against the rider's real existing skeleton.
## The seat, grips and pegs are contacts on the vehicle scene, not render clones or colliders.
extends SkeletonModifier3D

# Pivot the rider around the saddle. IK still owns both hands and feet.
const TORSO_LEAN := -0.59
# Local bike-space bend directions: keep knees clear of the tank and
# elbows low beside the torso without changing the four contact endpoints.
const KNEE_BEND := Vector3(0.24,-0.25,-0.70)
const ELBOW_BEND := Vector3(0.21,-0.62,0.26)
const HIP_ABOVE_SADDLE := 0.108
const BIKE_YAW := PI # Playable overworld humanoids face +Z; the motorcycle faces -Z.
const TARGETS := [
	[&"GripLeft", "upperarm_l", "lowerarm_l", "hand_l", "middle_01_l", -1.0, true],
	[&"GripRight", "upperarm_r", "lowerarm_r", "hand_r", "middle_01_r", 1.0, true],
	[&"PegLeft", "thigh_l", "calf_l", "foot_l", "ball_l", -1.0, false],
	[&"PegRight", "thigh_r", "calf_r", "foot_r", "ball_r", 1.0, false],
]

var _chains: Array[Dictionary] = []
var _contact_errors: Dictionary = {}
var _model: Node3D
var _seat: Marker3D
var _frame: Node3D
var _anim: AnimationPlayer
var _saved_anim: StringName
var _saved_anim_position := 0.0
var _saved_anim_speed := 1.0
var _saved_anim_playing := false
var _saved_bones: Array[Transform3D] = []
var _hip_in_model := Vector3.ZERO
var _model_scale := Vector3.ONE


## Returns null for an unsupported rig. The owner still tracks the same avatar and
## seats it, without claiming a hand/foot solve on an unrecognized skeleton.
static func mount(model: Node3D, frame: Node3D, seat: Marker3D) -> SkeletonModifier3D:
	var animator := model.find_child("HumanoidAnimator",true,false) as HumanoidAnimator
	if animator == null or animator.get_skeleton() == null or frame == null or seat == null:
		return null
	var rig := animator.get_skeleton()
	var pelvis := rig.find_bone("pelvis")
	if pelvis < 0:
		return null
	var modifier := new()
	modifier.name = "RochesterBikeRiderIK"
	modifier._model = model
	modifier._frame = frame
	modifier._seat = seat
	modifier._model_scale = model.global_basis.get_scale()
	for spec: Array in TARGETS:
		var chain := modifier._bind_chain(rig,frame,spec)
		if chain.is_empty():
			modifier.free()
			return null
		modifier._chains.append(chain)
	for i in rig.get_bone_count():
		modifier._saved_bones.append(rig.get_bone_pose(i))
	modifier._sample_seat(animator)
	var hips := rig.global_transform * rig.get_bone_global_pose(pelvis)
	modifier._hip_in_model = model.to_local(hips.origin)
	rig.add_child(modifier)
	modifier.follow_bike()
	return modifier


func _bind_chain(rig: Skeleton3D, frame: Node3D, spec: Array) -> Dictionary:
	var target := frame.find_child(str(spec[0]),true,false) as Marker3D
	var root := rig.find_bone(spec[1])
	var joint := rig.find_bone(spec[2])
	var tip := rig.find_bone(spec[3])
	if target == null or root < 0 or joint < 0 or tip < 0 			or rig.get_bone_parent(joint) != root or rig.get_bone_parent(tip) != joint:
		return {}
	var bind := rig.get_bone_global_rest(tip)
	var length_a := rig.get_bone_global_rest(root).origin.distance_to(rig.get_bone_global_rest(joint).origin)
	var length_b := rig.get_bone_global_rest(joint).origin.distance_to(bind.origin)
	if minf(length_a,length_b) < 0.025:
		return {}
	var is_hand: bool = spec[6]
	var contact_offset := Vector3(0,-0.073,0.068) # anatomical sole, forward of the ankle
	var hand_axis := Vector3(-float(spec[5]),0,0)
	if is_hand:
		var middle := rig.find_bone(spec[4])
		if middle >= 0:
			var palm := rig.get_bone_global_rest(middle).origin - bind.origin
			if palm.length() > 0.025:
				hand_axis = palm.normalized()
		contact_offset = hand_axis * 0.059 - Vector3.UP * 0.012
	return {
		"root": root, "joint": joint, "tip": tip, "goal": target, "a": length_a, "b": length_b,
		"bind": bind.basis, "offset": bind.basis.inverse()*contact_offset, "side": float(spec[5]),
		"hand_axis": hand_axis, "is_hand": is_hand
	}


func _sample_seat(animator: HumanoidAnimator) -> void:
	_anim = animator.get_player()
	if _anim == null:
		return
	_saved_anim = _anim.assigned_animation
	_saved_anim_position = _anim.current_animation_position if _anim.has_animation(_saved_anim) else 0.0
	_saved_anim_speed = _anim.speed_scale
	_saved_anim_playing = _anim.is_playing()
	var seated := animator.clip_for(HumanoidClipMap.SIT)
	# Prefer a steady seated idle over "Sitting_Enter" when both are supplied.
	for clip: StringName in _anim.get_animation_list():
		var key := str(clip).to_lower()
		if "sitting" in key and "idle" in key:
			seated = clip
			break
	if not seated.is_empty() and _anim.has_animation(seated):
		_anim.speed_scale = 1.0
		_anim.play(seated,0.0)
		_anim.advance(0.0)
		var anim_length := _anim.get_animation(seated).length
		_anim.seek(anim_length*0.83 if "enter" in seated.to_lower() else anim_length*0.25,true)
	_anim.pause()


func follow_bike() -> void:
	if not is_instance_valid(_model) or not is_instance_valid(_seat) or not is_instance_valid(_frame):
		return
	var posture := _frame.global_basis.orthonormalized() * Basis(Vector3.RIGHT,TORSO_LEAN) * Basis(Vector3.UP,BIKE_YAW)
	posture = posture.scaled_local(_model_scale)
	_model.global_transform = Transform3D(posture,_seat.global_position+_frame.global_basis.y*HIP_ABOVE_SADDLE-posture*_hip_in_model)


func restore_avatar() -> void:
	active = false
	var rig := get_skeleton()
	if rig != null and rig.get_bone_count() == _saved_bones.size():
		for i in _saved_bones.size():
			rig.set_bone_pose(i,_saved_bones[i])
	if is_instance_valid(_anim):
		_anim.speed_scale = _saved_anim_speed
		if _anim.has_animation(_saved_anim):
			_anim.play(_saved_anim,0.0)
			_anim.advance(0.0)
			_anim.seek(_saved_anim_position,true)
			if not _saved_anim_playing:
				_anim.pause()
	queue_free()


## Measured after the modifier applies its actual poses, before Skeleton3D
## restores the animation pose for the next evaluation.
func contact_errors() -> Dictionary:
	return _contact_errors.duplicate()


func _process_modification_with_delta(_delta: float) -> void:
	var rig := get_skeleton()
	if rig == null or not is_instance_valid(_frame):
		return
	var to_rig := rig.global_transform.affine_inverse()
	var bike_basis := (to_rig.basis * _frame.global_basis).orthonormalized()
	var standing_frame := bike_basis * Basis(Vector3.UP,BIKE_YAW)
	for chain: Dictionary in _chains:
		var goal: Marker3D = chain.goal
		if is_instance_valid(goal):
			var edge := _solve(rig,chain,to_rig*goal.global_position,bike_basis,standing_frame)
			_contact_errors[goal.name] = (rig.global_transform*edge).distance_to(goal.global_position)


func _solve(rig: Skeleton3D, chain: Dictionary, contact: Vector3, bike: Basis, standing: Basis) -> Vector3:
	var root: int = chain.root
	var joint: int = chain.joint
	var tip: int = chain.tip
	var end_basis: Basis = standing * chain.bind
	var side: float = chain.side
	var pole := bike*Vector3(side*KNEE_BEND.x,KNEE_BEND.y,KNEE_BEND.z)
	if chain.is_hand:
		var current: Vector3 = standing*chain.hand_axis
		var grip_axis := (bike*Vector3(-side*0.10,-0.13,-1.0)).normalized()
		end_basis = Basis(Quaternion(current.normalized(),grip_axis))*end_basis
		pole = bike*Vector3(side*ELBOW_BEND.x,ELBOW_BEND.y,ELBOW_BEND.z)
	var end_offset: Vector3 = end_basis*chain.offset
	var goal := contact-end_offset
	var first := rig.get_bone_global_pose(root)
	var middle := rig.get_bone_global_pose(joint)
	var raw_goal := goal-first.origin
	var dir := raw_goal.normalized() if raw_goal.length_squared() > 0.00001 else Vector3.DOWN
	var a: float = chain.a
	var b: float = chain.b
	var distance := clampf(raw_goal.length(),absf(a-b)+0.002,a+b-0.002)
	# Project the chosen bend direction off the contact axis, then solve the joint.
	var bend := (pole-dir*dir.dot(pole)).normalized()
	if bend.length_squared() < 0.01:
		var side_dir := bike.x*side
		bend = (side_dir-dir*dir.dot(side_dir)).normalized()
	var along := (a*a - b*b + distance*distance)/(2.0*distance)
	var elbow := first.origin + dir*along + bend*sqrt(maxf(0.0,a*a-along*along))
	var end := first.origin + dir*distance
	var upper_basis := Basis(Quaternion((middle.origin-first.origin).normalized(),(elbow-first.origin).normalized()))*first.basis
	rig.set_bone_global_pose(root,Transform3D(upper_basis,first.origin))
	middle = rig.get_bone_global_pose(joint)
	var last := rig.get_bone_global_pose(tip)
	var lower_basis := Basis(Quaternion((last.origin-middle.origin).normalized(),(end-elbow).normalized()))*middle.basis
	rig.set_bone_global_pose(joint,Transform3D(lower_basis,elbow))
	rig.set_bone_global_pose(tip,Transform3D(end_basis,end))
	return (rig.get_bone_global_pose(tip)*Vector3(chain.offset))
