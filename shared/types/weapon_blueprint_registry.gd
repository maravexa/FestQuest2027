## WeaponBlueprintRegistry — resolves a weapon id to its WeaponBlueprint. Core blueprints live as .tres
## under BLUEPRINTS_DIR (res://shared/data/weapons/blueprints/); player-forged blueprints are registered
## at RUNTIME by BlacksmithManager (and saved by it). EquipmentData / PlayerAvatar query is_blueprint()
## to route a weapon through WeaponAssembler instead of the one-GLB equip path.
##
## Pure static, lazily-scanned, autoload-free (mirrors OutfitItemRegistry / OutfitRegistry). Three
## layers: core (.tres), runtime (player-forged, save-backed) and mod (ModLoader).
class_name WeaponBlueprintRegistry

const BLUEPRINTS_DIR: String = "res://shared/data/weapons/blueprints/"
## Injected into the PCK at export time by addons/weapon_manifest (shared with the other weapon registries).
const MANIFEST_PATH: String = "res://shared/data/weapons/weapon_manifest.json"
const MANIFEST_SECTION: String = "blueprints"

static var _scanned: bool = false
static var _by_id: Dictionary = {}      ## core: StringName -> WeaponBlueprint
static var _runtime: Dictionary = {}    ## player-forged: StringName -> WeaponBlueprint
## mod_id(String) -> Array[WeaponBlueprint]
static var _mod: Dictionary = {}
## Per-INSTANCE ranged weapons (ranged spec decision #1): instance_id(StringName) -> blueprint_id(StringName).
## A ranged weapon equips/stacks by a unique instance id (minted by BlacksmithManager) so two identical guns
## carry independent loaded ammo; the instance id ALIASES its blueprint (the TYPE: model/stats/name) here, so
## get_blueprint resolves it everywhere a weapon id is used. Rebuilt from save by RangedStateStore.
static var _instances: Dictionary = {}


static func _ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_by_id.clear()
	# Editor: live directory scan. Exported build: the dir scan returns *.tres.remap stubs and matches
	# nothing, so load from the manifest injected at export by addons/weapon_manifest.
	if OS.has_feature("editor"):
		_scan_dir()
	else:
		_load_from_manifest()


static func _scan_dir() -> void:
	var dir: DirAccess = DirAccess.open(BLUEPRINTS_DIR)
	if dir == null:
		return  # no core blueprints authored yet — normal before the generator runs.
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			_register(load(BLUEPRINTS_DIR + file_name), BLUEPRINTS_DIR + file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


## Export path: load core blueprints by explicit res:// path from the injected manifest (runtime-forged
## and mod blueprints are registered separately and are unaffected).
static func _load_from_manifest() -> void:
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("WeaponBlueprintRegistry: manifest missing at %s — exported build will have no core blueprints." % MANIFEST_PATH)
		return
	var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	var data: Variant = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY or not data.has(MANIFEST_SECTION):
		push_warning("WeaponBlueprintRegistry: manifest malformed at %s" % MANIFEST_PATH)
		return
	for p: Variant in data[MANIFEST_SECTION]:
		_register(ResourceLoader.load(str(p)), str(p))


## Shared registration for both the editor scan and the manifest loader.
static func _register(res: Resource, src: String) -> void:
	if res is WeaponBlueprint:
		var bp: WeaponBlueprint = res as WeaponBlueprint
		var key: StringName = bp.id if bp.id != &"" else StringName(src.get_file().get_basename())
		_by_id[key] = bp
	else:
		push_warning("WeaponBlueprintRegistry: '%s' is not a WeaponBlueprint; skipped." % src)


## Forces a re-scan of the core dir (after authoring a new blueprint at dev time).
static func reload() -> void:
	_scanned = false
	_ensure_scanned()


## The blueprint for `id` (core, then runtime-forged, then mods), or null when unknown.
static func get_blueprint(id: StringName) -> WeaponBlueprint:
	_ensure_scanned()
	if _by_id.has(id):
		return _by_id[id]
	if _runtime.has(id):
		return _runtime[id]
	for mid: String in _mod:
		for bp: WeaponBlueprint in _mod[mid]:
			if bp.id == id:
				return bp
	# Per-instance ranged weapons: an instance id resolves to its blueprint (the TYPE). A blueprint id is
	# never itself an instance id, so this recurses at most once.
	if _instances.has(id):
		return get_blueprint(_instances[id])
	return null


## True when `id` names a weapon blueprint — the gate EquipmentData / PlayerAvatar use to route a
## weapon through WeaponAssembler.
static func is_blueprint(id) -> bool:
	return get_blueprint(StringName(id)) != null


## Every known blueprint (core + runtime + mod), sorted by display name.
static func all_blueprints() -> Array[WeaponBlueprint]:
	_ensure_scanned()
	var out: Array[WeaponBlueprint] = []
	for key: Variant in _by_id:
		out.append(_by_id[key])
	for key: Variant in _runtime:
		out.append(_runtime[key])
	for mid: String in _mod:
		out.append_array(_mod[mid])
	out.sort_custom(func(a: WeaponBlueprint, b: WeaponBlueprint) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


# ── Runtime (player-forged) registration — owned + persisted by BlacksmithManager ──────────────────

## Registers a player-forged blueprint so it equips + renders like a core one. Idempotent on id.
static func register_runtime(bp: WeaponBlueprint) -> void:
	if bp == null or bp.id == &"":
		return
	_runtime[bp.id] = bp


static func unregister_runtime(id: StringName) -> void:
	_runtime.erase(id)


# ── Per-instance ranged weapons (instance id → blueprint alias; loaded state owned by RangedStateStore) ─

## Registers a per-instance ranged weapon: `instance_id` resolves to `blueprint_id`'s blueprint everywhere
## a weapon id is used (equip / inventory / assembler / stats). Idempotent. RangedStateStore mints these on
## forge and re-registers them from save.
static func register_instance(instance_id: StringName, blueprint_id: StringName) -> void:
	if instance_id == &"" or blueprint_id == &"":
		return
	_instances[instance_id] = blueprint_id


static func unregister_instance(instance_id: StringName) -> void:
	_instances.erase(instance_id)


## True when `id` is a per-instance ranged weapon id (not a plain blueprint/type id).
static func is_instance(id: StringName) -> bool:
	return _instances.has(id)


## The blueprint (type) id a ranged instance aliases, or &"" when `id` isn't an instance.
static func blueprint_id_for_instance(id: StringName) -> StringName:
	return StringName(str(_instances.get(id, &"")))


# ── Mod registration (ModLoader-driven, mirrors OutfitItemRegistry) ─────────────────────────────────

static func register_mod_blueprint(bp: WeaponBlueprint, mod_id: String) -> void:
	_ensure_scanned()
	if bp == null:
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(b: WeaponBlueprint) -> bool: return b.id != bp.id)
	list.append(bp)
	_mod[mod_id] = list


static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)
