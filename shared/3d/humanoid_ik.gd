## HumanoidIK — optional inverse-kinematics for a standard humanoid Skeleton3D, reusable by any layer
## (overworld player, minigame units) the same way HumanoidAnimator is.
##
## Two independent, OFF-BY-DEFAULT features (they cost CPU every frame and this project targets the
## Compatibility renderer on integrated GPUs / 4 GB RAM, so they are opt-in like sun shadows):
##
##   • Head look-at  — the head (optionally chest) turns to face a target Node3D (camera focus, a
##     conversation partner, an aim point). Built on Godot's LookAtModifier3D when present; degrades
##     to nothing on engine builds without it. Cheap; the natural one to enable first.
##   • Foot placement — each foot is ray-cast to the ground and a two-bone SkeletonIK3D solver plants
##     it on slopes / steps so feet don't float or sink. Heavier; leave off except on the hero/player.
##
## Both are wired by BONE NAME against the shared rig (Head / Foot.L / Foot.R / UpperLeg.*), with
## generous name candidates so other humanoid rigs (Mixamo "mixamo:Head", etc.) resolve too. Every
## engine call is guarded so a missing class or renamed property disables the feature instead of
## crashing — safe to leave in the scene even when unused.
##
## This is scaffolding: the solver wiring and bone resolution are complete and reusable, but the
## per-rig fine-tuning (magnet/knee poles, look limits, foot offset) wants a pass in the editor once a
## Godot binary is available. See docs/systems/character/animation.md.
class_name HumanoidIK
extends Node

## Bone-name candidates per logical joint, first match wins (lower-cased compare against the rig's
## bone names). Covers the shipped Quaternius rig plus common Mixamo / generic names.
const _BONES: Dictionary = {
	&"head":     ["head", "mixamorig:head", "neck_01"],
	&"chest":    ["chest", "spine_02", "spine2", "upperchest", "mixamorig:spine2"],
	&"foot_l":   ["foot.l", "foot_l", "lefttoe", "leftfoot", "mixamorig:leftfoot", "ankle.l"],
	&"foot_r":   ["foot.r", "foot_r", "righttoe", "rightfoot", "mixamorig:rightfoot", "ankle.r"],
	&"shin_l":   ["lowerleg.l", "lowerleg_l", "leftleg", "calf.l", "mixamorig:leftleg", "shin.l"],
	&"shin_r":   ["lowerleg.r", "lowerleg_r", "rightleg", "calf.r", "mixamorig:rightleg", "shin.r"],
	&"thigh_l":  ["upperleg.l", "upperleg_l", "leftupleg", "thigh.l", "mixamorig:leftupleg"],
	&"thigh_r":  ["upperleg.r", "upperleg_r", "rightupleg", "thigh.r", "mixamorig:rightupleg"],
}

## How far above/below each foot to search for ground when foot IK is on.
const FOOT_RAY_UP: float = 0.5
const FOOT_RAY_DOWN: float = 1.0
## Vertical offset from the ground hit to the ankle target (ankle sits this far above the sole).
const FOOT_ANKLE_OFFSET: float = 0.12
## Layers the foot ray tests (defaults to the world/terrain layer 1).
const FOOT_RAY_MASK: int = 1

var _skeleton: Skeleton3D = null
var _look_target: Node3D = null

var _look_mod: SkeletonModifier3D = null      # LookAtModifier3D instance, or null when unavailable
var _foot_enabled: bool = false
var _foot_l: SkeletonIK3D = null
var _foot_r: SkeletonIK3D = null
var _foot_l_target: Marker3D = null
var _foot_r_target: Marker3D = null


## Creates a HumanoidIK for `skeleton` and parents it UNDER the skeleton (so the modifier/solver
## children it spawns run in the skeleton's modifier stack). Both features start disabled. Returns
## null when `skeleton` is null.
static func attach(skeleton: Skeleton3D, look_target: Node3D = null) -> HumanoidIK:
	if skeleton == null:
		return null
	var ik := HumanoidIK.new()
	ik.name = "HumanoidIK"
	ik._skeleton = skeleton
	ik._look_target = look_target
	skeleton.add_child(ik)
	return ik


# ── Head look-at ────────────────────────────────────────────────────────────────────────────────

## Enables/disables the head look-at modifier, building it lazily the first time it's enabled.
func set_look_enabled(on: bool) -> void:
	if on and _look_mod == null:
		_build_look()
	if _look_mod != null:
		_look_mod.active = on


## Retargets the head look-at (e.g. follow the camera focus, then a quest NPC, then back). Uses set()
## (not direct property access) because target_node lives on the LookAtModifier3D subclass, not the
## SkeletonModifier3D static type of _look_mod.
func set_look_target(target: Node3D) -> void:
	_look_target = target
	if _look_mod != null and target != null and ("target_node" in _look_mod):
		_look_mod.set("target_node", _look_mod.get_path_to(target))


## Builds a LookAtModifier3D bound to the head bone, if the engine provides the class. All property
## writes are guarded so a property renamed across engine versions disables the feature rather than
## erroring.
func _build_look() -> void:
	if not ClassDB.class_exists("LookAtModifier3D"):
		push_warning("HumanoidIK: LookAtModifier3D unavailable on this engine build — head look-at disabled.")
		return
	var head: StringName = _bone_name(&"head")
	if head == &"":
		return
	var mod: Object = ClassDB.instantiate("LookAtModifier3D")
	if not (mod is SkeletonModifier3D):
		return
	_look_mod = mod as SkeletonModifier3D
	_look_mod.name = "HeadLookAt"
	if "bone_name" in _look_mod:
		_look_mod.set("bone_name", head)
	_skeleton.add_child(_look_mod)
	if _look_target != null and ("target_node" in _look_mod):
		_look_mod.set("target_node", _look_mod.get_path_to(_look_target))
	_look_mod.active = false


# ── Foot placement ────────────────────────────────────────────────────────────────────────────────

## Enables/disables ground-conforming foot IK, building the two solvers lazily on first enable.
func set_foot_enabled(on: bool) -> void:
	if on and _foot_l == null:
		_build_feet()
	_foot_enabled = on and _foot_l != null
	if _foot_l != null:
		if _foot_enabled:
			_foot_l.start()
			_foot_r.start()
		else:
			_foot_l.stop()
			_foot_r.stop()


## Advance foot IK one frame — ray-cast each foot to the ground and move its solver target. The owner
## calls this from _physics_process ONLY when foot IK is on; it early-outs otherwise.
func tick(_delta: float) -> void:
	if not _foot_enabled or _skeleton == null:
		return
	_solve_foot(_foot_l, _foot_l_target, &"foot_l")
	_solve_foot(_foot_r, _foot_r_target, &"foot_r")


func _build_feet() -> void:
	_foot_l_target = _make_target("FootTargetL")
	_foot_r_target = _make_target("FootTargetR")
	_foot_l = _make_foot_solver("FootIK_L", &"thigh_l", &"foot_l", _foot_l_target)
	_foot_r = _make_foot_solver("FootIK_R", &"thigh_r", &"foot_r", _foot_r_target)


func _make_target(node_name: String) -> Marker3D:
	var m := Marker3D.new()
	m.name = node_name
	# Parent the targets to the skeleton's parent so they live in model space, not bone space.
	var host: Node = _skeleton.get_parent() if _skeleton.get_parent() != null else _skeleton
	host.add_child(m)
	return m


## Two-bone SkeletonIK3D from the thigh down to the foot, solving toward `target`. Returns null when
## either bone is missing on this rig (foot IK then stays off for that leg).
func _make_foot_solver(node_name: String, thigh_key: StringName, foot_key: StringName, target: Marker3D) -> SkeletonIK3D:
	var root_bone: StringName = _bone_name(thigh_key)
	var tip_bone: StringName = _bone_name(foot_key)
	if root_bone == &"" or tip_bone == &"":
		return null
	var ik := SkeletonIK3D.new()
	ik.name = node_name
	ik.root_bone = root_bone
	ik.tip_bone = tip_bone
	if "use_magnet" in ik:
		ik.use_magnet = true
		# Push the knee forward (model -Z) so the leg bends naturally rather than backward.
		ik.magnet = Vector3(0.0, 0.0, -1.0)
	ik.target_node = ik.get_path_to(target)
	_skeleton.add_child(ik)
	return ik


## Ray-cast straight down at the foot's current world position and slide its target to the ground.
func _solve_foot(ik: SkeletonIK3D, target: Marker3D, foot_key: StringName) -> void:
	if ik == null or target == null:
		return
	var bone_idx: int = _bone_index(foot_key)
	if bone_idx < 0:
		return
	var world: World3D = _skeleton.get_world_3d()
	if world == null:
		return
	var foot_xform: Transform3D = _skeleton.global_transform * _skeleton.get_bone_global_pose(bone_idx)
	var foot_pos: Vector3 = foot_xform.origin
	var from: Vector3 = foot_pos + Vector3.UP * FOOT_RAY_UP
	var to: Vector3 = foot_pos - Vector3.UP * FOOT_RAY_DOWN
	var query := PhysicsRayQueryParameters3D.create(from, to, FOOT_RAY_MASK)
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		# No ground found in range — keep the animated foot (target rides with it).
		target.global_position = foot_pos
		return
	var ground: Vector3 = hit["position"]
	target.global_position = Vector3(foot_pos.x, ground.y + FOOT_ANKLE_OFFSET, foot_pos.z)


# ── Bone resolution ───────────────────────────────────────────────────────────────────────────────

## Resolved bone NAME for a logical joint key, or &"" when this rig has none.
func _bone_name(key: StringName) -> StringName:
	var idx: int = _bone_index(key)
	return StringName(_skeleton.get_bone_name(idx)) if idx >= 0 else &""


## Resolved bone INDEX for a logical joint key (case-insensitive against the candidates), or -1.
func _bone_index(key: StringName) -> int:
	if _skeleton == null:
		return -1
	var candidates: Array = _BONES.get(key, [])
	# Exact (case-insensitive) match first.
	for cand: Variant in candidates:
		var needle: String = str(cand).to_lower()
		for i: int in range(_skeleton.get_bone_count()):
			if _skeleton.get_bone_name(i).to_lower() == needle:
				return i
	return -1
