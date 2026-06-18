## BodyShapeCompat — the migration shim from the INTERIM bone-scaling "gender slider" onto the morph-target
## body system. It is the single place that translates the legacy cosmetics keys
## (`body_shoulders` / `body_chest` / `body_hips`, each a [0,1] slider with 0.5 = neutral) to and from the
## additive-only morph-channel ids in MorphRegistry.
##
## Why a shim and not a rename: the legacy keys must keep ROUND-TRIPPING (they are already in player saves
## and mod JSON), so we never delete them — we re-INTERPRET them. The old bone-scaling of shoulders/chest/
## hips is gone (those surfaces are morphs now); bones are reduced to height/limb skeletal scale only
## (see HumanoidBodyShape). This shim is what lets the existing slider UI and saves drive the new morphs
## with zero data loss.
##
## Domain mapping: legacy slider s∈[0,1] (0.5 neutral) ⇄ morph weight w∈[-1,1] (0 neutral):
##     w = (s - 0.5) * 2.0          s = w * 0.5 + 0.5
## so 0.5⇄0, 0⇄-1, 1⇄+1 — exact and invertible, which is what makes the round-trip lossless.
class_name BodyShapeCompat

## Legacy cosmetics key (String, as stored in the cosmetics dict) -> MorphRegistry channel id. Frozen:
## these three keys are the entire interim body-shape surface, and each maps to one morph channel.
const KEY_TO_CHANNEL: Dictionary = {
	"body_shoulders": &"body.shoulder_width",
	"body_chest": &"body.chest",
	"body_hips": &"body.hips",
}

## The legacy neutral slider value (mirrors CosmeticsCatalog.BODY_NEUTRAL — duplicated here so this shim
## stays autoload/catalogue-free, like the other shared/3d-adjacent helpers).
const LEGACY_NEUTRAL: float = 0.5


## A legacy slider value [0,1] → morph weight [-1,1].
static func slider_to_weight(s: float) -> float:
	return (clampf(s, 0.0, 1.0) - LEGACY_NEUTRAL) * 2.0


## A morph weight [-1,1] → legacy slider value [0,1] (the inverse — used for round-trip read-back).
static func weight_to_slider(w: float) -> float:
	return clampf(w, -1.0, 1.0) * 0.5 + LEGACY_NEUTRAL


## Translates a (possibly legacy) cosmetics dict's body_* keys into morph weights:
##   { MorphRegistry-id (StringName) : weight (float, clamped to the channel domain) }
## Missing keys default to neutral. This is what HumanoidBodyShape applies as blendshape weights.
static func to_morph_weights(cosmetics: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in KEY_TO_CHANNEL:
		var channel: StringName = KEY_TO_CHANNEL[key]
		var s: float = float(cosmetics.get(key, LEGACY_NEUTRAL))
		out[channel] = MorphRegistry.clamp_value(channel, slider_to_weight(s))
	return out


## The same translation as a MorphSet (for feeding CharacterDefinition.body / the assembler).
static func to_morph_set(cosmetics: Dictionary) -> MorphSet:
	var ms := MorphSet.new()
	var weights: Dictionary = to_morph_weights(cosmetics)
	for channel: Variant in weights:
		ms.set_weight(StringName(str(channel)), float(weights[channel]))
	return ms


## The inverse: morph weights → the legacy body_* cosmetics keys, so a value set on the new path reads
## back through the old keys WITHOUT loss. Only the three legacy-backed keys are produced. This is the
## round-trip the acceptance criteria check (set sliders → assemble → read back).
static func to_cosmetics(weights: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in KEY_TO_CHANNEL:
		var channel: StringName = KEY_TO_CHANNEL[key]
		var w: float = float(weights.get(channel, 0.0))
		out[key] = weight_to_slider(w)
	return out
