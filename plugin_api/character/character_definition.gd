## CharacterDefinition — the versioned, canonical description of one assembled character.
##
## This is the unit CharacterAssembler consumes. It is split into the five sub-sections the prompt freezes
## — body / face / skin / tattoo / equipment — and declares the skeleton_version and body_version it targets
## so a stale def fails loud against a newer standard (see CharacterStandard).
##
## PORTRAIT INVARIANT: a head-and-shoulders portrait MUST be reconstructible from `face` + `skin` ALONE.
## That is why face morphs live in their own MorphSet (never mixed with body), skin/colour lives in `skin`,
## and neither references body morphs, skeletal scale, or equipment. portrait_inputs() returns exactly that
## pair, and the Phase-3 portrait viewport (i_face_portrait.gd) will render from it without the body.
##
## Sub-section ownership:
##   body      : MorphSet      — body.* surface morphs (gender / weight / muscle / chest / hips …).
##   skeletal  : Dictionary    — the ONLY thing bones still do: height / limb-length skeletal SCALE.
##   face      : MorphSet      — face.* head-shape morphs. Portrait-relevant.
##   skin      : Dictionary    — skin tone + hair/eye colour + cosmetics passthrough. Portrait-relevant.
##   tattoo    : TattooDesign  — UV-space stroke list (may be null = none).
##   equipment : Dictionary    — { SlotRegistry-id (StringName) : outfit_id (String) }. Worn loadout.
##
## Versioned like the card-data resources: bump `schema_version` + extend migrate() on a shape change.
class_name CharacterDefinition
extends Resource

const SCHEMA_VERSION: int = 1

## Skeletal-scale keys (the `skeletal` dict). Each is a multiplier; 1.0 = body_v1 authored scale. These
## drive BONES only — height scales the whole rig, the limb keys scale along the limb's length.
const SKELETAL_KEYS: Array[StringName] = [&"height", &"arm_length", &"leg_length"]
const SKELETAL_DEFAULT: float = 1.0

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""

@export_group("Standard Targets")
## The frozen contracts this character is authored against (see CharacterStandard). Assembly gates on
## these so a def built for an older standard is rejected rather than mis-assembled.
@export var skeleton_version: StringName = CharacterStandard.SKELETON_VERSION
@export var body_version: StringName = CharacterStandard.BODY_VERSION

@export_group("Body")
## Surface body morphs (body.* channels). Bones do NOT shape the surface any more — this does.
@export var body: MorphSet = null
## The skeletal half of "body": height / limb-length SCALE multipliers (the only retained bone role).
@export var skeletal: Dictionary = {}

@export_group("Face (portrait input)")
## Head-shape morphs (face.* channels). Half of the portrait reconstruction set.
@export var face: MorphSet = null

@export_group("Skin (portrait input)")
## Skin tone + hair/eye colour + cosmetics passthrough. The other half of the portrait set. Shape mirrors
## the existing CosmeticsCatalog dict so CharacterAssembler can feed it straight into PlayerAvatar.
@export var skin: Dictionary = {}

@export_group("Tattoo")
@export var tattoo: TattooDesign = null

@export_group("Equipment")
## { SlotRegistry-id (StringName) : outfit_id (String) }. Visual loadout; resolves against the OutfitItem
## registry in a later phase.
@export var equipment: Dictionary = {}


## The body MorphSet, never null (returns a fresh empty one when unset, so callers can resolve() freely).
func body_morphs() -> MorphSet:
	return body if body != null else MorphSet.new()


## The face MorphSet, never null.
func face_morphs() -> MorphSet:
	return face if face != null else MorphSet.new()


## A skeletal-scale multiplier (defaults to 1.0 / clamped to a sane positive range).
func skeletal_scale(key: StringName) -> float:
	return clampf(float(skeletal.get(key, SKELETAL_DEFAULT)), 0.5, 2.0)


## The (face, skin) pair sufficient to reconstruct a portrait — the PORTRAIT INVARIANT made executable.
## Returns { "face": MorphSet, "skin": Dictionary }; deliberately omits body, skeletal, tattoo, equipment.
func portrait_inputs() -> Dictionary:
	return {"face": face_morphs(), "skin": skin.duplicate(true)}


## True when this def targets the build's current frozen standards (both skeleton and body version).
func targets_current_standard() -> bool:
	return (
		CharacterStandard.is_current_skeleton_version(skeleton_version)
		and CharacterStandard.is_current_body_version(body_version)
	)


## Migration stub. Returns the upgraded top-level data Dictionary; nested MorphSet/TattooDesign payloads
## are migrated by their own migrate() during a full load. Phase 0 is identity; later phases branch here.
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	match from_version:
		SCHEMA_VERSION:
			return data.duplicate(true)
		_:
			push_warning("CharacterDefinition.migrate: unknown from_version %d; passing data through." % from_version)
			return data.duplicate(true)
