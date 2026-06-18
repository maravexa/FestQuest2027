## CharacterStandard — the FROZEN canonical character standard (Phase 0).
##
## This is the single source of truth every body, face, outfit, tattoo, and animation in the character
## system binds to. The values here are a CONTRACT: additive-only, deprecate-don't-delete, never rename
## or renumber. Treat this file the way the card-data migration treats its schema constants.
##
## Two frozen anchors (see CLAUDE.md "kernel / plugin / mod layering" — this lives in the stable
## plugin_api/ interface layer):
##
##   1. SKELETON_VERSION = "skeleton_v1" — the canonical skeleton contract IS Godot's built-in
##      `SkeletonProfileHumanoid`. Every body / outfit / animation binds to this profile via a BoneMap
##      (see character_bone_map.gd). Vendor rigs (MakeHuman, Mixamo, UE-Mannequin, Quaternius) are
##      *sources* that retarget ONTO this profile; none of them is the contract.
##
##   2. BODY_VERSION = "body_v1" — the canonical base topology + UV is the MakeHuman-derived base body.
##      Its UV unwrap is PAINT-GRADE: a clean, stable, non-overlapping unwrap (see BODY_V1_UV_ASSUMPTION).
##      The future tattoo layer (TattooDesign strokes resolve in UV space) depends on this staying stable
##      across the lifetime of body_v1 — a re-unwrap is a NEW body version, never an edit to this one.
##
## Nothing in this file constructs a Skeleton3D or touches the scene tree, so it is safe to read from a
## headless CLI check (see tools/character_standard_check.gd) as well as at runtime.
class_name CharacterStandard

## Frozen version tags. A breaking change to topology/UV or to the bone contract is a NEW version
## (body_v2 / skeleton_v2) shipped ALONGSIDE these — never a mutation of v1.
const SKELETON_VERSION: StringName = &"skeleton_v1"
const BODY_VERSION: StringName = &"body_v1"

## FACE_VERSION = "face_v1" — the canonical HEAD topology, split from body_v1 at the neck seam (Phase 3).
## The head is its own mesh with its own face.* blendshapes, welded to the body at NECK_SEAM_VERSION. This
## is ADDITIVE: body_v1 keeps its built-in head (used as a fallback / clipped away when a face_v1 is welded
## on), so existing body_v1 content is unaffected. A head and a body mix freely when both target body_v1 /
## face_v1 / skeleton_v1 / neck_seam_v1.
const FACE_VERSION: StringName = &"face_v1"

## NECK_SEAM_VERSION = "neck_seam_v1" — the FROZEN contract welding any face_v1 head to any body_v1 body:
##   • the seam sits at the top of the `Neck` bone (NECK_SEAM_BONES), so the cut plane is rig-derived and
##     scale-correct on any morph (see NeckSeam.seam_y),
##   • the head's neck-bottom vertex RING and the body's neck-top RING share identical POSITIONS and UVs at
##     the seam (the matching ring), recorded by the split tool in snapshots/neck_seam_v1.json,
##   • both share one skin-texture atlas region across the seam for colour continuity,
##   • ring normals are AVERAGED across the join at bake time so lighting is continuous with no runtime cost.
## Additive-only after freeze: a new seam topology is neck_seam_v2, never an edit to v1.
const NECK_SEAM_VERSION: StringName = &"neck_seam_v1"

## The canonical face_v1 (head) mesh. Like BODY_V1_SCENE this may be absent in-repo (no Blender in CI — see
## CLAUDE.md); CharacterAssembler / PortraitRenderer fall back to a registered head builder when it's missing.
const FACE_V1_SCENE: String = "res://shared/3d/bodies/face_v1.glb"

## The canonical body_v1 mesh. Phase 0 does NOT ship the MakeHuman-derived export yet, so this path may
## not resolve — CharacterAssembler falls back to the procedural placeholder body when it is absent, and
## the demo still validates the full pipeline. When the real export lands it drops in at this path with
## the body.* / face.* blendshapes named per the MorphRegistry's `blend_shape` fields.
const BODY_V1_SCENE: String = "res://shared/3d/bodies/body_v1.glb"

## The neck-seam continuity assumption, recorded because the head/body weld depends on it (and Phase 4's
## tattoo layer will need to span it). If a future export violates any of these it is neck_seam_v2.
const NECK_SEAM_V1_ASSUMPTION: String = (
	"face_v1 and body_v1 meet at a single shared vertex ring at the top of the Neck bone: identical ring " +
	"positions + UVs on both meshes, one continuous skin-texture region across the seam, and ring normals " +
	"averaged across the join at bake time. The body's head above the ring is clipped when a head is welded."
)

## The paint-grade UV assumption, recorded explicitly because the tattoo layer is built on it. If a
## future body export violates any of these, it MUST be a new body version, not a body_v1 re-import.
const BODY_V1_UV_ASSUMPTION: String = (
	"body_v1 ships a single paint-grade UV set (UV0): one contiguous unwrap, no overlapping shells, " +
	"no mirrored/stacked islands, seams hidden in low-visibility regions, ~0 wasted atlas space. " +
	"TattooDesign strokes are authored against THIS unwrap; re-unwrapping is a new body version."
)

## The canonical skeleton_v1 bone names, in `SkeletonProfileHumanoid` index order (56 bones). This is the
## frozen contract the BoneMap maps every source rig onto. Embedded as a constant (rather than read off a
## live `SkeletonProfileHumanoid.new()`) so the validators run with no engine/scene dependency; a live
## cross-check is available via profile_bone_names() when an engine IS present.
const PROFILE_BONES: Array[StringName] = [
	&"Root",
	&"Hips",
	&"Spine",
	&"Chest",
	&"UpperChest",
	&"Neck",
	&"Head",
	&"LeftEye",
	&"RightEye",
	&"Jaw",
	&"LeftShoulder",
	&"LeftUpperArm",
	&"LeftLowerArm",
	&"LeftHand",
	&"LeftThumbMetacarpal",
	&"LeftThumbProximal",
	&"LeftThumbDistal",
	&"LeftIndexProximal",
	&"LeftIndexIntermediate",
	&"LeftIndexDistal",
	&"LeftMiddleProximal",
	&"LeftMiddleIntermediate",
	&"LeftMiddleDistal",
	&"LeftRingProximal",
	&"LeftRingIntermediate",
	&"LeftRingDistal",
	&"LeftLittleProximal",
	&"LeftLittleIntermediate",
	&"LeftLittleDistal",
	&"RightShoulder",
	&"RightUpperArm",
	&"RightLowerArm",
	&"RightHand",
	&"RightThumbMetacarpal",
	&"RightThumbProximal",
	&"RightThumbDistal",
	&"RightIndexProximal",
	&"RightIndexIntermediate",
	&"RightIndexDistal",
	&"RightMiddleProximal",
	&"RightMiddleIntermediate",
	&"RightMiddleDistal",
	&"RightRingProximal",
	&"RightRingIntermediate",
	&"RightRingDistal",
	&"RightLittleProximal",
	&"RightLittleIntermediate",
	&"RightLittleDistal",
	&"LeftUpperLeg",
	&"LeftLowerLeg",
	&"LeftFoot",
	&"LeftToes",
	&"RightUpperLeg",
	&"RightLowerLeg",
	&"RightFoot",
	&"RightToes",
]


## The canonical bone names read off a LIVE `SkeletonProfileHumanoid`, when an engine is present. Used by
## the validators to cross-check that the frozen PROFILE_BONES constant still matches the engine's profile
## (it catches an engine upgrade that adds/renames a profile bone). Returns [] in a pure-data context.
static func profile_bone_names() -> Array[StringName]:
	var out: Array[StringName] = []
	var profile := SkeletonProfileHumanoid.new()
	for i: int in range(profile.bone_size):
		out.append(StringName(profile.get_bone_name(i)))
	return out


## True when `v` is the body version this build's pipeline targets. Outfits / tattoos declare a
## target_body_version and callers gate on this so content authored for a different topology fails loud
## rather than mis-fitting silently.
static func is_current_body_version(v: StringName) -> bool:
	return v == BODY_VERSION


## True when `v` is the skeleton contract version this build targets.
static func is_current_skeleton_version(v: StringName) -> bool:
	return v == SKELETON_VERSION


## True when `v` is the head (face) topology version this build targets.
static func is_current_face_version(v: StringName) -> bool:
	return v == FACE_VERSION


## True when `v` is the neck-seam contract version this build targets.
static func is_current_neck_seam_version(v: StringName) -> bool:
	return v == NECK_SEAM_VERSION
