## CharacterDef — a data-driven playable character: a named preset over one of the base humanoid
## rigs (The Hero / The Heroine) plus saved cosmetics (hair / brows / colour axes) and a worn gear
## loadout. This is the unit the Character Creator now *creates* and saves, so player-made
## characters persist across launches and can be shared as mods or committed to the game core.
##
## Three sources produce a CharacterDef (see CharacterRegistry):
##   • builtin — synthesised from CharacterRoster's hardcoded roster (no file backs it).
##   • core    — a .tres under res://shared/data/characters/ (ResourceSaver-written; ADD-ONLY —
##               the editor never deletes these).
##   • mod     — a JSON entry in user://mods/<mod>/characters.json (shareable / exportable).
##
## Rendering reuses the existing avatar pipeline unchanged: base_id picks the GLB rig
## (PlayerAvatar.build_entry), cosmetics drive PlayerAvatar.apply_cosmetics, loadout drives
## PlayerAvatar.apply_loadout. No new mesh is shipped — a custom character is a preset over an
## existing rig, so it works entirely at runtime with no GLB import step.
class_name CharacterDef
extends Resource

@export_group("Identity")
## Stable id (the saved-selection key and the .tres / JSON id). Keep ids stable.
@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
## The base rig this character is built on — a *playable* CharacterRoster id (hero / heroine).
@export var base_id: StringName = &"hero"
## Season tag. Custom characters are authored as MOD; Save-to-Core may keep MOD or retag.
@export var season: Constants.Season = Constants.Season.MOD

@export_group("Appearance")
## Cosmetics dict (hair / brows / 3 colour axes + hex overrides). See CosmeticsCatalog.normalize.
@export var cosmetics: Dictionary = {}
## Worn gear loadout: { slot_int(EquipmentData.Slot): item_id(String) }. Visual-only.
@export var loadout: Dictionary = {}
## Worn-garment colourways, parallel to `loadout`: { slot_int: palette_id(String) }. A slot's garment is
## recoloured by this ClothingPalette at equip time (one base item serves every colour). Missing = default.
@export var loadout_palettes: Dictionary = {}

# ── Runtime-only routing (NOT exported — never serialised into the .tres) ──────────────────────────
## Where this def came from: &"builtin" / &"core" / &"mod". Drives the editor's add-only guard.
var source: StringName = &"builtin"
## For mod defs: the owning mod id (so edits / exports route to the right characters.json).
var mod_id: String = ""
## For core defs: the on-disk .tres path (so Save-to-Core overwrites in place).
var tres_path: String = ""


## A normalised roster-entry dict matching CharacterRoster's shape, so the Character Creator and
## PlayerAvatar consume a CharacterDef exactly like a built-in roster entry. The `glb` is resolved
## from the base rig (a custom character borrows its base body's model + placement).
func to_roster_entry() -> Dictionary:
	var base: Dictionary = CharacterRoster.get_builtin(base_id)
	return {
		"id": id,
		"display_name": display_name,
		"description": description,
		"glb": str(base.get("glb", "")),
		"scale": float(base.get("scale", 1.0)),
		"y_offset": float(base.get("y_offset", -0.9)),
		"yaw_deg": float(base.get("yaw_deg", 0.0)),
		"playable": true,
		"base_id": base_id,
		"source": source,
	}


## Serialises to a plain JSON dictionary for a mod's characters.json. Loadout slot ints become
## string keys (JSON object keys are strings); CharacterRegistry.from_json reverses it.
func to_json() -> Dictionary:
	var loadout_json: Dictionary = {}
	for slot: Variant in loadout:
		loadout_json[str(slot)] = str(loadout[slot])
	var palettes_json: Dictionary = {}
	for slot: Variant in loadout_palettes:
		palettes_json[str(slot)] = str(loadout_palettes[slot])
	return {
		"id": String(id),
		"display_name": display_name,
		"description": description,
		"base_id": String(base_id),
		"season": Constants.Season.keys()[season],
		"cosmetics": cosmetics.duplicate(true),
		"loadout": loadout_json,
		"loadout_palettes": palettes_json,
	}
