## CharacterDefinitionBridge — converts between the ff27 cosmetics dict (what the Character Creator and
## PlayerCharacter store) and the canonical plugin_api CharacterDefinition (what CharacterAssembler consumes).
##
## This is the ff27-side glue so the BUILD tab's values can READ/WRITE a CharacterDefinition and round-trip
## losslessly, without rewriting the whole creator's save system this phase. It lives in ff27 (not
## plugin_api) because it depends on the ff27 CosmeticsCatalog vocabulary; plugin_api stays layer-free.
##
## Split (matches CharacterDefinition's sub-sections):
##   • body morphs  — the body_* shape keys → a MorphSet of MorphRegistry channel VALUES (0–1) via
##                    BodyShapeCompat (identity).
##   • skeletal     — the bone/skeleton scale axes (body_scale / body_height / body_arm / body_leg, normalized,
##                    0.5 neutral); driven by CharacterDefinition.SKELETAL_KEYS so the two stay in lockstep.
##   • skin         — everything else in the cosmetics dict (hair / brows / colours): the portrait inputs.
## Round-trip: to_cosmetics(from_cosmetics(cos)) == CosmeticsCatalog.normalize(cos).
class_name CharacterDefinitionBridge

## The cosmetics keys that are NOT body shape (so they belong to `skin`). Everything in
## CosmeticsCatalog.ALL_BODY_KEYS is body shape and is split out into body morphs / skeletal.
const SKIN_KEYS: Array[String] = [
	"hair", "hair_color", "hair_color_hex", "brows", "brow_color", "brow_color_hex",
	"eye_color", "eye_color_hex", "eye_style", "skin", "skin_hex",
	"lip_style", "lip_color", "lip_color_hex",
]


## Builds a CharacterDefinition from a (possibly raw) cosmetics dict. `id`/`display_name` identify it; an
## optional `tattoo` design (character Phase 4) is carried straight onto def.tattoo so the canonical schema
## holds the painted strokes.
static func from_cosmetics(id: StringName, display_name: String, cosmetics: Dictionary, tattoo: TattooDesign = null) -> CharacterDefinition:
	var cos: Dictionary = CosmeticsCatalog.normalize(cosmetics)

	var def := CharacterDefinition.new()
	def.id = id
	def.display_name = display_name
	def.tattoo = tattoo

	# Body + face morphs: split the non-skeletal channel values by NAMESPACE — body.* (gender macro + regions
	# + comp + ethnicity) into def.body, face.* (the FACE-tab sculpt morphs + elf ears) into def.face. The
	# split matters because a portrait reconstructs from face + skin alone, so face morphs MUST live on
	# def.face. (Skeletal keys are excluded — those drive bones, not blendshapes.)
	var channels: Dictionary = BodyShapeCompat.to_channel_values(_morph_subset(cos))
	def.body = MorphSet.new()
	def.face = MorphSet.new()
	for ch: Variant in channels:
		var cid: StringName = StringName(str(ch))
		var v: float = float(channels[ch])
		if str(cid).begins_with("face."):
			def.face.set_weight(cid, v)
		else:
			def.body.set_weight(cid, v)

	# Skeletal: the normalized bone/skeleton scale axes (String keys, matching the .tres + cosmetics
	# serialisation). Excluded from the morph subset above — these drive bones/skeleton, not blendshapes.
	def.skeletal = {}
	for key: String in CharacterDefinition.SKELETAL_KEYS:
		def.skeletal[key] = clampf(float(cos.get(key, CharacterDefinition.SKELETAL_DEFAULT)), 0.0, 1.0)

	# Skin: the colour/style subset only (portrait inputs).
	var skin: Dictionary = {}
	for key: String in SKIN_KEYS:
		if cos.has(key):
			skin[key] = cos[key]
	def.skin = skin

	return def


## Rebuilds the full cosmetics dict from a CharacterDefinition (the inverse of from_cosmetics). Merges the
## skin subset, the body morph channel values (mapped back to body_* keys), and the skeletal keys.
static func to_cosmetics(def: CharacterDefinition) -> Dictionary:
	var out: Dictionary = {}
	if def == null:
		return CosmeticsCatalog.normalize({})
	for key: Variant in def.skin:
		out[str(key)] = def.skin[key]
	out.merge(BodyShapeCompat.to_cosmetics(def.body_morphs().resolved()), true)
	# Face morphs live on def.face (split out in from_cosmetics) — merge them back so the round-trip is lossless.
	out.merge(BodyShapeCompat.to_cosmetics(def.face_morphs().resolved()), true)
	for key: String in CharacterDefinition.SKELETAL_KEYS:
		out[key] = def.skeletal_norm(key)
	return CosmeticsCatalog.normalize(out)


## The body_* morph keys (master + regions + comp), excluding the skeletal keys (those drive bones, not
## morphs) — the subset BodyShapeCompat maps into morph channels.
static func _morph_subset(cos: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in CosmeticsCatalog.ALL_BODY_KEYS:
		if key in CharacterDefinition.SKELETAL_KEYS:
			continue  # bone/skeleton scale axes, not morph channels
		if cos.has(key):
			out[key] = cos[key]
	return out
