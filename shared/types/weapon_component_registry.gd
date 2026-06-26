## WeaponComponentRegistry — resolves a component id to its WeaponComponent. Components live as .tres
## under COMPONENTS_DIR (res://shared/data/weapons/components/), keyed by `id`. The Blacksmith editor
## populates its per-class variety pickers from here, and WeaponAssembler resolves a blueprint's
## component ids through here.
##
## Pure static, lazily-scanned, autoload-free (mirrors OutfitItemRegistry). Mods contribute components
## under a mod id so they can be unregistered cleanly.
class_name WeaponComponentRegistry

const COMPONENTS_DIR: String = "res://shared/data/weapons/components/"

static var _scanned: bool = false
static var _by_id: Dictionary = {}    ## core: StringName -> WeaponComponent
## mod_id(String) -> Array[WeaponComponent]
static var _mod: Dictionary = {}


static func _ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_by_id.clear()
	var dir: DirAccess = DirAccess.open(COMPONENTS_DIR)
	if dir == null:
		return  # no components authored yet — normal before split_weapons.py + the generator are run.
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var res: Resource = load(COMPONENTS_DIR + file_name)
			if res is WeaponComponent:
				var item: WeaponComponent = res as WeaponComponent
				var key: StringName = item.id if item.id != &"" else StringName(file_name.get_basename())
				_by_id[key] = item
			else:
				push_warning("WeaponComponentRegistry: '%s' is not a WeaponComponent; skipped." % file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


## Forces a re-scan (after authoring a new component at dev time).
static func reload() -> void:
	_scanned = false
	_ensure_scanned()


## The component for `id` (core, then mods), or null when unknown.
static func get_component(id: StringName) -> WeaponComponent:
	_ensure_scanned()
	if _by_id.has(id):
		return _by_id[id]
	for mid: String in _mod:
		for item: WeaponComponent in _mod[mid]:
			if item.id == id:
				return item
	return null


static func has_component(id: StringName) -> bool:
	return get_component(id) != null


## Every known component (core + mod), sorted by display name.
static func all_components() -> Array[WeaponComponent]:
	_ensure_scanned()
	var out: Array[WeaponComponent] = []
	for key: Variant in _by_id:
		out.append(_by_id[key])
	for mid: String in _mod:
		out.append_array(_mod[mid])
	out.sort_custom(func(a: WeaponComponent, b: WeaponComponent) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


## The components of a given `component_class` that fit `family` (empty `family` = no family filter),
## sorted by display name. Backs the editor's per-slot variety picker.
static func by_class(component_class: StringName, family: StringName = &"") -> Array[WeaponComponent]:
	var out: Array[WeaponComponent] = []
	for c: WeaponComponent in all_components():
		if c.component_class != component_class:
			continue
		if family != &"" and not c.fits_family(family):
			continue
		out.append(c)
	return out


# ── Mod registration (ModLoader-driven, mirrors OutfitItemRegistry) ─────────────────────────────────

static func register_mod_component(item: WeaponComponent, mod_id: String) -> void:
	_ensure_scanned()
	if item == null:
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(i: WeaponComponent) -> bool: return i.id != item.id)
	list.append(item)
	_mod[mod_id] = list


static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)
