## WeaponBlueprintRegistry — resolves a weapon id to its WeaponBlueprint. Core blueprints live as .tres
## under BLUEPRINTS_DIR (res://shared/data/weapons/blueprints/); player-forged blueprints are registered
## at RUNTIME by BlacksmithManager (and saved by it). EquipmentData / PlayerAvatar query is_blueprint()
## to route a weapon through WeaponAssembler instead of the one-GLB equip path.
##
## Pure static, lazily-scanned, autoload-free (mirrors OutfitItemRegistry / OutfitRegistry). Three
## layers: core (.tres), runtime (player-forged, save-backed) and mod (ModLoader).
class_name WeaponBlueprintRegistry

const BLUEPRINTS_DIR: String = "res://shared/data/weapons/blueprints/"

static var _scanned: bool = false
static var _by_id: Dictionary = {}      ## core: StringName -> WeaponBlueprint
static var _runtime: Dictionary = {}    ## player-forged: StringName -> WeaponBlueprint
## mod_id(String) -> Array[WeaponBlueprint]
static var _mod: Dictionary = {}


static func _ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_by_id.clear()
	var dir: DirAccess = DirAccess.open(BLUEPRINTS_DIR)
	if dir == null:
		return  # no core blueprints authored yet — normal before the generator runs.
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var res: Resource = load(BLUEPRINTS_DIR + file_name)
			if res is WeaponBlueprint:
				var bp: WeaponBlueprint = res as WeaponBlueprint
				var key: StringName = bp.id if bp.id != &"" else StringName(file_name.get_basename())
				_by_id[key] = bp
			else:
				push_warning("WeaponBlueprintRegistry: '%s' is not a WeaponBlueprint; skipped." % file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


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
