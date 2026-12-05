## Finite presentation of the actual player avatar, not a duplicate character.
## Vehicle gameplay owns input, camera, physics, validated approach and release.
extends RefCounted

const CAR_SECONDS := 1.16
const BIKE_SECONDS := 0.86
const CLIPS := {
	"interact": "interact", "sit": "sitting_enter", "stand": "sitting_exit",
	"step": "walk_loop",
}

var active := false
var exiting := false
var side := -1.0
var standing_at := Vector3.ZERO
var _approach: PackedVector3Array
var _is_bike := false
var _elapsed := 0.0
var _approach_seconds := 0.0
var _duration := 0.0
var _frame: Node3D
var _marker: Marker3D
var _model: Node3D
var _rig: Skeleton3D
var _player: AnimationPlayer
var _old_local := Transform3D.IDENTITY
var _original := Transform3D.IDENTITY
var _old_anim := &""
var _old_time := 0.0
var _old_speed := 1.0
var _old_playing := false
var _clips := {}
var _bones: Array[Transform3D] = []
var _pelvis_offset := Vector3(0.0,-0.35,0.0)


func start(model: Node3D, frame: Node3D, seat: Marker3D, walk_at: Vector3, via: PackedVector3Array,
		vehicle_side: float, bike: bool, getting_out: bool) -> bool:
	if not is_instance_valid(model) or not is_instance_valid(frame) or not is_instance_valid(seat):
		return false
	_model = model
	_frame = frame
	_marker = seat
	_is_bike = bike
	exiting = getting_out
	side = vehicle_side
	standing_at = walk_at
	_approach = via.duplicate()
	_original = model.global_transform
	_old_local = model.transform
	_duration = BIKE_SECONDS if bike else CAR_SECONDS
	_elapsed = 0.0
	var walk_distance := 0.0
	if not exiting:
		_approach.insert(0,_original.origin)
		_approach.append(standing_at)
		for i in range(1,_approach.size()):
			walk_distance += _approach[i-1].distance_to(_approach[i])
	# No canned teleport into the sill: the same player walks to the latch first.
	_approach_seconds = 0.0 if walk_distance < 0.14 else clampf(walk_distance / 2.10,0.16,3.5)
	_find_animation()
	active = true
	update(0.0)
	return true


func _find_animation() -> void:
	var animator := _model.find_child("HumanoidAnimator",true,false) as HumanoidAnimator
	if animator == null:
		return
	_rig = animator.get_skeleton()
	_player = animator.get_player()
	if not is_instance_valid(_player) or not is_instance_valid(_rig):
		return
	_old_anim = _player.assigned_animation
	_old_speed = _player.speed_scale
	_old_playing = _player.is_playing()
	_old_time = _player.current_animation_position if _player.has_animation(_old_anim) else 0.0
	for i in _rig.get_bone_count():
		_bones.append(_rig.get_bone_pose(i))
	for name: StringName in _player.get_animation_list():
		var leaf := String(name).get_file().to_lower()
		for logical: String in CLIPS:
			if leaf == CLIPS[logical]:
				_clips[logical] = name
	# Old, already supported roster rigs have a walk/interaction clip but no UAL sit.
	for key: String in ["step","interact"]:
		if not _clips.has(key):
			var fallback := animator.clip_for(HumanoidClipMap.WALK if key == "step" else HumanoidClipMap.INTERACT)
			if not fallback.is_empty():
				_clips[key] = fallback
	var hips := _rig.find_bone("pelvis")
	if hips < 0:
		return
	_sample(_clips.get("sit", &""),0.94)
	_pelvis_offset = _model.to_local(_rig.to_global(_rig.get_bone_global_pose(hips).origin))


func _sample(name: StringName, progress: float) -> bool:
	if name.is_empty() or not is_instance_valid(_player) or not _player.has_animation(name):
		return false
	if _player.assigned_animation != name:
		_player.play(name,0.0)
		_player.advance(0.0)
	var length := _player.get_animation(name).length
	_player.seek(minf(progress*length,maxf(0.0,length-0.0001)),true,true)
	_player.pause()
	return true


func _set_local_delta(bone_name: String, axis: Vector3, radians: float) -> void:
	if not is_instance_valid(_rig):
		return
	var bone := _rig.find_bone(bone_name)
	if bone >= 0:
		_rig.set_bone_pose_rotation(bone,_rig.get_bone_pose_rotation(bone)*Quaternion(axis,radians))


## Time is stepped by physics so pausing or forcing a map transition never
## leaves an independent tween running or uses a freed player after a callback.
func update(delta: float) -> bool:
	if not active:
		return false
	_elapsed += delta
	if not is_instance_valid(_model) or not is_instance_valid(_frame) or not is_instance_valid(_marker):
		return true
	if not exiting and _elapsed < _approach_seconds:
		var f := clampf(_elapsed/_approach_seconds,0.0,1.0)
		var path_length := 0.0
		for i in range(1,_approach.size()):
			path_length += _approach[i-1].distance_to(_approach[i])
		var remaining := f*path_length
		var start := _approach[0]
		var target := _approach[1]
		var at := start
		for i in range(1,_approach.size()):
			start = _approach[i-1]
			target = _approach[i]
			var length := start.distance_to(target)
			if remaining <= length or i == _approach.size()-1:
				at = start.lerp(target,clampf(remaining/maxf(0.001,length),0.0,1.0))
				break
			remaining -= length
		var orientation := _heading(target-start)
		_model.global_transform = Transform3D(_original.basis.slerp(orientation,minf(f*5.0,1.0)),at)
		_sample(_clips.get("step", &""),fposmod(_elapsed*1.55,1.0))
		return false
	var raw := clampf((_elapsed-_approach_seconds)/_duration,0.0,1.0)
	var seated := _heading(-_frame.global_basis.z)
	var toward := _heading(-_frame.global_basis.x*side)
	# Keep the door fully open for the entire crossing; only the final beat closes it.
	var move := smoothstep(0.24,0.78,raw) if not _is_bike else smoothstep(0.12,0.93,raw)
	var into := 1.0-move if exiting else move
	var arch := sin(into*PI)
	var seat_origin := _marker.global_position - seated*_pelvis_offset
	var beside := standing_at
	var lean := Basis(Vector3.RIGHT,-0.40 if _is_bike else -0.13)
	var pose := toward.slerp(seated,into)*Basis.IDENTITY.slerp(lean,arch if not _is_bike else into)
	var point := beside.lerp(seat_origin,into)
	if _is_bike:
		point += Vector3.UP*(arch*0.24)
	_model.global_transform = Transform3D(pose,point)
	if _is_bike:
		# Sample a real sit bend before layering a brief swing of the far leg.
		var sampled := _sample(_clips.get("sit",&""),lerpf(0.10,0.93,into))
		if sampled:
			var far := "r" if side < 0.0 else "l"
			_set_local_delta("thigh_"+far,Vector3.RIGHT,-0.74*arch)
			_set_local_delta("thigh_"+far,Vector3.FORWARD,side*0.44*arch)
			_set_local_delta("calf_"+far,Vector3.RIGHT,0.67*arch)
	else:
		if exiting:
			_sample(_clips.get("stand",_clips.get("sit",&"")),move if _clips.has("stand") else into)
		elif raw < 0.23:
			_sample(_clips.get("interact",&""),raw/0.23*0.58)
		else:
			_sample(_clips.get("sit",&""),into*0.94)
	return raw >= 1.0


func door_fraction() -> float:
	if not active or _is_bike or _elapsed < _approach_seconds:
		return 0.0
	var t := (_elapsed-_approach_seconds)/_duration
	return smoothstep(0.07,0.25,t)*(1.0-smoothstep(0.80,0.99,t))


func _heading(forward: Vector3) -> Basis:
	var radians := atan2(forward.x,forward.z)
	return Basis(Vector3.UP,radians).scaled_local(_original.basis.get_scale())


func clear() -> void:
	if is_instance_valid(_model):
		_model.transform = _old_local
	if is_instance_valid(_player):
		_player.speed_scale = _old_speed
		if _player.has_animation(_old_anim):
			_player.play(_old_anim,0.0)
			_player.advance(0.0)
			_player.seek(_old_time,true,true)
			if not _old_playing:
				_player.pause()
	if is_instance_valid(_rig) and _rig.get_bone_count() == _bones.size():
		for i in _bones.size():
			_rig.set_bone_pose(i,_bones[i])
	_approach.clear()
	_model = null
	_frame = null
	_marker = null
	_player = null
	_rig = null
	_clips.clear()
	_bones.clear()
	active = false
