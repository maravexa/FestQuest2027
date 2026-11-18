extends SkeletonModifier3D
## Arena's open-handed spell stance. Poses the operative's own arms after locomotion,
## with wrist targets in the body frame or in the first-person camera's lower frame.

class Arm:
	var upper: int
	var forearm: int
	var wrist: int
	var side: float
	var palm_frame: Basis
	var palm_offset: Vector3

var view_camera: Camera3D
var extension := 0.0
var _cast: Tween
var _body: Node3D
var _arms: Array[Arm] = []


func setup(body: Node3D, hand_mounts: Dictionary) -> void:
	_body = body
	for mount_name: StringName in [&"LeftHand", &"RightHand"]:
		var mount: Node3D = hand_mounts.get(mount_name)
		if mount == null or not mount.get_parent() is BoneAttachment3D:
			continue
		var attachment := mount.get_parent() as BoneAttachment3D
		var arm := _resolve_arm(attachment.bone_idx, -1.0 if mount_name == &"LeftHand" else 1.0)
		if arm != null:
			_arms.append(arm)


func has_arms() -> bool:
	return not _arms.is_empty()


func palm_offset(mount: Node3D) -> Vector3:
	var attachment := mount.get_parent() as BoneAttachment3D
	if attachment != null:
		for arm: Arm in _arms:
			if arm.wrist == attachment.bone_idx:
				return mount.transform.affine_inverse() * arm.palm_offset
	return Vector3(0.0, 0.04, -0.09)


func strike(duration: float) -> void:
	cancel()
	_cast = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_cast.tween_property(self, "extension", 1.0, duration * 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_cast.tween_property(self, "extension", 0.0, duration * 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func cancel() -> void:
	if _cast != null:
		_cast.kill()
	extension = 0.0


func _resolve_arm(wrist: int, side: float) -> Arm:
	var skel := get_skeleton()
	if wrist < 0:
		return null
	var forearm := skel.get_bone_parent(wrist)
	if forearm < 0 or not skel.get_bone_name(forearm).to_lower().contains("arm"):
		return null
	var upper := skel.get_bone_parent(forearm)
	if upper < 0 or not skel.get_bone_name(upper).to_lower().contains("arm"):
		return null

	var wrist_rest := skel.get_bone_global_rest(wrist)
	var wrist_inverse := wrist_rest.affine_inverse()
	var fingers := -(wrist_inverse * skel.get_bone_global_rest(forearm).origin)
	var palm_up := wrist_inverse.basis * skel.global_basis.inverse() * -_body.global_basis.y
	var index := Vector3.ZERO
	var palm_length := 0.1 / (skel.global_basis * wrist_rest.basis.x).length()
	for finger: int in skel.get_bone_children(wrist):
		var finger_name := skel.get_bone_name(finger).to_lower()
		var offset := skel.get_bone_rest(finger).origin
		if finger_name.contains("middle"):
			fingers = offset
			palm_length = offset.length()
		elif finger_name.contains("index"):
			index = offset
	if fingers.length_squared() < 0.000001:
		return null
	if index != Vector3.ZERO:
		var normal := fingers.cross(index).normalized() * -side
		if normal.length_squared() > 0.0:
			palm_up = normal
	var arm := Arm.new()
	arm.upper = upper
	arm.forearm = forearm
	arm.wrist = wrist
	arm.side = side
	arm.palm_frame = _palm_frame(fingers, palm_up)
	arm.palm_offset = -arm.palm_frame.z * palm_length * 0.78 + arm.palm_frame.y * palm_length * 0.47
	return arm


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	var world_to_skeleton := skel.global_transform.affine_inverse()
	var axes := _body.global_basis.orthonormalized()
	if view_camera != null:
		axes = view_camera.global_basis.orthonormalized()
	var fingers := world_to_skeleton.basis * (-axes.z + axes.y * 0.24)
	var palm_up := world_to_skeleton.basis * axes.y
	for arm: Arm in _arms:
		var shoulder := skel.get_bone_global_pose(arm.upper).origin
		var target := shoulder + world_to_skeleton.basis * axes * Vector3(arm.side * 0.14, -0.14, -0.33 - extension * 0.08)
		if view_camera != null:
			target = world_to_skeleton * (view_camera.global_position + axes * Vector3(arm.side * 0.125, -0.13, -0.25 - extension * 0.07))
		var pole := world_to_skeleton.basis * axes * Vector3(arm.side * 0.75, -1.0, 0.25)
		_pose_arm(skel, arm, shoulder, target, pole, _palm_frame(fingers, palm_up))


func _pose_arm(skel: Skeleton3D, arm: Arm, shoulder: Vector3, target: Vector3, pole: Vector3, palm: Basis) -> void:
	var elbow := skel.get_bone_global_pose(arm.forearm).origin
	var wrist := skel.get_bone_global_pose(arm.wrist).origin
	var upper_length := shoulder.distance_to(elbow)
	var lower_length := elbow.distance_to(wrist)
	var reach := target - shoulder
	if minf(upper_length, lower_length) < 0.001 or reach.length_squared() < 0.000001:
		return

	# Find the elbow on the intersection of the shoulder/wrist reach spheres, toward the outward pole.
	var axis := reach.normalized()
	var distance := clampf(reach.length(), absf(upper_length - lower_length) + 0.001, upper_length + lower_length - 0.001)
	var along := (upper_length * upper_length - lower_length * lower_length + distance * distance) / (2.0 * distance)
	var bend := sqrt(maxf(upper_length * upper_length - along * along, 0.0))
	var wanted_elbow := shoulder + axis * along + (pole - axis * pole.dot(axis)).normalized() * bend
	var wanted_wrist := shoulder + axis * distance
	_turn_bone(skel, arm.upper, elbow - shoulder, wanted_elbow - shoulder)
	var turned_elbow := skel.get_bone_global_pose(arm.forearm).origin
	_turn_bone(skel, arm.forearm, skel.get_bone_global_pose(arm.wrist).origin - turned_elbow, wanted_wrist - turned_elbow)
	var forearm_basis := skel.get_bone_global_pose(arm.forearm).basis
	var wrist_basis := forearm_basis.inverse() * palm * arm.palm_frame.inverse()
	skel.set_bone_pose_rotation(arm.wrist, wrist_basis.orthonormalized().get_rotation_quaternion())


func _turn_bone(skel: Skeleton3D, bone: int, from: Vector3, to: Vector3) -> void:
	var current := skel.get_bone_global_pose(bone).basis
	var parent := skel.get_bone_parent(bone)
	var parent_basis := skel.get_bone_global_pose(parent).basis
	var turned := parent_basis.inverse() * Basis(Quaternion(from.normalized(), to.normalized())) * current
	skel.set_bone_pose_rotation(bone, turned.orthonormalized().get_rotation_quaternion())


func _palm_frame(fingers: Vector3, normal: Vector3) -> Basis:
	var back := -fingers.normalized()
	var across := normal.cross(back).normalized()
	if across.is_zero_approx():
		across = Vector3.FORWARD.cross(back).normalized()
	return Basis(across, back.cross(across).normalized(), back)
