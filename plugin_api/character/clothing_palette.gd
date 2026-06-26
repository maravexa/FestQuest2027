## ClothingPalette — a reusable colour "tint code" for garments: a Main / Alt / Accent colour trio (+
## optional per-role finish) that any base OutfitItem can wear. It is the clothing analogue of a card art
## THEME — global, base-agnostic data — except it is PROCEDURAL (colours, not a per-garment image), so one
## palette recolours every garment through ClothingDyer's MAIN/ALT/ACCENT role map. This is how 8 element
## colourways × {tunic, hood, leggings, boots} costs 8 + 4 resources instead of 32 near-identical .tres:
## the geometry + role map lives on the base garment, the colours live here, and the worn item is
## (base_id + palette_id) resolved at equip time (HumanoidOutfit → ClothingDyer).
##
## Art only — never stats or economy. Autoload-free, no ff27 dependency.
class_name ClothingPalette
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
## Stable id (the "tint code" stored in a loadout's palette slot). Keep ids stable.
@export var id: StringName = &""
@export var display_name: String = ""
## Optional grouping tag (e.g. &"element") — informational, for editor/UI grouping.
@export var category: StringName = &""

@export_group("Colours")
## The three dye-role colours. A garment with only a Main surface uses `main`; richer garments map alt /
## accent to their secondary surfaces (per the base's role map).
@export var main: Color = Color.WHITE
@export var alt: Color = Color.WHITE
@export var accent: Color = Color.WHITE

@export_group("Finish")
## Optional per-role finish overrides: { "main"/"alt"/"accent": { metallic, roughness, emission (Color),
## emission_energy } }. Empty = colour-only tint (the base material's finish is kept). Lets a palette add
## e.g. a metallic gold accent or an emissive glow.
@export var finish: Dictionary = {}


## { "main": Color, "alt": Color, "accent": Color } — fed to ClothingDyer.build_material_maps as `colors`.
func colors_dict() -> Dictionary:
	return {"main": main, "alt": alt, "accent": accent}


## The per-role finish dict (already in ClothingDyer's `finish` shape). A copy, so callers can't mutate the
## shared resource.
func finish_dict() -> Dictionary:
	return finish.duplicate(true)


## Serialises to a plain JSON dict for a mod's palettes.json (reversed by from_json).
func to_json() -> Dictionary:
	return {
		"id": String(id),
		"display_name": display_name,
		"category": String(category),
		"main": main.to_html(false),
		"alt": alt.to_html(false),
		"accent": accent.to_html(false),
		"finish": finish.duplicate(true),
	}


## Builds a mod ClothingPalette from a palettes.json entry. The id is prefixed "mod_<mod_id>_" so a mod
## palette can't collide with a core one. Returns null when malformed.
static func from_json(data: Dictionary, mod_id: String) -> ClothingPalette:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ClothingPalette: mod '%s' has a palette with no id; skipped." % mod_id)
		return null
	var p := ClothingPalette.new()
	p.schema_version = SCHEMA_VERSION
	p.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	p.display_name = str(data.get("display_name", raw_id))
	p.category = StringName(str(data.get("category", "")))
	p.main = _hex(data.get("main", "#ffffff"))
	p.alt = _hex(data.get("alt", "#ffffff"))
	p.accent = _hex(data.get("accent", "#ffffff"))
	if data.get("finish", null) is Dictionary:
		p.finish = (data.get("finish") as Dictionary).duplicate(true)
	return p


static func _hex(v: Variant) -> Color:
	var s: String = str(v)
	return Color.html(s) if Color.html_is_valid(s) else Color.WHITE
