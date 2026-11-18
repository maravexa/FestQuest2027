extends RefCounted
## A presentation-only library. Each attack has a windup and a follow-through
## split at its designed contact pose so the host's active frame sets the timing.
const Choreography = preload("res://icon_brawl/data/animation/ib_combat_choreography.gd")
const LIBRARY := &"brawl"
const SAMPLES_PER_SECOND := 30.0
const AIM_ENDS := {
	"right_arm": "right_forearm", "right_forearm": "right_hand",
	"left_arm": "left_forearm", "left_forearm": "left_hand",
}
const BONE_ALIASES := {
	"chest": ["spine_03", "Chest"],
	"right_arm": ["upperarm_r", "UpperArm.R"],
	"left_arm": ["upperarm_l", "UpperArm.L"],
	"right_leg": ["thigh_r", "UpperLeg.R"],
	"left_leg": ["thigh_l", "UpperLeg.L"],
	"right_forearm": ["lowerarm_r", "LowerArm.R"],
	"right_hand": ["hand_r", "Wrist.R"],
	"left_forearm": ["lowerarm_l", "LowerArm.L"],
	"left_hand": ["hand_l", "Wrist.L"],
}


static func attach(animator: HumanoidAnimator) -> void:
	if animator == null or animator.get_skeleton() == null:
		return
	var skeleton := animator.get_skeleton()
	var mannequin := skeleton.find_bone("pelvis") >= 0 and skeleton.find_bone("upperarm_r") >= 0
	var ultimate := skeleton.find_bone("Hips") >= 0 and skeleton.find_bone("UpperArm.R") >= 0
	if not mannequin and not ultimate:
		return
	var player := animator.get_player()
	var library := AnimationLibrary.new()
	for style: StringName in Choreography.ATTACKS:
		var spec: Array = Choreography.ATTACKS[style]
		var source := _source(player, spec[0 if mannequin else 1])
		if source == null:
			continue
		var accents := _accents(skeleton, spec[4] if spec.size() > 4 else {})
		if spec.size() > 5:
			_point_strike(skeleton, source, spec[2] * source.length, spec[5], accents)
		var windup := _segment(source, 0.0, spec[2], spec[2], accents)
		var follow := _segment(source, spec[2], spec[3], spec[2], accents)
		if style == &"sweep":
			_plant_sweep(windup, skeleton)
			_plant_sweep(follow, skeleton)
		library.add_animation(_segment_name(style, false), windup)
		library.add_animation(_segment_name(style, true), follow)
	for style: StringName in Choreography.ACTIONS:
		var spec: Array = Choreography.ACTIONS[style]
		var source := _source(player, spec[0 if mannequin else 1])
		if source != null:
			var accents := _accents(skeleton, spec[2] if spec.size() > 2 else {})
			var contact: float = spec[4] if spec.size() > 4 else 0.52
			if spec.size() > 3:
				_point_strike(skeleton, source, contact * source.length, spec[3], accents)
			var sustained := spec.size() > 4
			var clip := _segment(source, contact, contact, contact, accents) if sustained else _segment(source, 0.0, 1.0, contact, accents)
			if sustained:
				clip.length = 0.08
			library.add_animation(style, clip)
	if not library.get_animation_list().is_empty():
		player.add_animation_library(LIBRARY, library)


static func attack(style: StringName, active: bool) -> StringName:
	return StringName("brawl/" + str(_segment_name(style, active)))


static func action(style: StringName) -> StringName:
	return StringName("brawl/" + str(style))


static func valid_pose(pose: StringName) -> bool:
	if pose in HumanoidClipMap.ALL_STATES:
		return true
	var name := String(pose)
	if not name.begins_with("brawl/"):
		return false
	name = name.trim_prefix("brawl/")
	if name in Choreography.ACTIONS:
		return true
	for suffix: String in ["_windup", "_follow"]:
		if name.ends_with(suffix) and name.trim_suffix(suffix) in Choreography.ATTACKS:
			return true
	return false


static func _segment_name(style: StringName, active: bool) -> StringName:
	return StringName(str(style) + ("_follow" if active else "_windup"))


static func _source(player: AnimationPlayer, clip_name: String) -> Animation:
	for clip: String in player.get_animation_list():
		if HumanoidClipMap._base_name(clip) == clip_name:
			return player.get_animation(clip)
	return null


# Quaternius stores local bone quaternions. Convert authored character-space axes into
# each rest axis before applying the accent. Bind only bones actually on this skeleton.
static func _accents(skeleton: Skeleton3D, poses: Dictionary) -> Dictionary:
	var bindings := {}
	for limb: String in poses:
		for name: String in BONE_ALIASES[limb]:
			var index := skeleton.find_bone(name)
			if index == -1:
				continue
			var rest := skeleton.get_bone_global_rest(index).basis.orthonormalized()
			var radians: Vector3 = poses[limb] * (PI / 180.0)
			var accent := rest.inverse() * Basis.from_euler(radians) * rest
			bindings[name] = accent.get_rotation_quaternion()
			break
	return bindings


## Aim the arm chain from the sampled source pose, using the rig's parent
## rotations so the active silhouette points where the simulated hitbox goes.
static func _point_strike(skeleton: Skeleton3D, source: Animation, time: float, aims: Dictionary, accents: Dictionary) -> void:
	var sampled := {}
	for track: int in source.get_track_count():
		var path := source.track_get_path(track)
		if source.track_get_type(track) == Animation.TYPE_ROTATION_3D and source.track_get_key_count(track) > 0 and path.get_subname_count() == 1:
			sampled[String(path.get_subname(0))] = source.rotation_track_interpolate(track, time)
	var targets := {}
	for limb: String in aims:
		var index := _bone_index(skeleton, limb)
		var endpoint := _bone_index(skeleton, AIM_ENDS[limb])
		if index >= 0 and endpoint >= 0 and skeleton.get_bone_parent(endpoint) == index:
			var offset := skeleton.get_bone_rest(endpoint).origin
			if not offset.is_zero_approx():
				targets[index] = [offset.normalized(), aims[limb]]
	var rotations: Array[Quaternion] = []
	for i: int in skeleton.get_bone_count():
		var name := String(skeleton.get_bone_name(i))
		var parent := skeleton.get_bone_parent(i)
		var parent_rotation := rotations[parent] if parent >= 0 else Quaternion.IDENTITY
		var orientation: Quaternion = sampled.get(name, skeleton.get_bone_rest(i).basis.orthonormalized().get_rotation_quaternion())
		var local := orientation * (accents.get(name, Quaternion.IDENTITY) as Quaternion)
		if targets.has(i):
			var current := parent_rotation * local * (targets[i][0] as Vector3)
			var desired: Vector3 = targets[i][1]
			var aim := Quaternion(current.normalized(), desired.normalized())
			local = (parent_rotation.inverse() * aim * parent_rotation * local).normalized()
			accents[name] = (orientation.inverse() * local).normalized()
		rotations.append((parent_rotation * local).normalized())


static func _bone_index(skeleton: Skeleton3D, alias: String) -> int:
	for name: String in BONE_ALIASES[alias]:
		var index := skeleton.find_bone(name)
		if index >= 0:
			return index
	return -1


## The slide source carries root lift. Bake the lowest boot joint to the rig's standing
## floor height after stripping root travel, so the ground move stays planted.
static func _plant_sweep(clip: Animation, skeleton: Skeleton3D) -> void:
	var feet: Array[int] = []
	var hips := skeleton.find_bone("pelvis")
	if hips < 0:
		hips = skeleton.find_bone("Hips")
	for joint: String in ["foot_l", "foot_r", "ball_l", "ball_r", "Foot.L", "Foot.R", "Toe.L", "Toe.R"]:
		var bone := skeleton.find_bone(joint)
		if bone >= 0:
			feet.append(bone)
	if hips < 0 or feet.is_empty():
		return
	var positions := {}
	var rotations := {}
	for track: int in clip.get_track_count():
		var bone := skeleton.find_bone(clip.track_get_path(track).get_subname(0))
		if clip.track_get_type(track) == Animation.TYPE_POSITION_3D:
			positions[bone] = track
		elif clip.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			rotations[bone] = track
	if not positions.has(hips):
		return
	var rest_floor := INF
	for foot: int in feet:
		rest_floor = minf(rest_floor, skeleton.get_bone_global_rest(foot).origin.y)
	var hip_track: int = positions[hips]
	var pose: Array[Transform3D] = []
	pose.resize(skeleton.get_bone_count())
	for key: int in clip.track_get_key_count(hip_track):
		var time := clip.track_get_key_time(hip_track, key)
		for bone: int in skeleton.get_bone_count():
			var transform := skeleton.get_bone_rest(bone)
			if rotations.has(bone):
				transform.basis = Basis(clip.rotation_track_interpolate(rotations[bone], time)).scaled(transform.basis.get_scale())
			if positions.has(bone):
				transform.origin = clip.position_track_interpolate(positions[bone], time)
			var parent := skeleton.get_bone_parent(bone)
			pose[bone] = transform if parent < 0 else pose[parent] * transform
		var lowest := INF
		for foot: int in feet:
			lowest = minf(lowest, pose[foot].origin.y)
		var root := skeleton.get_bone_parent(hips)
		var correction := Vector3.UP * clampf(rest_floor - lowest, -0.9, 0.35)
		if root >= 0:
			correction = pose[root].basis.inverse() * correction
		clip.track_set_key_value(hip_track, key, clip.track_get_key_value(hip_track, key) + correction)


static func _segment(source: Animation, start: float, finish: float, contact: float, accents: Dictionary) -> Animation:
	var clip := Animation.new()
	clip.length = maxf((finish - start) * source.length, 0.03)
	var sample_count := maxi(2, ceili(clip.length * SAMPLES_PER_SECOND))
	for track: int in source.get_track_count():
		var path := source.track_get_path(track)
		if path.get_subname_count() != 1 or source.track_get_key_count(track) == 0:
			continue
		var bone := String(path.get_subname(0))
		if bone in ["root", "Root", "Body"]:
			continue
		var kind := source.track_get_type(track)
		# Rotation and pelvis height only. The simulation owns horizontal travel.
		if kind != Animation.TYPE_ROTATION_3D and not (kind == Animation.TYPE_POSITION_3D and bone in ["pelvis", "Hips"]):
			continue
		var target := clip.add_track(kind)
		clip.track_set_path(target, path)
		var pelvis_start := Vector3.ZERO
		if kind == Animation.TYPE_POSITION_3D:
			pelvis_start = source.position_track_interpolate(track, 0.0)
		for sample: int in range(sample_count + 1):
			var progress := float(sample) / sample_count
			var phase := lerpf(start, finish, progress)
			var timestamp := phase * source.length
			if kind == Animation.TYPE_ROTATION_3D:
				var rotation := source.rotation_track_interpolate(track, timestamp)
				if accents.has(bone):
					var amount := inverse_lerp(0.0, contact, phase) if phase < contact else 1.0 - inverse_lerp(contact, 1.0, phase)
					rotation *= Quaternion.IDENTITY.slerp(accents[bone], clampf(amount, 0.0, 1.0))
				clip.rotation_track_insert_key(target, progress * clip.length, rotation.normalized())
			else:
				var position := source.position_track_interpolate(track, timestamp)
				position.x = pelvis_start.x
				position.z = pelvis_start.z
				clip.position_track_insert_key(target, progress * clip.length, position)
	return clip
