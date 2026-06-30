## AmmoRegistry — resolves an ammo id to its AmmoDefinition. Ammo lives as .tres under AMMO_DIR
## (res://shared/data/weapons/ammo/), keyed by `id`. Pure static, lazily scanned, autoload-free, with a mod
## layer — a direct mirror of WeaponComponentRegistry. The inventory COUNT of each ammo type lives in
## InventoryManager (Category.AMMO); this registry serves the static profile/rider/economy DATA.
class_name AmmoRegistry

const AMMO_DIR: String = "res://shared/data/weapons/ammo/"

static var _scanned: bool = false
static var _by_id: Dictionary = {}    ## core: StringName -> AmmoDefinition
## mod_id(String) -> Array[AmmoDefinition]
static var _mod: Dictionary = {}


static func _ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_by_id.clear()
	var dir: DirAccess = DirAccess.open(AMMO_DIR)
	if dir == null:
		return  # no ammo authored yet — normal before the Phase 2 content pass.
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var res: Resource = load(AMMO_DIR + file_name)
			if res is AmmoDefinition:
				var item: AmmoDefinition = res as AmmoDefinition
				var key: StringName = item.id if item.id != &"" else StringName(file_name.get_basename())
				_by_id[key] = item
			else:
				push_warning("AmmoRegistry: '%s' is not an AmmoDefinition; skipped." % file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


## Forces a re-scan (after authoring new ammo at dev time).
static func reload() -> void:
	_scanned = false
	_ensure_scanned()


## The ammo for `id` (core, then mods), or null when unknown.
static func get_ammo(id: StringName) -> AmmoDefinition:
	_ensure_scanned()
	if _by_id.has(id):
		return _by_id[id]
	for mid: String in _mod:
		for item: AmmoDefinition in _mod[mid]:
			if item.id == id:
				return item
	return null


static func has_ammo(id: StringName) -> bool:
	return get_ammo(id) != null


## Every known ammo (core + mod), sorted by display name.
static func all_ammo() -> Array[AmmoDefinition]:
	_ensure_scanned()
	var out: Array[AmmoDefinition] = []
	for key: Variant in _by_id:
		out.append(_by_id[key])
	for mid: String in _mod:
		out.append_array(_mod[mid])
	out.sort_custom(func(a: AmmoDefinition, b: AmmoDefinition) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


## All ammo whose ammo_family is in `families` (a launcher archetype's accepted_ammo), sorted by name.
static func for_families(families: Array) -> Array[AmmoDefinition]:
	var out: Array[AmmoDefinition] = []
	for a: AmmoDefinition in all_ammo():
		if families.has(a.ammo_family):
			out.append(a)
	return out


# ── Mod registration (ModLoader-driven, mirrors WeaponComponentRegistry) ─────────────────────────────

static func register_mod_ammo(item: AmmoDefinition, mod_id: String) -> void:
	_ensure_scanned()
	if item == null:
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(i: AmmoDefinition) -> bool: return i.id != item.id)
	list.append(item)
	_mod[mod_id] = list


static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)
