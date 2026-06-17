## HumanoidBodyShape — the granular "gender slider": reshapes a humanoid rig's proportions by scaling
## a few key bones' POSE SCALE (shoulders / chest / hips), so the body can read more feminine or more
## masculine — or an androgynous blend in the middle — WITHOUT a second mesh or any morph targets.
##
## Why bone scaling (not blend shapes): the shipped Universal Base bodies are two separate sculpts on
## ONE shared rig and carry no morph targets, and there is no Godot binary here to author/validate
## morphs (see CLAUDE.md). Scaling bone poses needs no new assets, and — crucially — SKINNED content
## (the body skin AND worn outfits, which rebind to these same bones in HumanoidCosmetics) follows the
## scaling for free. Rigid bone-mounted gear (HumanoidAttachments) follows the moved bones too; its
## per-item grip offset may want a small editor tune at the extremes (a listed follow-up).
##
## Three regions, each a value in [0, 1] with 0.5 = NEUTRAL. The fem/masc scale endpoints are symmetric
## about Vector3.ONE, so the neutral midpoint leaves the base body EXACTLY as authored (scale 1,1,1) —
## the slider biases proportions RELATIVE to whichever base body (The Hero / The Heroine) is selected;
## it does not swap the underlying silhouette (that would need the blend-shape route).
##
## Persistence is a frame node: animation clips often carry per-bone scale tracks (glTF bakes TRS on
## every bone), and an identity scale track would wipe a one-shot `set_bone_pose_scale`. So this runs as
## a Node parented under the model root with a high process_priority, RE-ASSERTING the non-neutral
## scales every frame AFTER the AnimationPlayer has written its pose. Neutral regions need no upkeep, so
## a fully-neutral body disables _process entirely (zero per-frame cost — the common case).
##
## Reusable + autoload-free like the other shared/3d/humanoid_* components. Bones resolve by name with
## candidates (UE-Mannequin `clavicle_l`/`spine_03`/`pelvis`, Quaternius `Shoulder.L`/`Chest`/`Hips`,
## Mixamo `mixamorig:*`), so it no-ops cleanly on a rig that lacks them.
class_name HumanoidBodyShape
extends Node

## Node name used under the model root, so attach() can find/reuse a prior instance.
const NODE_NAME: String = "HumanoidBodyShape"

## The midpoint value: androgynous / base body unchanged. Each region's value is in [0, 1].
const NEUTRAL: float = 0.5

## region → { bones: [ [candidate names], ... ], fem: Vector3 (value 0), masc: Vector3 (value 1) }.
## A region may target several bone groups (shoulders = both clavicles). fem/masc are symmetric about
## Vector3.ONE so value 0.5 yields no scaling. Uniform-ish scales keep this axis-agnostic across rigs
## whose bone-local axes differ; the exact magnitudes are conservative starting values and want an
## in-editor pass (see docs/CHARACTER_ANIMATION.md).
const _REGIONS: Dictionary = {
	&"shoulders": {
		"bones": [
			["clavicle_l", "Shoulder.L", "shoulder_l", "mixamorig:leftshoulder"],
			["clavicle_r", "Shoulder.R", "shoulder_r", "mixamorig:rightshoulder"],
		],
		"fem": Vector3(0.90, 0.93, 0.90),
		"masc": Vector3(1.10, 1.07, 1.10),
	},
	&"chest": {
		"bones": [
			["spine_03", "Chest", "spine_02", "upperchest", "mixamorig:spine2"],
		],
		"fem": Vector3(0.95, 0.98, 0.95),
		"masc": Vector3(1.05, 1.02, 1.05),
	},
	&"hips": {
		"bones": [
			["pelvis", "Hips", "mixamorig:hips"],
		],
		# Feminine reads WIDER at the hips, masculine narrower — so this region's endpoints invert.
		"fem": Vector3(1.07, 1.00, 1.05),
		"masc": Vector3(0.93, 1.00, 0.95),
	},
}

## The rig this instance reshapes.
var _skeleton: Skeleton3D = null

## bone_idx (int) → Vector3 scale to RE-ASSERT every frame. Holds only the non-neutral bones (neutral
## ones are set once in set_shape and need no per-frame upkeep), so it's empty for a default body.
var _scales: Dictionary = {}


## Ensures a HumanoidBodyShape node exists under `model_root` bound to its skeleton, sets the target
## `shape` ({ shoulders, chest, hips } each 0..1; missing keys default to NEUTRAL), and returns it
## (null when the model has no Skeleton3D — the procedural placeholder body / a non-rigged model).
## Safe to call repeatedly: it reuses the existing node, so re-applying on a cosmetic change or live
## slider drag just retargets the same node.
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
	node.set_shape(shape)
	return node


## Retargets to a new `shape`. Sets every resolved bone's pose scale ONCE (so a region returned to
## neutral is reset to 1,1,1), then keeps only the non-neutral bones for the per-frame re-assert and
## toggles _process accordingly (off when fully neutral — no upkeep, no cost).
func set_shape(shape: Dictionary) -> void:
	_scales.clear()
	if _skeleton == null or not is_instance_valid(_skeleton):
		set_process(false)
		return
	for region: StringName in _REGIONS:
		var v: float = clampf(float(shape.get(region, NEUTRAL)), 0.0, 1.0)
		var spec: Dictionary = _REGIONS[region]
		var scale: Vector3 = (spec["fem"] as Vector3).lerp(spec["masc"] as Vector3, v)
		var is_neutral: bool = scale.is_equal_approx(Vector3.ONE)
		for candidates: Variant in spec["bones"]:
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


# ── Internal helpers ─────────────────────────────────────────────────────────────────────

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
