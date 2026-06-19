## MorphComposer — the pure, order-independent composition from morph CHANNEL VALUES (0–1, 0.5 neutral)
## to BLENDSHAPE WEIGHTS (signed, 0 = base) applied to the body_v1 mesh. This is the heart of Phase 1: it
## defines exactly how the master gender macro, the granular region channels, and the body-composition
## channels combine into the final per-blendshape weights.
##
## It is a PURE FUNCTION of its input dictionary — it reads channel values, never mutates them, and its
## output depends only on the values present (not on iteration order). That makes it deterministic,
## order-independent, and unit-testable headless (see tools/character_morph_composition_test.gd).
##
## ── Convention ────────────────────────────────────────────────────────────────────────────────────────
##   channel value : 0..1, 0.5 = neutral (what the UI sliders / MorphSet store).
##   signed(v)     : (v - 0.5) * 2  → -1..+1, 0 = neutral (the working space for composition).
##   blendshape w  : signed, clamped to [-1, 1]; 0 leaves the base mesh untouched (RELATIVE blendshapes,
##                   so a negative weight sculpts the opposite direction from the authored +1 target).
##
## ── Composition rules (frozen + documented) ───────────────────────────────────────────────────────────
##   1. Master gender g = signed(body.gender). g<0 feminine, g>0 masculine.
##   2. Each REGION channel r ∈ REGION_CHANNELS produces blendshape weight:
##          w[r] = clamp( GENDER_BIAS[r] * g  +  signed(channel[r]),  -1, 1 )
##      i.e. the master sets the region's DEFAULT (via the gender bias) and the granular channel adds an
##      OFFSET on top. A neutral region channel (0.5 → 0) leaves the gender default in place.
##   3. Each COMPOSITION channel c ∈ COMP_CHANNELS (weight / muscle / belly) composes ADDITIVELY and
##      independently of gender: w[c] = clamp( signed(channel[c]), -1, 1 ).
##   4. The holistic gender blendshape carries the parts not covered by explicit regions (face / hands /
##      overall mass): w["gender"] = clamp(g, -1, 1). AUTHORING CONTRACT: the body_v1 `gender` blendshape
##      must be REGION-EXCLUSIVE (it must NOT also move shoulders/chest/hips), otherwise gender double-
##      applies there. The Blender export (tools/blender/export_body_v1.py) enforces this split.
##
## Missing channels fall back to their MorphRegistry default (0.5 → neutral), so a partial MorphSet is safe.
class_name MorphComposer

## Region channels: the master gender biases their defaults; their own value is an offset on top.
## value = how much one unit of masculinity (g = +1) shifts the region's blendshape weight.
const GENDER_BIAS: Dictionary = {
	&"body.shoulder_width": 0.60,   # masc → broader shoulders
	&"body.chest": 0.40,            # masc → broader/deeper chest plane
	&"body.hips": -0.50,            # masc → narrower hips
	&"body.waist": 0.35,            # masc → thicker waist (fem → cinched)
	&"body.bust": -0.70,            # masc → flatter; fem → fuller
}

## The region channels driven by rule 2 (keys of GENDER_BIAS, fixed order for determinism).
const REGION_CHANNELS: Array[StringName] = [
	&"body.shoulder_width", &"body.chest", &"body.hips", &"body.waist", &"body.bust",
]

## Composition channels driven by rule 3 (independent of gender).
const COMP_CHANNELS: Array[StringName] = [
	&"body.weight", &"body.muscle", &"body.belly",
]

## ADDITIVE channels (default 0, range 0..1 — not a centred 0.5 axis): ethnicity/heritage race blendshapes,
## plus the elf-ear point (0 = human ear, +1 = full point).
const ADDITIVE_CHANNELS: Array[StringName] = [
	&"body.eth_african", &"body.eth_asian", &"body.eth_caucasian",
	&"face.ear_pointiness",
]

## The master macro channel (rule 1) and its holistic blendshape (rule 4).
const MASTER_CHANNEL: StringName = &"body.gender"

## Weight heavy-side extrapolation: the top half of the Weight slider drives body.weight's blendshape up
## to WEIGHT_HEAVY_MAX (>1.0) so the character can get heavier than MakeHuman's baked maximum.
const WEIGHT_HEAVY_GAIN: float = 1.6
const WEIGHT_HEAVY_MAX: float = 1.6


## Composes channel values → { blend_shape_name (String) : weight (float, [-1,1]) }. Pure + order-
## independent. `channels` maps MorphRegistry ids (StringName) to 0–1 values; absent ids use the registry
## default. face.* channels (and any non-body channel) pass through as a direct signed weight on their own
## blendshape (no gender coupling — the portrait invariant forbids face↔body coupling).
static func compose(channels: Dictionary) -> Dictionary:
	var out: Dictionary = {}

	# Rule 1: master gender.
	var g: float = _signed(_value(channels, MASTER_CHANNEL))
	# Rule 4: holistic gender blendshape (region-exclusive by authoring contract).
	out[MorphRegistry.blend_shape_name(MASTER_CHANNEL)] = clampf(g, -1.0, 1.0)

	# Rule 2: region channels = gender bias + granular offset.
	for r: StringName in REGION_CHANNELS:
		var bias: float = float(GENDER_BIAS.get(r, 0.0)) * g
		var offset: float = _signed(_value(channels, r))
		_emit(out, r, clampf(bias + offset, -1.0, 1.0))

	# Rule 3: composition channels, additive and gender-independent. Weight gets a heavy-side gain so the
	# top half of the slider drives the blendshape PAST 1.0 (MakeHuman's heaviest) — Godot extrapolates
	# blendshapes, so this keeps adding bulk beyond the baked extreme without a new bake.
	for c: StringName in COMP_CHANNELS:
		var cv: float = _signed(_value(channels, c))
		if c == &"body.weight" and cv > 0.0:
			_emit(out, c, clampf(cv * WEIGHT_HEAVY_GAIN, -1.0, WEIGHT_HEAVY_MAX))
		else:
			_emit(out, c, clampf(cv, -1.0, 1.0))

	# face.* + age + ear (and any other registered channel not already handled): direct SIGNED weight, no
	# coupling. Ethnicity is ADDITIVE instead (default 0, +1 = full heritage — not a centred 0.5 axis).
	for id: Variant in channels:
		var sid: StringName = StringName(str(id))
		if sid == MASTER_CHANNEL or sid in REGION_CHANNELS or sid in COMP_CHANNELS:
			continue
		if not MorphRegistry.has_channel(sid):
			continue
		if sid in ADDITIVE_CHANNELS:
			_emit(out, sid, clampf(_value(channels, sid), 0.0, 1.0))
		else:
			_emit(out, sid, clampf(_signed(_value(channels, sid)), -1.0, 1.0))

	return out


## Convenience: compose directly from a (body) + (face) MorphSet-style value dict pair. Equivalent to
## merging the two dicts (face overrides on collision, which can't happen across the body./face. namespaces)
## and calling compose().
static func compose_channels(body_values: Dictionary, face_values: Dictionary) -> Dictionary:
	var merged: Dictionary = body_values.duplicate()
	for id: Variant in face_values:
		merged[id] = face_values[id]
	return compose(merged)


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## The 0–1 value for `id`: the supplied value (clamped to the channel domain) or the registry default.
static func _value(channels: Dictionary, id: StringName) -> float:
	if channels.has(id):
		return MorphRegistry.clamp_value(id, float(channels[id]))
	return MorphRegistry.default_value(id)


## 0–1 channel value → signed [-1,1] working value (0.5 → 0).
static func _signed(v: float) -> float:
	return (v - 0.5) * 2.0


## Writes `weight` onto the blendshape `id` drives (no-op when the channel has no blend_shape name).
static func _emit(out: Dictionary, id: StringName, weight: float) -> void:
	var name: String = MorphRegistry.blend_shape_name(id)
	if name != "":
		out[name] = weight
