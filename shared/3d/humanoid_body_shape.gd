## HumanoidBodyShape — applies a character's body proportions to a humanoid model. As of the morph-target
## migration (character Phase 0) this does TWO things, and ONLY these two:
##
##   1. SURFACE SHAPE → MORPH TARGETS. The interim "gender slider" keys (`body_shoulders` / `body_chest` /
##      `body_hips`) no longer scale bones. They route through BodyShapeCompat to MorphRegistry channel ids
##      and are applied as BLENDSHAPE WEIGHTS on the body mesh (resolved by the channel's blend_shape name).
##      A caller on the new path may also pass already-resolved morphs under a "morphs" sub-dict. When the
##      mesh has no such blendshape (the Phase-0 placeholder body, or any non-morph rig) this is a clean
##      no-op — so the slider keeps round-tripping with zero data loss while the sculpted body_v1 catches up.
##
##   2. SKELETAL SCALE → BONES. Bones are now retained ONLY for height / limb-length scale, read from the
##      `height` / `arm_length` / `leg_length` keys (each a multiplier, 1.0 = neutral). These are bone pose
##      scales, re-asserted every frame AFTER the AnimationPlayer writes its pose (glTF bakes scale tracks
##      that would otherwise wipe a one-shot set), exactly as the old shoulder/chest/hip scaling was.
##
## DEPRECATION NOTE: the previous behaviour — scaling clavicle / chest / pelvis bones to fake a gender
## silhouette — is REMOVED. Surface shape (gender, weight, muscle, chest, hips, and all face shape) is morph
## territory now (see docs/CHARACTER_ANIMATION.md → §14 and plugin_api/character/). The old cosmetics keys
## are NOT deleted: they still feed morphs through the compat shim and read back losslessly.
##
## Reusable + autoload-free like the other shared/3d/humanoid_* components. Bones resolve by name with
## candidates (UE-Mannequin / Quaternius / Mixamo / MakeHuman), so it no-ops cleanly on a rig that lacks
## them. Morph application is by blendshape name, equally rig-tolerant.
class_name HumanoidBodyShape
extends Node

## Node name used under the model root, so attach() can find/reuse a prior instance.
const NODE_NAME: String = "HumanoidBodyShape"

## Neutral skeletal multiplier (no scale change). Height / limb keys default to this.
const NEUTRAL_SCALE: float = 1.0

## Conservative clamp on skeletal multipliers, matching CharacterDefinition.skeletal_scale.
const MIN_SCALE: float = 0.5
const MAX_SCALE: float = 2.0

## Skeletal-scale regions: a shape key → the bone groups it uniformly scales. UNIFORM scale is used (not a
## per-axis stretch) because bone-local axes differ across rigs; this is axis-agnostic and is a conservative
## starting value pending an in-editor tune (see docs/CHARACTER_ANIMATION.md). Scaling a region's root bone
## carries its children, so `arm_length` lengthens the whole arm, `leg_length` the whole leg, and `height`
## the whole body.
const _SKELETAL: Dictionary = {
	"height": [
		["pelvis", "Hips", "spine05", "mixamorig:Hips", "Root", "root"],
	],
	"arm_length": [
		["upperarm01.L", "upperarm.L", "UpperArm.L", "upperarm_l", "mixamorig:LeftArm"],
		["upperarm01.R", "upperarm.R", "UpperArm.R", "upperarm_r", "mixamorig:RightArm"],
	],
	"leg_length": [
		["upperleg01.L", "upperleg.L", "UpperLeg.L", "thigh_l", "mixamorig:LeftUpLeg"],
		["upperleg01.R", "upperleg.R", "UpperLeg.R", "thigh_r", "mixamorig:RightUpLeg"],
	],
}

## The rig this instance reshapes.
var _skeleton: Skeleton3D = null

## The model root (so morph application can walk every MeshInstance3D, not just skeleton children).
var _model_root: Node = null

## bone_idx (int) → Vector3 scale to RE-ASSERT every frame. Holds only non-neutral skeletal scales, so it
## is empty for a default-height body (no per-frame cost — the common case).
var _scales: Dictionary = {}


## Ensures a HumanoidBodyShape node exists under `model_root` bound to its skeleton, applies the body
## `shape` (a cosmetics-style dict — see the class doc for the keys it reads), and returns it (null when the
## model has no Skeleton3D — the procedural placeholder / a non-rigged model). Safe to call repeatedly: it
## reuses the existing node, so re-applying on a cosmetic change or live slider drag retargets the same node.
static func attach(model_root: Node, shape: Dictionary) -> HumanoidBodyShape:
	if model_root == null:
		return null
	var skel: Skeleton3D = _find_skeleton(model_root)
	if skel == null:
		return null
	var node: HumanoidBodyShape = model_root.get_node_or_null(NodePath(NODE_NAME)) as HumanoidBodyShape
	if node == null:
		node = HumanoidBodyShape.new()
		node.name = NODE_NAME
		# Run AFTER the AnimationPlayer's pose write each frame so our scaling wins over any scale track.
		node.process_priority = 500
		model_root.add_child(node)
	node._skeleton = skel
	node._model_root = model_root
	node.set_shape(shape)
	return node


## Retargets to a new `shape`: (1) applies surface morphs as blendshape weights (once — animation doesn't
## touch them), and (2) sets the height/limb skeletal scales, keeping the non-neutral ones for the per-frame
## re-assert and toggling _process accordingly (off when all scales are neutral — no upkeep, no cost).
func set_shape(shape: Dictionary) -> void:
	_scales.clear()
	if _skeleton == null or not is_instance_valid(_skeleton):
		set_process(false)
		return

	_apply_morphs(shape)

	# Skeletal scale (height / limb), bones only.
	for key: String in _SKELETAL:
		var mult: float = clampf(float(shape.get(key, NEUTRAL_SCALE)), MIN_SCALE, MAX_SCALE)
		var scale: Vector3 = Vector3.ONE * mult
		var is_neutral: bool = is_equal_approx(mult, NEUTRAL_SCALE)
		for candidates: Variant in _SKELETAL[key]:
			var idx: int = _resolve_bone(_skeleton, candidates as Array)
			if idx < 0:
				continue
			_skeleton.set_bone_pose_scale(idx, scale)
			if not is_neutral:
				_scales[idx] = scale
	set_process(not _scales.is_empty())


func _process(_delta: float) -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		set_process(false)
		return
	for idx: int in _scales:
		_skeleton.set_bone_pose_scale(idx, _scales[idx])


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## Resolves the surface morph weights from `shape` (legacy body_* keys via the compat shim, plus any
## explicit "morphs" sub-dict on the new path) and writes them as blendshape values on every mesh under the
## model that carries the matching blendshape. No-op for absent blendshapes (Phase-0 placeholder body), so
## this is always safe to call.
func _apply_morphs(shape: Dictionary) -> void:
	var weights: Dictionary = BodyShapeCompat.to_morph_weights(shape)
	var explicit: Variant = shape.get("morphs", null)
	if explicit is Dictionary:
		for ch: Variant in (explicit as Dictionary):
			var cid: StringName = StringName(str(ch))
			if MorphRegistry.has_channel(cid):
				weights[cid] = MorphRegistry.clamp_value(cid, float((explicit as Dictionary)[ch]))
	if weights.is_empty() or _model_root == null:
		return
	# Resolve each channel id to its blendshape name once, then stamp it onto every mesh that has it.
	var by_name: Dictionary = {}  # blendshape name (String) → weight (float)
	for cid: Variant in weights:
		var name: String = MorphRegistry.blend_shape_name(StringName(str(cid)))
		if name != "":
			by_name[name] = float(weights[cid])
	if by_name.is_empty():
		return
	for n: Node in _model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_blend_shape_count() == 0:
			continue
		for bs_name: String in by_name:
			var bidx: int = mi.find_blend_shape_by_name(bs_name)
			if bidx != -1:
				mi.set_blend_shape_value(bidx, float(by_name[bs_name]))


## The bone index of the first present candidate (exact match first, then case-insensitive), or -1.
static func _resolve_bone(skeleton: Skeleton3D, candidates: Array) -> int:
	for cand: Variant in candidates:
		var idx: int = skeleton.find_bone(str(cand))
		if idx != -1:
			return idx
	for cand: Variant in candidates:
		var needle: String = str(cand).to_lower()
		for i: int in range(skeleton.get_bone_count()):
			if skeleton.get_bone_name(i).to_lower() == needle:
				return i
	return -1


## First Skeleton3D anywhere under `model_root`, or null.
static func _find_skeleton(model_root: Node) -> Skeleton3D:
	var found: Array[Node] = model_root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return null
	return found[0] as Skeleton3D
