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

const SCHEMA_VERSION: int = 2

## Skeletal-scale keys (the `skeletal` dict — STRING keys, matching the .tres + cosmetics serialisation).
## Phase 1 stores NORMALIZED values (0–1, 0.5 = neutral) to match the morph-channel convention, under
## `body_height` / `body_limb`. These drive BONES only — height scales the whole rig, limb scales arms+legs.
## HumanoidBodyShape converts them to pose-scale multipliers. The Phase-0 multiplier keys
## (`height`/`arm_length`/`leg_length`, 1.0 neutral) are still read for back-compat.
const SKELETAL_KEYS: Array[String] = ["body_height", "body_limb"]
const SKELETAL_DEFAULT: float = 0.5
## Legacy Phase-0 multiplier keys (1.0 neutral), migrated to the normalized keys on load.
const LEGACY_SKELETAL_KEYS: Array[String] = ["height", "arm_length", "leg_length"]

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


## A NORMALIZED skeletal value (0–1, 0.5 = neutral) for a Phase-1 key (`body_height` / `body_limb`),
## defaulting to neutral. The creator UI reads/writes these directly.
func skeletal_norm(key: String) -> float:
	return clampf(float(skeletal.get(key, SKELETAL_DEFAULT)), 0.0, 1.0)


## The skeletal sub-dict the assembler hands to HumanoidBodyShape: the normalized keys verbatim (it
## converts them to multipliers). Returns only the present keys so absent ones stay at neutral.
func skeletal_shape() -> Dictionary:
	var out: Dictionary = {}
	for key: String in SKELETAL_KEYS:
		if skeletal.has(key):
			out[key] = skeletal_norm(key)
	# Pass through any legacy multiplier keys untouched (HumanoidBodyShape still understands them).
	for key: String in LEGACY_SKELETAL_KEYS:
		if skeletal.has(key):
			out[key] = float(skeletal[key])
	return out


## The (face, skin, tattoo) inputs sufficient to reconstruct a portrait — the PORTRAIT INVARIANT made
## executable. Returns { "face": MorphSet, "skin": Dictionary, "tattoo": TattooDesign }; deliberately omits
## body, skeletal, equipment. The tattoo is included so a FACE tattoo shows in the portrait (it is part of the
## face's look); it lives in skin UV space, so it needs no body to render.
func portrait_inputs() -> Dictionary:
	return {"face": face_morphs(), "skin": skin.duplicate(true), "tattoo": tattoo}


## True when this def targets the build's current frozen standards (both skeleton and body version).
func targets_current_standard() -> bool:
	return (
		CharacterStandard.is_current_skeleton_version(skeleton_version)
		and CharacterStandard.is_current_body_version(body_version)
	)


## Migration. Returns the upgraded top-level data Dictionary; nested MorphSet/TattooDesign payloads are
## migrated by their own migrate() during a full load.
##   v1 → v2: skeletal stored MULTIPLIERS (height/arm_length/leg_length, 1.0 neutral); v2 stores NORMALIZED
##            values (body_height/body_limb, 0.5 neutral). Convert mult → normalized (inverse of
##            HumanoidBodyShape._norm_to_mult, ±15% range), folding arm+leg into the single limb axis.
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	if from_version < 2:
		out["skeletal"] = _migrate_skeletal_v1_to_v2(out.get("skeletal", {}))
	out["schema_version"] = SCHEMA_VERSION
	return out


## v1 multiplier skeletal dict → v2 normalized dict. Unknown/absent → neutral (0.5). Arm+leg average into
## the single `body_limb` axis. Multipliers outside the ±15% normalized range clamp (logged by the caller).
static func _migrate_skeletal_v1_to_v2(old: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if old.has("height"):
		out["body_height"] = _mult_to_norm(float(old["height"]))
	var arm: float = float(old.get("arm_length", 1.0))
	var leg: float = float(old.get("leg_length", 1.0))
	if old.has("arm_length") or old.has("leg_length"):
		out["body_limb"] = _mult_to_norm((arm + leg) * 0.5)
	return out


## Bone-scale multiplier (1.0 neutral) → normalized value (0–1, 0.5 neutral), ±15% range, clamped.
static func _mult_to_norm(mult: float) -> float:
	return clampf(0.5 + (mult - 1.0) / (2.0 * 0.15), 0.0, 1.0)
