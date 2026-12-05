## CosmeticsCatalog — the catalogue of cosmetic options (hairstyles, eyebrow styles, and hair / eye /
## skin colour palettes) the Character Creator offers for the two Universal Base characters
## (The Hero / The Heroine). Pure data, like CharacterRoster: no scene / autoload dependencies, so
## any script can read it.
##
## The hairstyle / eyebrow meshes are the Quaternius "Universal Base Characters" cosmetic add-ons,
## authored for the UE-Mannequin rig and skinned to the head bone — the "Rigged to Head Bone" GLTF
## variant — so HumanoidCosmetics can reskin them onto a base character's own Skeleton3D and they
## follow the head bone like the body mesh does (see shared/3d/humanoid_cosmetics.gd).
##
## Colours are stored as a PALETTE INDEX (small and stable in the save file) and applied by
## PlayerAvatar.apply_cosmetics as an albedo tint on the matching material (hair → the hair / eyebrow
## materials, eye → the eye material, skin → the body material). Index 0 is always "Natural"
## (Color.WHITE), which multiplies the texture by white, i.e. leaves the artist's colour unchanged.
## The tint is a MULTIPLY, so the palette can only darken/shade the base texture — bright recolours
## want a texture-set swap, a follow-up noted in docs/systems/character/animation.md.
class_name CosmeticsCatalog

## Folder holding the cosmetic GLTF meshes — the "Rigged to Head Bone" variant (skinned to the head
## bone) so the reskin in HumanoidCosmetics binds them to the character's own skeleton.
const COSMETIC_DIR: String = "res://ff27/assets/characters/Universal Base Characters[Standard]/Hairstyles/Rigged to Head Bone/glTF (Godot -Unreal)/"

## Built-in hairstyle options (the Quaternius "Universal Base" cosmetics). `id` is the saved key
## (keep ids stable); `file` is the mesh under COSMETIC_DIR ("" = no hair mesh, i.e. bald).
## The public HAIR list below is this seed PLUS any data-driven CosmeticItem .tres (sourced assets).
const _HAIR_BUILTIN: Array[Dictionary] = [
	{"id": &"none",    "display_name": "Bald",          "file": ""},
	{"id": &"short",   "display_name": "Buzzed",        "file": "Hair_Buzzed.gltf"},
	{"id": &"short_f", "display_name": "Buzzed (Soft)", "file": "Hair_BuzzedFemale.gltf"},
	{"id": &"parted",  "display_name": "Simple Part",   "file": "Hair_SimpleParted.gltf"},
	{"id": &"buns",    "display_name": "Buns",          "file": "Hair_Buns.gltf"},
	{"id": &"long",    "display_name": "Long",          "file": "Hair_Long.gltf"},
	{"id": &"beard",   "display_name": "Beard",         "file": "Hair_Beard.gltf"},
]

## Built-in eyebrow options. "default" = the natural brows for the base body (on the Quaternius bases this
## keeps their built-in brow surface, attaching nothing; on the MakeHuman body_v1 — which ships NO brow
## geometry — it attaches the conformed MH brow MH_DEFAULT_BROW_FILE, see PlayerAvatar.apply_cosmetics).
## "none" hides/omits brows entirely (appended LAST in _static_init, after the sourced styles). The old
## "Arched"/"Soft" Quaternius swap brows were removed (off-style).
const _BROWS_BUILTIN: Array[Dictionary] = [
	{"id": &"default", "display_name": "Default", "file": ""},
]
## The "None" brow option — kept as the final entry so the sourced eyebrow styles list between Default and None.
const _BROW_NONE: Dictionary = {"id": &"none", "display_name": "None", "file": ""}

## The conformed MakeHuman brow used as body_v1's visible "default" brows (it has none baked in). Lives in
## FITTED_COSMETIC_DIR like the conformed hairstyles; resolved via mh_default_brow_path().
const MH_DEFAULT_BROW_FILE: String = "mh_default_brows.glb"

## Folder of data-driven CosmeticItem .tres (sourced hairstyles / eyebrows — e.g. the CC0 MakeHuman
## conversions). Scanned once at class load and appended to HAIR / BROWS, so a new asset needs no code
## edit — exactly like OutfitRegistry scanning shared/data/outfits/. See tools/blender/wardrobe_register.py.
const COSMETICS_CORE_DIR: String = "res://shared/data/cosmetics/"

## The live option lists the creator reads: built-in seed (stable ids) + scanned CosmeticItems.
## Static vars (not consts) so the build folds in the data-driven entries at load.
static var HAIR: Array[Dictionary] = []
static var BROWS: Array[Dictionary] = []

## id(StringName) → the full CosmeticItem (core + mod), so the runtime can read a hairstyle's dye
## (material_maps) and the Clothing Editor can list / clone base items. Built-in seed hairs are plain
## dicts (no CosmeticItem), so they're absent here — they carry no dye and tint via the colour picker.
static var _ITEMS: Dictionary = {}
## mod_id(String) → Array[CosmeticItem] contributed by that mod, kept so a mod unregisters cleanly.
static var _mod_items: Dictionary = {}


## Builds HAIR / BROWS = built-in seed + every CosmeticItem .tres under COSMETICS_CORE_DIR. Runs once
## when the class is first loaded. Unknown-category or duplicate-id entries are skipped (seed wins).
static func _static_init() -> void:
	_rebuild()


## (Re)builds HAIR / BROWS / _ITEMS from the built-in seed + core .tres + every registered mod item.
## Called at load and again after a Save-to-Core (CosmeticsCatalog.reload) or a mod (un)register.
static func _rebuild() -> void:
	HAIR = _HAIR_BUILTIN.duplicate(true)
	BROWS = _BROWS_BUILTIN.duplicate(true)
	_ITEMS = {}
	var seen: Dictionary = {}
	for e: Dictionary in HAIR:
		seen[e["id"]] = true
	for e: Dictionary in BROWS:
		seen[e["id"]] = true
	var cosmetic_paths: Array = ResourceLibrary.list_resource_paths(COSMETICS_CORE_DIR)
	cosmetic_paths.sort()  # deterministic, name-ordered (so eyebrows 01..14 list in order)
	for path: String in cosmetic_paths:
		var item: Resource = ResourceLoader.load(path)
		if item is CosmeticItem:
			_consider(item as CosmeticItem, seen)
	# Mod items fold in after core (mod ids are "mod_<mod>_*", so they never shadow a core id).
	var mod_ids: Array = _mod_items.keys()
	mod_ids.sort()
	for mid: String in mod_ids:
		for ci: CosmeticItem in _mod_items[mid]:
			_consider(ci, seen)
	# "None" goes last, after Default + every sourced eyebrow style.
	BROWS.append(_BROW_NONE.duplicate(true))


## Folds one CosmeticItem into the live lists + the id→item index (skips blank / duplicate ids).
static func _consider(ci: CosmeticItem, seen: Dictionary) -> void:
	if ci.id == &"" or seen.has(ci.id):
		return
	seen[ci.id] = true
	_ITEMS[ci.id] = ci
	if ci.category == CosmeticItem.CATEGORY_BROW:
		BROWS.append(ci.to_catalog_entry())
	else:
		HAIR.append(ci.to_catalog_entry())


## Re-scans the core cosmetics dir (after the Clothing Editor saves a hair/brow variant), keeping any
## registered mod items.
static func reload() -> void:
	_rebuild()


## Registers one mod CosmeticItem under `mod_id`, replacing a prior same-id item within that mod, then
## rebuilds. Called by ModLoader._load_mod_cosmetics.
static func register_mod_cosmetic(ci: CosmeticItem, mod_id: String) -> void:
	if ci == null:
		return
	var list: Array = _mod_items.get(mod_id, [])
	list = list.filter(func(c: CosmeticItem) -> bool: return c.id != ci.id)
	list.append(ci)
	_mod_items[mod_id] = list
	_rebuild()


## Drops every cosmetic contributed by `mod_id` (ModLoader.unregister_mod), then rebuilds.
static func unregister_mod_cosmetics(mod_id: String) -> void:
	if _mod_items.erase(mod_id):
		_rebuild()


## The full CosmeticItem for `id` (core or mod), or null for a built-in seed entry / unknown id.
static func cosmetic_item(id: StringName) -> CosmeticItem:
	return _ITEMS.get(id, null)


## The per-surface dye map for a worn hairstyle / brow id, or {} when it's a plain (un-dyed) cosmetic.
static func cosmetic_material_maps(id: StringName) -> Dictionary:
	var ci: CosmeticItem = _ITEMS.get(id, null)
	return ci.material_maps if ci != null else {}


## Every data-driven CosmeticItem of a category, sorted by display name — backs the Clothing Editor's
## Hair / Brow base list. (Built-in seed cosmetics are excluded; they have no CosmeticItem to clone.)
static func cosmetic_items(category: StringName) -> Array[CosmeticItem]:
	var out: Array[CosmeticItem] = []
	for id: StringName in _ITEMS:
		var ci: CosmeticItem = _ITEMS[id]
		if ci.category == category:
			out.append(ci)
	out.sort_custom(func(a: CosmeticItem, b: CosmeticItem) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


## The resolved glb path for a CosmeticItem's mesh — the body_v1-conformed version when one exists (the
## fit the creator preview + MakeHuman body use). For the Clothing Editor's hair inspect + floating preview.
static func cosmetic_glb_path(ci: CosmeticItem) -> String:
	if ci == null or ci.file == "":
		return ""
	return fitted_cosmetic_path(COSMETIC_DIR + ci.file)

## Eye STYLE options — how the body_v1 eyeballs are rendered (procedural_eye.gdshader's eye_mode). The
## eye-colour axis drives the iris (Human) / solid colour (Solid) / glow colour (Glowing). The `mode` is the
## shader's eye_mode int. Only body_v1 has the procedural eyeballs; other bodies ignore this.
const EYE_STYLES: Array[Dictionary] = [
	{"id": &"human",    "display_name": "Human",    "mode": 2},
	{"id": &"solid",    "display_name": "Solid",    "mode": 0},
	{"id": &"emissive", "display_name": "Glowing",  "mode": 1},
]

## Lip / lipstick STYLES. "nude" = the bare lips (no overlay attached, natural skin colour). The others are
## finishes (named like lipstick products); each attaches the body_v1-conformed lip overlay (mh_lips.glb)
## and renders it at the given roughness/metallic, tinted by the chosen lip colour. Only body_v1 has the
## conformed lip overlay; other bodies ignore this.
const LIP_STYLES: Array[Dictionary] = [
	{"id": &"nude",   "display_name": "Nude",   "roughness": 0.5,  "metallic": 0.0},
	{"id": &"matte",  "display_name": "Matte",  "roughness": 0.85, "metallic": 0.0},
	{"id": &"satin",  "display_name": "Satin",  "roughness": 0.5,  "metallic": 0.05},
	{"id": &"glossy", "display_name": "Glossy", "roughness": 0.18, "metallic": 0.12},
]

## The body_v1-conformed lip overlay mesh (a thin shell over the lips, carrying the mouth/face morph
## blendshapes so it follows lip_fullness/mouth_width/jaw/etc.). Tinted + finished at runtime per lip style.
const MH_LIPS_FILE: String = "mh_lips.glb"


## Folder of body_v1-conformed hair/brow glbs (Surface-Deform-wrapped to the MakeHuman skull by
## tools/blender/autofit_outfit.py). The UE hairstyles are shaped for the bulkier Superhero head, so on
## body_v1 they float off the crown; the conformed versions sit flush.
const FITTED_COSMETIC_DIR: String = "res://shared/3d/bodies/hair_fitted/"


## Maps a raw hair/brow path to its body_v1-conformed glb when one exists, else returns the raw path.
## PlayerAvatar uses this for the MakeHuman body (its head needs the conformed fit); other bodies keep raw.
static func fitted_cosmetic_path(raw_path: String) -> String:
	if raw_path == "":
		return ""
	var fp: String = FITTED_COSMETIC_DIR + raw_path.get_file().get_basename() + ".glb"
	return fp if ResourceLoader.exists(fp) else raw_path


## The shader eye_mode int for an eye-style id (default Human / 2).
static func eye_style_mode(id: StringName) -> int:
	for e: Dictionary in EYE_STYLES:
		if e["id"] == id:
			return int(e["mode"])
	return 2


## The index of an eye-style id in EYE_STYLES (0 when not found) — for the creator's option cycler.
static func eye_style_index_of(id: StringName) -> int:
	return _index_in(EYE_STYLES, id)

## The index of a lip-style id in LIP_STYLES (0 = Nude when not found) — for the creator's option cycler.
static func lip_style_index_of(id: StringName) -> int:
	return _index_in(LIP_STYLES, id)

## The lip overlay's render finish { roughness, metallic } for a lip-style id (Satin defaults if unknown).
static func lip_finish(id: StringName) -> Dictionary:
	for e: Dictionary in LIP_STYLES:
		if e["id"] == id:
			return {"roughness": float(e["roughness"]), "metallic": float(e["metallic"])}
	return {"roughness": 0.5, "metallic": 0.0}

## The resource path to the conformed lip overlay, or "" when the asset isn't present (caller skips lips).
static func mh_lips_path() -> String:
	var p: String = FITTED_COSMETIC_DIR + MH_LIPS_FILE
	return p if ResourceLoader.exists(p) else ""

## Hair-colour palette (index 0 = Natural = unchanged texture; the rest tint via multiply).
const HAIR_COLORS: Array[Dictionary] = [
	{"name": "Natural", "color": Color.WHITE},
	{"name": "Black",   "color": Color(0.12, 0.11, 0.12)},
	{"name": "Brown",   "color": Color(0.45, 0.30, 0.18)},
	{"name": "Auburn",  "color": Color(0.55, 0.22, 0.14)},
	{"name": "Blonde",  "color": Color(0.86, 0.72, 0.42)},
	{"name": "Silver",  "color": Color(0.78, 0.80, 0.85)},
	{"name": "Teal",    "color": Color(0.20, 0.60, 0.62), "dyed": true},
	{"name": "Violet",  "color": Color(0.52, 0.32, 0.66), "dyed": true},
	# Append-only: saves and mods store the numeric preset index.
	{"name": "Soft Black", "color": Color("#353038")},
	{"name": "Espresso", "color": Color("#4B3631")},
	{"name": "Dark Chocolate", "color": Color("#65483E")},
	{"name": "Chestnut", "color": Color("#8D5740")},
	{"name": "Ash Brown", "color": Color("#867465")},
	{"name": "Golden Brown", "color": Color("#A87247")},
	{"name": "Copper", "color": Color("#C56D3D")},
	{"name": "Strawberry Blonde", "color": Color("#DAA275")},
	{"name": "Honey Blonde", "color": Color("#E4B96B")},
	{"name": "Ash Blonde", "color": Color("#C7B89D")},
	{"name": "Platinum", "color": Color("#F5EBDC")},
	{"name": "Steel Gray", "color": Color("#9897A3")},
	{"name": "Cherry Red", "color": Color("#EA263A"), "dyed": true},
	{"name": "Tangerine", "color": Color("#FF7932"), "dyed": true},
	{"name": "Sunflower", "color": Color("#FFD637"), "dyed": true},
	{"name": "Lime", "color": Color("#A6DE31"), "dyed": true},
	{"name": "Emerald", "color": Color("#27BC70"), "dyed": true},
	{"name": "Mint", "color": Color("#8FF3CA"), "dyed": true},
	{"name": "Ice Blue", "color": Color("#8BDEFA"), "dyed": true},
	{"name": "Electric Blue", "color": Color("#416BFF"), "dyed": true},
	{"name": "Lavender", "color": Color("#BE9DEF"), "dyed": true},
	{"name": "Magenta", "color": Color("#E439BF"), "dyed": true},
	{"name": "Bubblegum", "color": Color("#FA87C1"), "dyed": true},
	{"name": "Rose Pink", "color": Color("#F97B99"), "dyed": true},
]

## Default eyebrow-colour index into HAIR_COLORS (1 = Black) — brows read dark by default, independent of
## the hairstyle's colour. (Index 0 "Natural" = white tint, undesirable for the textureless brow material.)
const BROW_COLOR_DEFAULT: int = 1
const BROW_PALETTE_SIZE: int = 8  # Keep the original independent brow choices.

## Eye-colour palette (index 0 = Natural = unchanged).
const EYE_COLORS: Array[Dictionary] = [
	{"name": "Natural", "color": Color.WHITE},
	{"name": "Brown",   "color": Color(0.55, 0.36, 0.20)},
	{"name": "Hazel",   "color": Color(0.62, 0.50, 0.26)},
	{"name": "Green",   "color": Color(0.36, 0.58, 0.34)},
	{"name": "Blue",    "color": Color(0.40, 0.56, 0.78)},
	{"name": "Grey",    "color": Color(0.55, 0.58, 0.62)},
]

## Lipstick colour presets (used by the lip styles; index 0 is the default when a lip style is first chosen).
## Every entry is a real lipstick colour — there is no "Natural" here because "no lipstick" is the Nude STYLE.
const LIPSTICK_COLORS: Array[Dictionary] = [
	{"name": "Classic Red", "color": Color(0.72, 0.09, 0.13)},
	{"name": "Rose",        "color": Color(0.78, 0.32, 0.40)},
	{"name": "Coral",       "color": Color(0.93, 0.45, 0.40)},
	{"name": "Pink",        "color": Color(0.88, 0.45, 0.62)},
	{"name": "Berry",       "color": Color(0.55, 0.13, 0.30)},
	{"name": "Plum",        "color": Color(0.42, 0.18, 0.34)},
	{"name": "Nude Beige",  "color": Color(0.80, 0.54, 0.48)},
	{"name": "Mauve",       "color": Color(0.62, 0.40, 0.45)},
]

## Skin-tone palette (index 0 = Natural = unchanged; the rest shade darker via multiply).
const SKIN_TONES: Array[Dictionary] = [
	{"name": "Base Skin", "color": Color.WHITE},
	{"name": "Tan",     "color": Color(0.82, 0.66, 0.52)},
	{"name": "Olive",   "color": Color(0.70, 0.56, 0.42)},
	{"name": "Brown",   "color": Color(0.54, 0.40, 0.30)},
	{"name": "Deep",    "color": Color(0.40, 0.29, 0.22)},
	{"name": "Ebony",   "color": Color(0.28, 0.21, 0.17)},
	# Append-only: the original six saved tints stay at their original indices.
	{"name": "Fair Cool", "color": Color("#F2D9D1")},
	{"name": "Fair Neutral", "color": Color("#F5E1D0")},
	{"name": "Fair Warm", "color": Color("#F7DDBE")},
	{"name": "Light Cool", "color": Color("#E6C1B9")},
	{"name": "Light Neutral", "color": Color("#E9C8AB")},
	{"name": "Light Golden", "color": Color("#E5BF94")},
	{"name": "Light Olive", "color": Color("#D2BD99")},
	{"name": "Medium Rosy", "color": Color("#C69989")},
	{"name": "Medium Neutral", "color": Color("#C9A084")},
	{"name": "Medium Golden", "color": Color("#C79D73")},
	{"name": "Medium Olive", "color": Color("#B5A077")},
	{"name": "Medium-Deep Warm", "color": Color("#A87958")},
	{"name": "Medium-Deep Olive", "color": Color("#978364")},
	{"name": "Deep Red-Brown", "color": Color("#855B53")},
	{"name": "Deep Golden", "color": Color("#8F6549")},
	{"name": "Deep Neutral", "color": Color("#735B50")},
	{"name": "Rich Cool", "color": Color("#5E4848")},
	{"name": "Rich Warm", "color": Color("#634737")},
]

## Body-shape axes — each a float in [0, 1] stored under its `key`, BODY_NEUTRAL (0.5) = neutral / base body
## unchanged. As of character Phase 1 these route through BodyShapeCompat → MorphRegistry channels and are
## COMPOSED into blendshape weights by MorphComposer (this catalogue only stores/sanitises the values).
##
## The master "Feminine ⟷ Masculine" slider drives BODY_MASTER_KEY (the gender macro); MorphComposer uses it
## to set the GRANULAR region defaults, and the granular sliders below apply OFFSETS on top (0.5 = follow the
## gender default). BODY_COMP_AXES (weight / muscle) compose independently. SKELETAL_AXES (height / limb) are
## the retained BONE role — HumanoidBodyShape scales bones from them, not morphs.
const BODY_NEUTRAL: float = 0.5

## The master gender macro key (Feminine 0 ⟷ Masculine 1, 0.5 androgynous).
const BODY_MASTER_KEY: String = "body_masc"

## Granular region sliders (offsets on top of the gender default).
const BODY_AXES: Array[Dictionary] = [
	{"key": "body_shoulders", "region": &"shoulders", "name": "Shoulders"},
	{"key": "body_chest",     "region": &"chest",     "name": "Chest"},
	{"key": "body_bust",      "region": &"bust",      "name": "Bust"},
	{"key": "body_hips",      "region": &"hips",      "name": "Hips"},
]

## Body-composition sliders (gender-independent, additive).
const BODY_COMP_AXES: Array[Dictionary] = [
	{"key": "body_weight", "name": "Weight"},
	{"key": "body_muscle", "name": "Muscle"},
	{"key": "body_age",    "name": "Age (young ⟷ old)"},
]

## Face-sculpt axes (FACE tab) — each centred at NEUTRAL (0.5). Drive the baked face.* morphs.
const FACE_AXES: Array[Dictionary] = [
	{"key": "face_brow_height", "name": "Brow Height"},
	{"key": "face_brow_width",  "name": "Brow Width"},
	{"key": "face_eye_size",    "name": "Eye Size"},
	{"key": "face_eye_spacing", "name": "Eye Spacing"},
	{"key": "face_cheek",       "name": "Cheeks"},
	{"key": "face_nose_length", "name": "Nose Length"},
	{"key": "face_nose_width",  "name": "Nose Width"},
	{"key": "face_jaw_width",   "name": "Jaw Width"},
	{"key": "face_chin_length", "name": "Chin Length"},
	{"key": "face_mouth_width", "name": "Mouth Width"},
	{"key": "face_lip_fullness","name": "Lip Fullness"},
	{"key": "face_ear_size",    "name": "Ear Size"},
	# Elf ears: ADDITIVE (default 0 = human, 1 = full point) — seeded to 0 via ADDITIVE_BODY_KEYS, not NEUTRAL.
	{"key": "face_ear_pointiness", "name": "Elf Ears"},
]

## Ethnicity / heritage axes — ADDITIVE (default 0, range 0..1): blend toward each heritage on top of the
## base. Stored under ALL_BODY_KEYS but seeded to 0 (not NEUTRAL) — see default_for / normalize.
const ETHNICITY_AXES: Array[Dictionary] = [
	{"key": "eth_african",   "name": "African"},
	{"key": "eth_asian",     "name": "Asian"},
	{"key": "eth_caucasian", "name": "European"},
]

## Skeletal-scale sliders (bones/skeleton, not morphs): overall size, vertical-only height, and the split
## arm + leg length. (Pre-split saves used a single "Limb Length" → body_limb; normalize() migrates it.)
const SKELETAL_AXES: Array[Dictionary] = [
	{"key": "body_scale",  "name": "Overall Scale"},
	{"key": "body_height", "name": "Height"},
	{"key": "body_arm",    "name": "Arm Length"},
	{"key": "body_leg",    "name": "Leg Length"},
	# Head size: 0.5 neutral = base head; ENLARGEMENT-ONLY — the left half stays at the base (never smaller),
	# the right half scales up to 1.8× the base head, granularly. Only the head bone scales, so the neck/body
	# are untouched. (The dramatic "big-head" look is the separate global cheat.) See HumanoidBodyShape.
	{"key": "head_size",   "name": "Head Size"},
]

## All body-shape keys that default to neutral and clamp to [0,1] (master + regions + comp + skeletal).
const ALL_BODY_KEYS: Array[String] = [
	"body_masc",
	"body_shoulders", "body_chest", "body_bust", "body_hips",
	"body_weight", "body_muscle", "body_age",
	"face_brow_height", "face_brow_width", "face_eye_size", "face_eye_spacing", "face_cheek",
	"face_nose_length", "face_nose_width", "face_jaw_width", "face_chin_length", "face_mouth_width",
	"face_lip_fullness", "face_ear_size",
	"body_scale", "body_height", "body_arm", "body_leg", "head_size",
]

## Additive body keys (heritage): default 0 (not NEUTRAL), clamp [0,1]. Kept separate so default_for /
## normalize seed them to 0.
const ADDITIVE_BODY_KEYS: Array[String] = ["eth_african", "eth_asian", "eth_caucasian", "face_ear_pointiness"]


## The default cosmetics for a character (used before the player customises them). The Heroine
## defaults to long hair, the Hero to a buzzed cut; both keep natural colours and built-in brows.
## Each colour axis carries a palette INDEX plus an optional custom hex OVERRIDE ("" = use the
## palette preset); the override lets the Character Creator's colour picker store any hex code.
## Body shape defaults to NEUTRAL on both base bodies (the slider biases the authored silhouette, so
## "no change" is the natural starting point); the Heroine still defaults to long hair, the Hero buzzed.
static func default_for(id: StringName) -> Dictionary:
	var base: Dictionary = {"hair": &"short", "hair_color": 0, "hair_color_hex": "", "brows": &"default", "brow_color": BROW_COLOR_DEFAULT, "brow_color_hex": "", "eye_color": 0, "eye_color_hex": "", "eye_style": &"human", "skin": 0, "skin_hex": "", "lip_style": &"nude", "lip_color": 0, "lip_color_hex": ""}
	if id == &"heroine":
		base["hair"] = &"long"
	for key: String in ALL_BODY_KEYS:
		base[key] = BODY_NEUTRAL
	for key: String in ADDITIVE_BODY_KEYS:
		base[key] = 0.0
	return base


## Sanitises a (possibly disk-loaded) cosmetics dict: coerces ids to StringName, validates them
## against the catalogue, clamps colour indices into range, and canonicalises each axis's custom hex
## override (to "#rrggbb" or "" when absent/invalid). Body-shape axes default to NEUTRAL and clamp into
## [0, 1] (so older saves with no body keys read as androgynous). Always returns all keys.
static func normalize(cosm: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"hair": _valid_id(HAIR, cosm.get("hair", &"short"), &"none"),
		"hair_color": clampi(int(cosm.get("hair_color", 0)), 0, HAIR_COLORS.size() - 1),
		"hair_color_hex": _valid_hex(cosm.get("hair_color_hex", "")),
		"brows": _valid_id(BROWS, cosm.get("brows", &"default"), &"default"),
		# Eyebrow colour: own index into HAIR_COLORS (+ hex override), decoupled from hair_color.
		"brow_color": clampi(int(cosm.get("brow_color", BROW_COLOR_DEFAULT)), 0, BROW_PALETTE_SIZE - 1),
		"brow_color_hex": _valid_hex(cosm.get("brow_color_hex", "")),
		"eye_color": clampi(int(cosm.get("eye_color", 0)), 0, EYE_COLORS.size() - 1),
		"eye_color_hex": _valid_hex(cosm.get("eye_color_hex", "")),
		"eye_style": _valid_id(EYE_STYLES, cosm.get("eye_style", &"human"), &"human"),
		"skin": clampi(int(cosm.get("skin", 0)), 0, SKIN_TONES.size() - 1),
		"skin_hex": _valid_hex(cosm.get("skin_hex", "")),
		# Lips: a style (Nude = no lipstick) + a lipstick colour index (+ hex override).
		"lip_style": _valid_id(LIP_STYLES, cosm.get("lip_style", &"nude"), &"nude"),
		"lip_color": clampi(int(cosm.get("lip_color", 0)), 0, LIPSTICK_COLORS.size() - 1),
		"lip_color_hex": _valid_hex(cosm.get("lip_color_hex", "")),
	}
	# All body-shape keys (master / regions / comp / skeletal): default neutral, clamp to [0,1]. Older saves
	# with only body_shoulders/chest/hips read the rest as neutral, so they migrate untouched.
	for key: String in ALL_BODY_KEYS:
		out[key] = clampf(float(cosm.get(key, BODY_NEUTRAL)), 0.0, 1.0)
	for key: String in ADDITIVE_BODY_KEYS:
		out[key] = clampf(float(cosm.get(key, 0.0)), 0.0, 1.0)
	# Migrate the pre-split single "Limb Length": a save carrying body_limb but not the new split keys seeds
	# both arm + leg from it. New saves carry body_arm/body_leg directly, so this is a no-op for them.
	if cosm.has("body_limb"):
		var limb: float = clampf(float(cosm.get("body_limb", BODY_NEUTRAL)), 0.0, 1.0)
		if not cosm.has("body_arm"):
			out["body_arm"] = limb
		if not cosm.has("body_leg"):
			out["body_leg"] = limb
	# Keep the versioned payload portable, including designs authored for a different body version.
	if cosm.get("tattoo") is Dictionary:
		out["tattoo"] = cosm["tattoo"].duplicate(true)
	return out


## The resource path to a hairstyle's mesh, or "" for the bald / unknown entry.
static func hair_path(id: StringName) -> String:
	return _path_in(HAIR, id)


## The resource path to an eyebrow style's mesh, or "" for default / none / unknown.
static func brow_path(id: StringName) -> String:
	return _path_in(BROWS, id)


## The resource path to the conformed MakeHuman "default" brow (body_v1 ships no brow geometry, so its
## "default" brow IS this mesh). "" when the asset isn't present, so the caller cleanly skips it.
static func mh_default_brow_path() -> String:
	var p: String = FITTED_COSMETIC_DIR + MH_DEFAULT_BROW_FILE
	return p if ResourceLoader.exists(p) else ""


## The tint colour for a palette index (Color.WHITE when out of range, i.e. no tint).
static func hair_color(i: int) -> Color:
	return _col(HAIR_COLORS, i)


static func eye_color(i: int) -> Color:
	return _col(EYE_COLORS, i)


static func skin_tone(i: int) -> Color:
	return _col(SKIN_TONES, i)


## The EFFECTIVE colour for an axis, given a (normalised) cosmetics dict: the custom hex override when
## one is set, else the palette preset at the stored index. PlayerAvatar.apply_cosmetics resolves the
## tint through these so the live player and every preview honour a picked colour exactly.
static func effective_hair_color(cosm: Dictionary) -> Color:
	return _effective_color(HAIR_COLORS, int(cosm.get("hair_color", 0)), str(cosm.get("hair_color_hex", "")))


## Eyebrow colour — its OWN axis (not anchored to hair). Reuses the HAIR_COLORS palette (the natural brow
## range) with an independent index + hex override, so brows can be coloured separately from the hairstyle.
static func effective_brow_color(cosm: Dictionary) -> Color:
	return _effective_color(HAIR_COLORS, int(cosm.get("brow_color", BROW_COLOR_DEFAULT)), str(cosm.get("brow_color_hex", "")))


static func effective_eye_color(cosm: Dictionary) -> Color:
	return _effective_color(EYE_COLORS, int(cosm.get("eye_color", 0)), str(cosm.get("eye_color_hex", "")))


static func effective_skin_color(cosm: Dictionary) -> Color:
	return _effective_color(SKIN_TONES, int(cosm.get("skin", 0)), str(cosm.get("skin_hex", "")))


## The effective lipstick colour (preset index or hex override) for the lip overlay tint.
static func effective_lip_color(cosm: Dictionary) -> Color:
	return _effective_color(LIPSTICK_COLORS, int(cosm.get("lip_color", 0)), str(cosm.get("lip_color_hex", "")))


## The body-shape dict in region keys (`shoulders`/`chest`/`hips`), mapped from the stored `body_*`
## cosmetics keys and clamped into [0, 1]. DEPRECATED for the live render path: as of the morph-target
## migration, PlayerAvatar passes the whole cosmetics dict to HumanoidBodyShape, which routes the `body_*`
## keys through BodyShapeCompat to morph channels itself (see plugin_api/character/). Kept for any tool that
## still wants the region view; the keys are unchanged so it round-trips.
static func body_shape(cosm: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for axis: Dictionary in BODY_AXES:
		out[axis["region"]] = clampf(float(cosm.get(axis["key"], BODY_NEUTRAL)), 0.0, 1.0)
	return out


## The index of a hairstyle id in HAIR (0 when not found) — used by the creator's option cycler.
static func hair_index_of(id: StringName) -> int:
	return _index_in(HAIR, id)


## The index of an eyebrow id in BROWS (0 when not found).
static func brow_index_of(id: StringName) -> int:
	return _index_in(BROWS, id)


# ── Internal helpers ─────────────────────────────────────────────────────────────────────

static func _valid_id(list: Array[Dictionary], raw: Variant, fallback: StringName) -> StringName:
	var id: StringName = StringName(str(raw))
	for e: Dictionary in list:
		if e["id"] == id:
			return id
	return fallback


static func _path_in(list: Array[Dictionary], id: StringName) -> String:
	for e: Dictionary in list:
		if e["id"] == id:
			var f: String = str(e.get("file", ""))
			return "" if f == "" else COSMETIC_DIR + f
	return ""


static func _col(list: Array[Dictionary], i: int) -> Color:
	if i < 0 or i >= list.size():
		return Color.WHITE
	return list[i]["color"]


## Canonicalises a custom-colour override to "#rrggbb", or "" when blank/invalid. Cosmetic colours are
## an albedo MULTIPLY tint (see PlayerAvatar.apply_cosmetics), so a freely-picked colour is stored as a
## hex code that overrides the palette index for its axis.
static func _valid_hex(raw: Variant) -> String:
	var s: String = str(raw).strip_edges()
	if s == "":
		return ""
	if not s.begins_with("#"):
		s = "#" + s
	if not Color.html_is_valid(s):
		return ""
	return "#" + Color.html(s).to_html(false)


## Resolves an axis colour: the custom hex when valid/non-empty, else the palette entry at `index`.
static func _effective_color(palette: Array[Dictionary], index: int, hex: String) -> Color:
	if hex != "" and Color.html_is_valid(hex):
		return Color.html(hex)
	return _col(palette, index)


static func _index_in(list: Array[Dictionary], id: StringName) -> int:
	for i: int in range(list.size()):
		if list[i]["id"] == id:
			return i
	return 0
