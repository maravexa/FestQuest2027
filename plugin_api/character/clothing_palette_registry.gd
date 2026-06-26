## ClothingPaletteRegistry — the single source of truth for every ClothingPalette (garment colourway),
## mirroring OutfitItemRegistry: core .tres under PALETTE_DIR plus mod palettes registered by ModLoader.
## The equip path (HumanoidOutfit) resolves a worn garment's palette id through here and hands the colours
## to ClothingDyer; the Clothing Editor's palette mode and the creator's palette scroller list them.
##
## Pure static, lazily-scanned, autoload-free (like OutfitItemRegistry / CosmeticsCatalog).
class_name ClothingPaletteRegistry

## Folder holding core ClothingPalette .tres (the shipped element colourways + any editor-saved ones).
const PALETTE_DIR: String = "res://shared/data/clothing_palettes/"

static var _scanned: bool = false
static var _by_id: Dictionary = {}    ## StringName id -> ClothingPalette (core)
## mod_id(String) -> Array[ClothingPalette], kept per mod so a mod unregisters cleanly.
static var _mod: Dictionary = {}


static func _ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_by_id.clear()
	var dir: DirAccess = DirAccess.open(PALETTE_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var res: Resource = load(PALETTE_DIR + file_name)
			if res is ClothingPalette:
				var p: ClothingPalette = res as ClothingPalette
				var key: StringName = p.id if p.id != &"" else StringName(file_name.get_basename())
				_by_id[key] = p
			else:
				push_warning("ClothingPaletteRegistry: '%s' is not a ClothingPalette; skipped." % file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


## Forces a re-scan (after the Clothing Editor saves a palette .tres at dev time).
static func reload() -> void:
	_scanned = false
	_ensure_scanned()


## The palette for `id` (core or mod), or null. Core wins on an id clash; mod ids are "mod_<mod>_*".
static func get_palette(id: StringName) -> ClothingPalette:
	_ensure_scanned()
	if _by_id.has(id):
		return _by_id[id]
	for mid: String in _mod:
		for p: ClothingPalette in _mod[mid]:
			if p.id == id:
				return p
	return null


## True when a palette with `id` exists.
static func has_palette(id: StringName) -> bool:
	return get_palette(id) != null


## Every palette (core then mod), sorted by display name — backs the editor + creator palette pickers.
static func all_palettes() -> Array[ClothingPalette]:
	_ensure_scanned()
	var out: Array[ClothingPalette] = []
	for key: StringName in _by_id:
		out.append(_by_id[key])
	var mod_ids: Array = _mod.keys()
	mod_ids.sort()
	for mid: String in mod_ids:
		for p: ClothingPalette in _mod[mid]:
			out.append(p)
	out.sort_custom(func(a: ClothingPalette, b: ClothingPalette) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


# ── Mod registration (ModLoader-driven, mirrors OutfitItemRegistry) ─────────────────────────────────

static func register_mod_palette(p: ClothingPalette, mod_id: String) -> void:
	_ensure_scanned()
	if p == null:
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(x: ClothingPalette) -> bool: return x.id != p.id)
	list.append(p)
	_mod[mod_id] = list


static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)
