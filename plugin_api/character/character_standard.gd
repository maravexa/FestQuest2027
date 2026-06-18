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

## The canonical body_v1 mesh. Phase 0 does NOT ship the MakeHuman-derived export yet, so this path may
## not resolve — CharacterAssembler falls back to the procedural placeholder body when it is absent, and
## the demo still validates the full pipeline. When the real export lands it drops in at this path with
## the body.* / face.* blendshapes named per the MorphRegistry's `blend_shape` fields.
const BODY_V1_SCENE: String = "res://shared/3d/bodies/body_v1.glb"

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
