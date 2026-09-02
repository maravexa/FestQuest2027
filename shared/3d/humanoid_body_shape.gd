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
##   2. SKELETAL SCALE → BONES + NODE. Bones/skeleton are retained ONLY for stature: overall size, vertical
##      height, and the (now split) arm / leg length. Phase 1 reads the normalized keys `body_scale` (uniform
##      overall size), `body_height` (VERTICAL-only — a Y scale on the skeleton node so the body grows taller,
##      not wider), and `body_arm` / `body_leg` (0–1, 0.5 neutral), converting them to scale multipliers; the
##      pre-split `body_limb` key (drives both arm + leg) and the legacy multiplier keys (`height` /
##      `arm_length` / `leg_length`, 1.0 neutral) are still accepted for back-compat. Bone pose scales are
##      re-asserted every frame AFTER the AnimationPlayer writes its pose (glTF bakes scale tracks that would
##      otherwise wipe a one-shot set); the node Y scale needs no animation defence but is re-asserted too.
##
## DEPRECATION NOTE: the previous behaviour — scaling clavicle / chest / pelvis bones to fake a gender
## silhouette — is REMOVED. Surface shape (gender, weight, muscle, chest, hips, and all face shape) is morph
## territory now (see docs/systems/character/animation.md → §14 and plugin_api/character/). The old cosmetics keys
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

## Head-size channel (`head_size`, 0–1, 0.5 = neutral like the other body axes) → a UNIFORM pose-scale on
## the Head bone, so the head (and everything skinned to it — face, eyes, hair, brows) grows while the neck
## stays put. ENLARGEMENT-ONLY: the lower half can't shrink below the base head (0.5 → 1.0×), and the upper
## half 0.5..1.0 maps to 1.0..HEAD_MAX_SCALE for a fine, granular enlarge. Bypasses the MIN/MAX_SCALE clamp.
const HEAD_SIZE_KEY: String = "head_size"
## Creator-slider ceiling: at most 1.8× the base MakeHuman head (a subtle, granular control — NOT the cheat).
const HEAD_MAX_SCALE: float = 1.8
## The global "Big Head" CHEAT head scale (GoldenEye-007 style) — far bigger than the creator slider allows.
## Applied to MakeHuman-base characters everywhere when big_head_cheat is on, overriding the slider value.
const HEAD_CHEAT_SCALE: float = 3.0
const _HEAD_BONES: Array = ["Head", "head", "mixamorig:Head", "head_01", "Bip01_Head"]

## Global "Big Head" cheat toggle. When true, every MakeHuman-base HumanoidBodyShape forces the head to
## HEAD_CHEAT_SCALE regardless of its head_size slider. Toggle via set_big_head_cheat() so live instances
## re-apply immediately (overworld + every 3D mini-game).
static var big_head_cheat: bool = false

## Live instances, so set_big_head_cheat() can re-drive them all. Maintained in _enter_tree / _exit_tree.
static var _instances: Array = []

## Normalized BONE-scale keys (0–1, 0.5 neutral) → the bone groups each UNIFORMLY pose-scales. `body_scale`
## is overall stature (the pelvis/root, so it scales the whole body); `body_arm` / `body_leg` are the split
## limb-length controls. UNIFORM scale is used (not a per-axis stretch) because bone-local axes differ across
## rigs. VERTICAL height is NOT here — it is a node-level Y scale (see _apply_height). The pre-split
## `body_limb` key maps onto body_arm + body_leg in set_shape for back-compat.
const _SKELETAL_NORM: Dictionary = {
	"body_scale": [
		["pelvis", "Hips", "spine05", "mixamorig:Hips", "Root", "root"],
	],
	"body_arm": [
		["upperarm01.L", "upperarm.L", "UpperArm.L", "upperarm_l", "mixamorig:LeftArm"],
		["upperarm01.R", "upperarm.R", "UpperArm.R", "upperarm_r", "mixamorig:RightArm"],
	],
	"body_leg": [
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

## Whether this model is a MakeHuman-base body (body_v1) — detected from MorphRegistry-named blendshapes.
## Gates the global Big Head cheat so it only enlarges MakeHuman-base characters.
var _is_makehuman: bool = false

## bone_idx (int) → Vector3 scale to RE-ASSERT every frame. Holds only non-neutral skeletal scales, so it
## is empty for a default-height body (no per-frame cost — the common case).
var _scales: Dictionary = {}

## Vertical-height NODE scale to re-assert: a Skeleton3D-node scale (Vector3.ONE when neutral). Kept separate
## from _scales because it is a NODE scale (taller-not-wider), not a per-bone pose scale.
var _node_scale: Vector3 = Vector3.ONE

## The last shape dict applied, so a late-attached worn outfit can be re-driven (see redrive()).
var _last_shape: Dictionary = {}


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
	node._is_makehuman = _detect_makehuman(model_root)
	node._last_shape = shape
	node.set_shape(shape)
	return node


## Toggles the global Big Head cheat and immediately re-drives every live HumanoidBodyShape so MakeHuman-base
## characters across the overworld + all 3D mini-games gain/lose the big head at once (no rebuild needed).
static func set_big_head_cheat(on: bool) -> void:
	if big_head_cheat == on:
		return
	big_head_cheat = on
	for inst: Variant in _instances:
		var n: HumanoidBodyShape = inst as HumanoidBodyShape
		if n != null and is_instance_valid(n) and n._skeleton != null:
			n.set_shape(n._last_shape)


## True when `model_root` is a MakeHuman-base body (body_v1): it carries blendshapes named to MorphRegistry
## channels. Quaternius / placeholder bodies have none, so they never get the cheat's big head.
static func _detect_makehuman(model_root: Node) -> bool:
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or not (mi.mesh is ArrayMesh):
			continue
		var am: ArrayMesh = mi.mesh as ArrayMesh
		for i: int in range(am.get_blend_shape_count()):
			if MorphRegistry.namespace_of_blend_shape(String(am.get_blend_shape_name(i))) != "":
				return true
	return false


## Re-drives the morph pass from the last-applied shape so a mesh attached AFTER the last attach() — a
## worn outfit equipped by PlayerAvatar.apply_loadout / HumanoidOutfit — picks up the body's current morph
## weights (its blendshapes are named to the same MorphRegistry ids). No-op when nothing was applied yet.
static func redrive(model_root: Node) -> void:
	if model_root == null:
		return
	var node: HumanoidBodyShape = model_root.get_node_or_null(NodePath(NODE_NAME)) as HumanoidBodyShape
	if node != null and not node._last_shape.is_empty():
		node._apply_morphs(node._last_shape)


## Retargets to a new `shape`: (1) applies surface morphs as blendshape weights (once — animation doesn't
## touch them), (2) sets the bone-scale stature axes (overall size + arm/leg length), keeping the non-neutral
## ones for the per-frame re-assert, and (3) sets the vertical-only height as a node Y scale. Toggles _process
## (off only when every scale is neutral — no upkeep, no cost).
func set_shape(shape: Dictionary) -> void:
	_scales.clear()
	_node_scale = Vector3.ONE
	if _skeleton == null or not is_instance_valid(_skeleton):
		set_process(false)
		return

	_apply_morphs(shape)

	# Bone-scale stature (overall size + split limb length). Normalized keys first (the canonical form), then
	# the pre-split body_limb (→ both limbs) and the legacy multiplier keys, for back-compat.
	for key: String in _SKELETAL_NORM:
		if shape.has(key):
			_apply_scale_group(_SKELETAL_NORM[key] as Array, _norm_to_mult(float(shape[key])))
	if shape.has("body_limb"):
		var limb_mult: float = _norm_to_mult(float(shape["body_limb"]))
		_apply_scale_group(_SKELETAL_NORM["body_arm"] as Array, limb_mult)
		_apply_scale_group(_SKELETAL_NORM["body_leg"] as Array, limb_mult)
	for key: String in _SKELETAL_MULT:
		if shape.has(key):
			_apply_scale_group(_SKELETAL_MULT[key] as Array, clampf(float(shape[key]), MIN_SCALE, MAX_SCALE))

	# Head size: a uniform pose scale on the Head bone (its own range, bypassing _apply_scale_group's
	# conservative clamp). Always applied (default 0.5 = base head) so the global Big Head cheat can force a
	# MakeHuman head even when the shape dict carries no head_size key (e.g. a mini-game unit). Recorded in
	# _scales so it survives animation like the other bone scales.
	_apply_head_size(float(shape.get(HEAD_SIZE_KEY, 0.5)))

	# Vertical-only height: a Y scale on the skeleton node (taller, not wider — width is the morph-driven
	# body_weight). Outside the bone hierarchy, so it survives animation; set here and re-asserted in _process.
	_apply_height(shape)

	set_process(not _scales.is_empty() or _node_scale != Vector3.ONE)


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


## Sets the VERTICAL-only Height as a Y-axis scale on the skeleton node (so the body grows taller without
## getting wider — width/girth is the morph-driven body_weight). Neutral / absent resets the node to 1. Note:
## legacy body_height saves (which used to mean uniform size) now read as vertical-only by design.
func _apply_height(shape: Dictionary) -> void:
	var ky: float = 1.0
	if shape.has("body_height"):
		ky = _norm_to_mult(float(shape["body_height"]))
	_node_scale = Vector3(1.0, ky, 1.0)
	_skeleton.scale = _node_scale


## Uniformly pose-scales the Head bone from `head_size` (0–1, 0.5 neutral). 0.5 → 1.0×, 1.0 → HEAD_MAX_SCALE
## (1.0× at slider 0 up to HEAD_MAX_SCALE at slider 1). When the global Big Head cheat is on AND this is a
## MakeHuman-base body, the head is forced to HEAD_CHEAT_SCALE regardless of the slider. Records the
## non-neutral scale in _scales for the per-frame re-assert; a neutral value resets the bone to 1.0 without
## scheduling upkeep. No-op on a rig with no head bone.
func _apply_head_size(v: float) -> void:
	var mult: float = HEAD_CHEAT_SCALE if (big_head_cheat and _is_makehuman) else _head_mult(v)
	var idx: int = _resolve_bone(_skeleton, _HEAD_BONES)
	if idx < 0:
		return
	var scale: Vector3 = Vector3.ONE * mult
	_skeleton.set_bone_pose_scale(idx, scale)
	if not is_equal_approx(mult, NEUTRAL_SCALE):
		_scales[idx] = scale


## Maps a normalized head-size value (0–1, 0.5 neutral) to a uniform scale multiplier. ENLARGEMENT-ONLY:
## the lower half clamps to 1.0× (can't shrink below the base head); the upper half 0.5..1.0 maps to
## 1.0..HEAD_MAX_SCALE. Keeping 0.5 as base (not 0) means interim saves authored at ~0.5 stay neutral.
func _head_mult(v: float) -> float:
	v = clampf(v, 0.0, 1.0)
	if v <= 0.5:
		return 1.0
	return 1.0 + (v - 0.5) / 0.5 * (HEAD_MAX_SCALE - 1.0)


func _enter_tree() -> void:
	if not _instances.has(self):
		_instances.append(self)


func _exit_tree() -> void:
	_instances.erase(self)


func _process(_delta: float) -> void:
	if _skeleton == null or not is_instance_valid(_skeleton):
		set_process(false)
		return
	for idx: int in _scales:
		_skeleton.set_bone_pose_scale(idx, _scales[idx])
	if _node_scale != Vector3.ONE:
		_skeleton.scale = _node_scale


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
		# get_blend_shape_count() lives on ArrayMesh, not the base Mesh — primitive meshes (a rigid
		# CylinderMesh quiver, capsule placeholders, …) have no blendshapes, so skip them outright.
		if mi == null or not (mi.mesh is ArrayMesh) or (mi.mesh as ArrayMesh).get_blend_shape_count() == 0:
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
