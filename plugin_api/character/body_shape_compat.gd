## BodyShapeCompat — the bridge between the legacy cosmetics-dict body keys and the MorphRegistry channel
## ids. It is the single place that maps `body_*` cosmetics keys to/from morph channels.
##
## Phase 1 unifies the convention: BOTH the cosmetics keys and the morph channels are now **0–1 with 0.5 =
## neutral**, so the mapping is an IDENTITY on the value (only the KEY name changes). This is what makes old
## four-slider saves migrate cleanly — `body_shoulders = 0.7` becomes `body.shoulder_width = 0.7`, no
## rescaling, no data loss. (Phase 0 mapped slider 0–1 onto a signed [-1,1] weight; that signed step now
## lives in MorphComposer, which converts channel VALUES into blendshape WEIGHTS. The compat layer no longer
## does any rescaling.)
##
## The old keys are NOT deleted — they keep round-tripping. New BUILD-tab channels (the master gender macro,
## weight, muscle) get their own cosmetics keys here too, so the existing cosmetics-dict pipeline drives the
## full morph set without a schema change.
class_name BodyShapeCompat

## Legacy/extended cosmetics key (String) -> MorphRegistry channel id. Additive: the first three are the
## frozen interim keys; the rest were added in Phase 1 so the cosmetics dict can carry the whole BUILD tab.
const KEY_TO_CHANNEL: Dictionary = {
	"body_shoulders": &"body.shoulder_width",
	"body_chest": &"body.chest",
	"body_hips": &"body.hips",
	"body_masc": &"body.gender",
	"body_weight": &"body.weight",
	"body_muscle": &"body.muscle",
	"body_waist": &"body.waist",
	"body_bust": &"body.bust",
	"body_age": &"body.age",
	# Face-sculpt sliders (FACE tab).
	"face_brow_height": &"face.brow_height",
	"face_brow_width": &"face.brow_width",
	"face_eye_size": &"face.eye_size",
	"face_eye_spacing": &"face.eye_spacing",
	"face_cheek": &"face.cheek_fullness",
	"face_nose_length": &"face.nose_length",
	"face_nose_width": &"face.nose_width",
	"face_jaw_width": &"face.jaw_width",
	"face_chin_length": &"face.chin_length",
	"face_mouth_width": &"face.mouth_width",
	"face_lip_fullness": &"face.lip_fullness",
	"face_ear_size": &"face.ear_size",
	"face_ear_pointiness": &"face.ear_pointiness",
	# Ethnicity / heritage (additive).
	"eth_african": &"body.eth_african",
	"eth_asian": &"body.eth_asian",
	"eth_caucasian": &"body.eth_caucasian",
	"body_belly": &"body.belly",
}

## The neutral value shared by both conventions (0.5).
const NEUTRAL: float = 0.5


## Translates a cosmetics dict's body_* keys into morph CHANNEL VALUES (0–1, identity):
##   { MorphRegistry-id (StringName) : value (float, clamped to the channel domain) }
## Missing keys default to neutral. This is what feeds MorphComposer (which then derives blendshape weights).
static func to_channel_values(cosmetics: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in KEY_TO_CHANNEL:
		if not cosmetics.has(key):
			continue
		var channel: StringName = KEY_TO_CHANNEL[key]
		out[channel] = MorphRegistry.clamp_value(channel, float(cosmetics[key]))
	return out


## The inverse: morph channel values → the legacy/extended body_* cosmetics keys (identity), so a value set
## on the new path reads back through the cosmetics dict WITHOUT loss. This is the round-trip the acceptance
## criteria check (set sliders → assemble → read back).
static func to_cosmetics(channel_values: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in KEY_TO_CHANNEL:
		var channel: StringName = KEY_TO_CHANNEL[key]
		if not channel_values.has(channel):
			continue
		out[key] = MorphRegistry.clamp_value(channel, float(channel_values[channel]))
	return out


## A MorphSet built from a cosmetics dict's body_* keys (for feeding CharacterDefinition.body).
static func to_morph_set(cosmetics: Dictionary) -> MorphSet:
	var ms := MorphSet.new()
	var values: Dictionary = to_channel_values(cosmetics)
	for channel: Variant in values:
		ms.set_weight(StringName(str(channel)), float(values[channel]))
	return ms
