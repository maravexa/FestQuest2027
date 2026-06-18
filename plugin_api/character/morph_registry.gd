## MorphRegistry — the additive-only registry of morph-target (blendshape) channels for body_v1.
##
## Every surface shape that used to be (or could be) a bone-scale tweak now lives here as a named morph
## channel: the gender silhouette, weight, muscle, chest, and ALL face shape. Bones are retained ONLY for
## skeletal scale (height / limb length) — those are NOT morph channels and never appear here.
##
## HARD INVARIANT (frozen Phase 0): IDs are NAMESPACED (`body.*` / `face.*`) and ADDITIVE-ONLY. A channel
## may be marked `deprecated` but its id is NEVER renamed, never renumbered, never removed. New channels
## append to ENTRIES. registry_validation.gd enforces this against a checked-in snapshot.
##
## Each entry's `blend_shape` is the actual blendshape NAME expected on the body_v1 mesh. CharacterAssembler
## resolves a MorphSet's weights to blendshape indices by this name; an absent blendshape (e.g. the Phase-0
## placeholder body) is a graceful no-op, so the registry can ship ahead of the sculpted morphs.
##
## Value domain: each channel declares [min_value, max_value] with a default. Bidirectional channels (a
## fem⟷masc axis) use [-1, 1] centred on 0; unidirectional channels (weight, a single sculpt direction)
## use [0, 1]. A blendshape weight is clamped into this range by CharacterAssembler.
class_name MorphRegistry

## A morph channel descriptor. `id` is the stable namespaced key; keep it forever.
##   id          : StringName  — "body.*" or "face.*", additive-only, never renamed/removed.
##   blend_shape : String      — the blendshape name on the body_v1 mesh this drives.
##   display_name: String      — UI label, free to edit.
##   min_value   : float       — domain floor.
##   max_value   : float       — domain ceiling.
##   default     : float       — neutral resting value (must be within [min, max]).
##   deprecated  : bool        — hidden from new UIs but still applied for back-compat.
const ENTRIES: Array[Dictionary] = [
	# ── body.* — surface silhouette (NOT skeletal scale; height/limb are bones) ──────────────────────
	{"id": &"body.gender", "blend_shape": "gender", "display_name": "Feminine ⟷ Masculine", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.shoulder_width", "blend_shape": "shoulder_width", "display_name": "Shoulder Width", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.chest", "blend_shape": "chest", "display_name": "Chest", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.bust", "blend_shape": "bust", "display_name": "Bust", "min_value": 0.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.hips", "blend_shape": "hips", "display_name": "Hip Width", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.waist", "blend_shape": "waist", "display_name": "Waist", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.weight", "blend_shape": "weight", "display_name": "Weight", "min_value": 0.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.muscle", "blend_shape": "muscle", "display_name": "Muscle", "min_value": 0.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"body.belly", "blend_shape": "belly", "display_name": "Belly", "min_value": 0.0, "max_value": 1.0, "default": 0.0, "deprecated": false},

	# ── face.* — head/face shape. A portrait is reconstructible from face.* + skin alone (see
	#    CharacterDefinition), so NO face channel may depend on a body.* channel. ──────────────────────
	{"id": &"face.brow_height", "blend_shape": "brow_height", "display_name": "Brow Height", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.brow_width", "blend_shape": "brow_width", "display_name": "Brow Width", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.eye_size", "blend_shape": "eye_size", "display_name": "Eye Size", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.eye_spacing", "blend_shape": "eye_spacing", "display_name": "Eye Spacing", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.cheek_fullness", "blend_shape": "cheek_fullness", "display_name": "Cheek Fullness", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.nose_length", "blend_shape": "nose_length", "display_name": "Nose Length", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.nose_width", "blend_shape": "nose_width", "display_name": "Nose Width", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.jaw_width", "blend_shape": "jaw_width", "display_name": "Jaw Width", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.chin_length", "blend_shape": "chin_length", "display_name": "Chin Length", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.mouth_width", "blend_shape": "mouth_width", "display_name": "Mouth Width", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
	{"id": &"face.lip_fullness", "blend_shape": "lip_fullness", "display_name": "Lip Fullness", "min_value": -1.0, "max_value": 1.0, "default": 0.0, "deprecated": false},
]

## Allowed namespaces. A channel id MUST begin with one of these followed by a dot.
const NAMESPACES: Array[String] = ["body", "face"]


## All registered channel ids (in registration order), deprecated included. Consumers that build UIs
## should filter out deprecated channels via is_deprecated().
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in ENTRIES:
		out.append(e["id"])
	return out


## The descriptor dict for `id`, or {} when unknown.
static func entry(id: StringName) -> Dictionary:
	for e: Dictionary in ENTRIES:
		if e["id"] == id:
			return e
	return {}


## True when `id` is a registered channel (deprecated or not).
static func has_channel(id: StringName) -> bool:
	return not entry(id).is_empty()


## True when `id` is registered AND flagged deprecated.
static func is_deprecated(id: StringName) -> bool:
	var e: Dictionary = entry(id)
	return not e.is_empty() and bool(e.get("deprecated", false))


## The blendshape name a channel drives ("" when unknown).
static func blend_shape_name(id: StringName) -> String:
	return str(entry(id).get("blend_shape", ""))


## The channel's neutral/default value (0.0 when unknown).
static func default_value(id: StringName) -> float:
	return float(entry(id).get("default", 0.0))


## Clamps `value` into the channel's declared [min, max] domain (returns it unchanged for an unknown id).
static func clamp_value(id: StringName, value: float) -> float:
	var e: Dictionary = entry(id)
	if e.is_empty():
		return value
	return clampf(value, float(e["min_value"]), float(e["max_value"]))


## True when `id` is well-formed: a known namespace prefix + a non-empty leaf (e.g. "body.weight").
## Used by the additive-only guard to reject a malformed new id before it can be committed.
static func is_well_formed(id: StringName) -> bool:
	var s: String = String(id)
	for ns: String in NAMESPACES:
		if s.begins_with(ns + ".") and s.length() > ns.length() + 1:
			return true
	return false
