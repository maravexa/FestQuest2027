## OutfitItemRegistry — resolves an outfit id to its baked `OutfitItem` (the character-Phase-2 worn
## clothing: a conformed, morph-following garment produced by tools/blender/autofit_outfit.py).
##
## OutfitItem .tres live under ITEMS_DIR (res://shared/data/outfits/items/), keyed by their `id` — which
## matches the corresponding `OutfitDefinition` id (e.g. `outfit_ranger_m`), so the runtime can ask "is
## there a baked, body_v1-conforming version of this outfit?" and prefer it over the raw parts.
##
## Pure static, lazily-scanned, autoload-free (like OutfitRegistry / CosmeticsCatalog). It is the
## `_outfit_resolver` CharacterAssembler equips through, and PlayerAvatar.apply_loadout queries it to
## decide between the Phase-2 path (HumanoidOutfit + morph-driven cloth) and the legacy raw-parts path.
class_name OutfitItemRegistry

## Folder holding baked OutfitItem .tres. A SUBDIR of the OutfitDefinition core dir so OutfitRegistry's
## top-level scan (non-recursive) never trips over these.
const ITEMS_DIR: String = "res://shared/data/outfits/items/"

static var _scanned: bool = false
static var _by_id: Dictionary = {}    ## core/dev: StringName -> OutfitItem (scanned from ITEMS_DIR)
## mod_id(String) -> Array[OutfitItem], kept per mod so a mod can be unregistered cleanly (ModLoader).
static var _mod: Dictionary = {}


static func _ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_by_id.clear()
	# ResourceLibrary rather than a bare .tres filter: exported builds list these as
	# `<name>.tres.remap`, so the filter matched nothing and every baked outfit went missing.
	# An empty result stays normal — no baked outfits yet means callers fall back to the legacy
	# raw-parts path, exactly as a missing directory did.
	for path: String in ResourceLibrary.list_resource_paths(ITEMS_DIR):
		var res: Resource = load(path)
		if res is OutfitItem:
			var item: OutfitItem = res as OutfitItem
			var key: StringName = item.id if item.id != &"" else StringName(path.get_file().get_basename())
			_by_id[key] = item
		else:
			push_warning("OutfitItemRegistry: '%s' is not an OutfitItem; skipped." % path.get_file())


## Forces a re-scan (after authoring a new baked outfit at dev time).
static func reload() -> void:
	_scanned = false
	_ensure_scanned()


## Every core (dev-authored) baked OutfitItem, sorted by display name — backs the Clothing Editor's base
## list. Mod items are excluded (the editor dyes the shipped base wardrobe).
static func all_items() -> Array[OutfitItem]:
	_ensure_scanned()
	var out: Array[OutfitItem] = []
	for key: Variant in _by_id:
		out.append(_by_id[key])
	out.sort_custom(func(a: OutfitItem, b: OutfitItem) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


## The baked OutfitItem for `id`, or null when none exists (caller falls back to the legacy parts path).
## Core (ITEMS_DIR) items win on an id clash; mod ids are "mod_<mod>_*" so they don't collide in practice.
static func get_item(id: StringName) -> OutfitItem:
	_ensure_scanned()
	if _by_id.has(id):
		return _by_id[id]
	for mid: String in _mod:
		for item: OutfitItem in _mod[mid]:
			if item.id == id:
				return item
	return null


## True when a baked, body-conforming OutfitItem exists for `id` (core or mod).
static func has_item(id: StringName) -> bool:
	return get_item(id) != null


# ── Mod registration (ModLoader-driven, mirrors OutfitRegistry) ─────────────────────────────────────

## Registers one mod OutfitItem under `mod_id`, replacing any prior item with the same id within that mod
## (clean reload). Kept grouped by mod so unregister_mod can drop a whole mod's contributions.
static func register_mod_item(item: OutfitItem, mod_id: String) -> void:
	_ensure_scanned()
	if item == null:
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(i: OutfitItem) -> bool: return i.id != item.id)
	list.append(item)
	_mod[mod_id] = list


## Drops every OutfitItem contributed by `mod_id` (ModLoader.disable/unregister).
static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)
