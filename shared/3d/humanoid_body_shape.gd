## HumanoidBodyShape — applies a character's body proportions to a humanoid model. As of the morph-target
## migration this does TWO things, and ONLY these two:
##
##   1. SURFACE SHAPE → MORPH TARGETS. Body shape comes in as morph CHANNEL VALUES (0–1, 0.5 neutral): the
##      legacy cosmetics keys (`body_shoulders`/`body_chest`/`body_hips`/`body_masc`/`body_weight`/…, via
##      BodyShapeCompat) and/or an explicit "morphs" sub-dict ({channel_id: value}). These are COMPOSED by
##      MorphComposer (Phase 1) into signed blendshape weights and applied by blendshape NAME. When the mesh
##      has no such blendshape (a placeholder body / non-morph rig) this is a clean no-op — so the data keeps
##      round-tripping while the sculpted body_v1 catches up.
##
##   2. SKELETAL SCALE → BONES. Bones are retained ONLY for height / limb-length scale. Phase 1 reads the
##      normalized keys `body_height` / `body_limb` (0–1, 0.5 neutral) and converts them to bone pose-scale
##      multipliers; the legacy multiplier keys (`height` / `arm_length` / `leg_length`, 1.0 neutral) are
##      still accepted for back-compat. Pose scales are re-asserted every frame AFTER the AnimationPlayer
##      writes its pose (glTF bakes scale tracks that would otherwise wipe a one-shot set).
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

## MeshInstance3D meta key tagging which morph NAMESPACE a mesh accepts: "face" (head mesh → face.* only),
## "body" (body mesh → body.* only), or absent/"" (takes everything — the legacy single-mesh body). Set by
## CharacterAssembler when it welds a separate head, so morphs route to the correct mesh (character Phase 3).
const MORPH_NS_META: StringName = &"morph_ns"

## Neutral skeletal multiplier (no scale change). Legacy multiplier keys default to this.
const NEUTRAL_SCALE: float = 1.0

## Conservative clamp on the bone-scale multipliers this component applies.
const MIN_SCALE: float = 0.5
const MAX_SCALE: float = 2.0

## How far a normalized skeletal value (0–1, 0.5 neutral) pushes the bone-scale multiplier from 1.0:
## v=0 → 1-RANGE, v=0.5 → 1.0, v=1 → 1+RANGE. Conservative ±15% pending an in-editor tune.
const SKELETAL_NORM_RANGE: float = 0.15

## Normalized skeletal key (0–1, 0.5 neutral) → the bone groups it uniformly scales. `body_limb` drives BOTH
## arms and legs together (the BUILD tab's single "Limb Length" control). UNIFORM scale is used (not a per-
## axis stretch) because bone-local axes differ across rigs; conservative starting values (see the doc).
const _SKELETAL_NORM: Dictionary = {
	"body_height": [
		["pelvis", "Hips", "spine05", "mixamorig:Hips", "Root", "root"],
	],
	"body_limb": [
		["upperarm01.L", "upperarm.L", "UpperArm.L", "upperarm_l", "mixamorig:LeftArm"],
		["upperarm01.R", "upperarm.R", "UpperArm.R", "upperarm_r", "mixamorig:RightArm"],
		["upperleg01.L", "upperleg.L", "UpperLeg.L", "thigh_l", "mixamorig:LeftUpLeg"],
		["upperleg01.R", "upperleg.R", "UpperLeg.R", "thigh_r", "mixamorig:RightUpLeg"],
	],
}

## Legacy multiplier keys (1.0 neutral) → bone groups, accepted for back-compat (Phase 0 CharacterDefinition
## skeletal dicts). Same bone candidates as the normalized table.
const _SKELETAL_MULT: Dictionary = {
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

	# Skeletal scale (height / limb), bones only. Normalized keys first (the Phase 1 canonical form), then
	# the legacy multiplier keys for back-compat. A later key wins on the same bone (legacy overrides), but
	# the two key sets don't overlap in practice.
	for key: String in _SKELETAL_NORM:
		if shape.has(key):
			_apply_scale_group(_SKELETAL_NORM[key] as Array, _norm_to_mult(float(shape[key])))
	for key: String in _SKELETAL_MULT:
		if shape.has(key):
			_apply_scale_group(_SKELETAL_MULT[key] as Array, clampf(float(shape[key]), MIN_SCALE, MAX_SCALE))
	set_process(not _scales.is_empty())


## Sets a uniform pose scale on each resolved bone in `groups`, recording the non-neutral ones for the
## per-frame re-assert. A neutral multiplier resets the bone to 1.0 without scheduling upkeep.
func _apply_scale_group(groups: Array, mult: float) -> void:
	var scale: Vector3 = Vector3.ONE * mult
	var is_neutral: bool = is_equal_approx(mult, NEUTRAL_SCALE)
	for candidates: Variant in groups:
		var idx: int = _resolve_bone(_skeleton, candidates as Array)
		if idx < 0:
			continue
		_skeleton.set_bone_pose_scale(idx, scale)
		if not is_neutral:
			_scales[idx] = scale


## Normalized skeletal value (0–1, 0.5 neutral) → bone-scale multiplier (1.0 neutral), clamped.
func _norm_to_mult(v: float) -> float:
	var mult: float = 1.0 + (clampf(v, 0.0, 1.0) - 0.5) * 2.0 * SKELETAL_NORM_RANGE
	return clampf(mult, MIN_SCALE, MAX_SCALE)


func _process(_delta: float) -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		set_process(false)
		return
	for idx: int in _scales:
		_skeleton.set_bone_pose_scale(idx, _scales[idx])


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## Gathers morph CHANNEL VALUES from `shape` (legacy body_* cosmetics keys via BodyShapeCompat, plus any
## explicit "morphs" sub-dict {channel_id: value} on the new path), COMPOSES them into signed blendshape
## weights via MorphComposer, and writes those weights by blendshape NAME on every mesh under the model that
## carries the matching blendshape. No-op for absent blendshapes (placeholder body), so always safe to call.
func _apply_morphs(shape: Dictionary) -> void:
	var channels: Dictionary = BodyShapeCompat.to_channel_values(shape)
	var explicit: Variant = shape.get("morphs", null)
	if explicit is Dictionary:
		for ch: Variant in (explicit as Dictionary):
			var cid: StringName = StringName(str(ch))
			if MorphRegistry.has_channel(cid):
				channels[cid] = MorphRegistry.clamp_value(cid, float((explicit as Dictionary)[ch]))
	if _model_root == null:
		return
	# Compose channel values → { blendshape name : signed weight }. Skip when there is nothing to drive.
	if channels.is_empty():
		return
	var by_name: Dictionary = MorphComposer.compose(channels)
	if by_name.is_empty():
		return
	for n: Node in _model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_blend_shape_count() == 0:
			continue
		# Per-mesh morph ROUTING (character Phase 3): a mesh tagged MORPH_NS_META = "face" (the head) only
		# takes face.* blendshapes, "body" only body.*, untagged takes everything (back-compat). This is what
		# keeps face.* off the body and body.* off the head once the head is split into its own mesh.
		var mesh_ns: String = str(mi.get_meta(MORPH_NS_META, ""))
		for bs_name: String in by_name:
			if not _ns_allows(mesh_ns, bs_name):
				continue
			var bidx: int = mi.find_blend_shape_by_name(bs_name)
			if bidx != -1:
				mi.set_blend_shape_value(bidx, float(by_name[bs_name]))


## True when a mesh tagged `mesh_ns` ("head" / "body" / "") should receive the blendshape `bs_name`. Head
## meshes take only face.* shapes, body meshes only body.*; an unknown/untagged mesh or a blendshape no
## channel claims passes through (so custom shapes and the legacy single-mesh body still work).
static func _ns_allows(mesh_ns: String, bs_name: String) -> bool:
	if mesh_ns == "":
		return true
	var bs_ns: String = MorphRegistry.namespace_of_blend_shape(bs_name)
	if bs_ns == "":
		return true
	return bs_ns == mesh_ns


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
