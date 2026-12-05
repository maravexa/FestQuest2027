## A short in-memory history of clear, supported poses. This is not a spawn
## search: a vehicle cannot recover onto a road deck it has never occupied.
extends RefCounted

const INTERVAL := 0.10
const STALL_SECONDS := 0.55
const MAX_AGE := 3.5
const MAX_RANGE := 18.0
const MIN_BURIED_DEPTH := 0.27
const MAX_POSES := 32

var _poses: Array[Dictionary] = []
var _elapsed := 0.0
var _next := 0.0
var _stall := 0.0


func reset() -> void:
	_poses.clear()
	_elapsed = 0.0
	_next = 0.0
	_stall = 0.0


func tick(dt: float, pose: Transform3D, eligible: bool, grounded: bool,
		wants_motion: bool, planar_mps: float, probe: Callable, revalidate: Callable) -> Variant:
	_elapsed += dt
	while not _poses.is_empty() and _elapsed-float(_poses.front().time)>MAX_AGE:
		_poses.pop_front()
	if not eligible:
		_stall=0.0
		return null
	if wants_motion and planar_mps<0.45:
		_stall+=dt
	else:
		_stall=0.0
	if _elapsed<_next or (not grounded and _stall<STALL_SECONDS):
		return null
	_next=_elapsed+INTERVAL
	var road := int(probe.call(pose))
	if road==0 and grounded:
		# Skip duplicate stationary transforms, but keep a recent verified
		# sample when held here. Never promotion from a buried position.
		if not _poses.is_empty() and (_poses.back().pose as Transform3D).origin.distance_to(pose.origin)<0.30:
			_poses[_poses.size()-1]={"pose":pose,"time":_elapsed}
		else:
			_poses.append({"pose":pose,"time":_elapsed})
			if _poses.size()>MAX_POSES:
				_poses.pop_front()
	if road!=1 or _stall<STALL_SECONDS:
		return null
	for i in range(_poses.size()-1,-1,-1):
		var safe: Transform3D=_poses[i].pose
		var distance:=safe.origin.distance_to(pose.origin)
		# Discard the most recent nearby poses that would retry the same
		# seam. Reject unloaded/occupied supports instead of pushing up.
		if distance<2.0 or distance>MAX_RANGE or absf(safe.origin.y-pose.origin.y)>1.5:
			continue
		if revalidate.call(safe):
			reset()
			return safe
	return null
