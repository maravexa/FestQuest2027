## ShipRegistry — resolves ship hull / part / blueprint ids to their resources. Core resources live as
## .tres under res://shared/data/ships/{hulls,parts,blueprints}/, keyed by `id`. The Ship Builder editor
## populates its archetype list + per-socket pickers from here, and ShipAssembler / Boat resolve a
## blueprint's hull + parts through here.
##
## Pure static, lazily-scanned, autoload-free (mirrors WeaponComponentRegistry + WeaponBlueprintRegistry,
## merged into one registry since the three ship resource kinds share a content root). Three layers for
## blueprints: core (.tres), runtime (player-built, save-backed — deferred to the unlock phase) and mod.
class_name ShipRegistry

const HULLS_DIR: String = "res://shared/data/ships/hulls/"
const PARTS_DIR: String = "res://shared/data/ships/parts/"
const BLUEPRINTS_DIR: String = "res://shared/data/ships/blueprints/"

static var _scanned: bool = false
static var _hulls: Dictionary = {}        ## StringName -> ShipHull
static var _parts: Dictionary = {}        ## StringName -> ShipPart
static var _blueprints: Dictionary = {}   ## core: StringName -> ShipBlueprint
static var _runtime: Dictionary = {}      ## player-built: StringName -> ShipBlueprint
## mod_id(String) -> Array[ShipBlueprint]
static var _mod: Dictionary = {}


static func _ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_hulls.clear()
	_parts.clear()
	_blueprints.clear()
	_scan_dir(HULLS_DIR, _hulls, "ShipHull")
	_scan_dir(PARTS_DIR, _parts, "ShipPart")
	_scan_dir(BLUEPRINTS_DIR, _blueprints, "ShipBlueprint")


## Loads every .tres under `dir` into `target` keyed by its `id` (falling back to the file stem). `kind`
## is only used for the type-mismatch warning. A missing dir is normal before content is authored.
static func _scan_dir(dir_path: String, target: Dictionary, kind: String) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var res: Resource = load(dir_path + file_name)
			if res != null and res.get("id") != null:
				var rid: StringName = StringName(res.get("id"))
				if rid == &"":
					rid = StringName(file_name.get_basename())
				target[rid] = res
			else:
				push_warning("ShipRegistry: '%s' is not a %s; skipped." % [file_name, kind])
		file_name = dir.get_next()
	dir.list_dir_end()


## Forces a re-scan (after authoring / saving a resource at dev time).
static func reload() -> void:
	_scanned = false
	_ensure_scanned()


# ── Hulls ──────────────────────────────────────────────────────────────────────────────────────────

static func get_hull(id: StringName) -> ShipHull:
	_ensure_scanned()
	return _hulls.get(id, null)


## Every hull archetype, sorted by length (sloop smallest → galleon largest) — the editor's archetype list.
static func all_hulls() -> Array[ShipHull]:
	_ensure_scanned()
	var out: Array[ShipHull] = []
	for k: Variant in _hulls:
		out.append(_hulls[k])
	out.sort_custom(func(a: ShipHull, b: ShipHull) -> bool: return a.hull_length < b.hull_length)
	return out


# ── Parts ──────────────────────────────────────────────────────────────────────────────────────────

static func get_part(id: StringName) -> ShipPart:
	_ensure_scanned()
	return _parts.get(id, null)


## The parts whose part_class fills a socket of `socket_class`, sorted by display name — backs the editor's
## per-socket variety picker.
static func parts_for_class(socket_class: String) -> Array[ShipPart]:
	_ensure_scanned()
	var out: Array[ShipPart] = []
	for k: Variant in _parts:
		var p: ShipPart = _parts[k]
		if p.fits_socket(socket_class):
			out.append(p)
	out.sort_custom(func(a: ShipPart, b: ShipPart) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


# ── Blueprints ─────────────────────────────────────────────────────────────────────────────────────

## The blueprint for `id` (core, then runtime-built, then mods), or null when unknown.
static func get_blueprint(id: StringName) -> ShipBlueprint:
	_ensure_scanned()
	if _blueprints.has(id):
		return _blueprints[id]
	if _runtime.has(id):
		return _runtime[id]
	for mid: String in _mod:
		for bp: ShipBlueprint in _mod[mid]:
			if bp.id == id:
				return bp
	return null


## Every known blueprint (core + runtime + mod), sorted by display name.
static func all_blueprints() -> Array[ShipBlueprint]:
	_ensure_scanned()
	var out: Array[ShipBlueprint] = []
	for k: Variant in _blueprints:
		out.append(_blueprints[k])
	for k: Variant in _runtime:
		out.append(_runtime[k])
	for mid: String in _mod:
		out.append_array(_mod[mid])
	out.sort_custom(func(a: ShipBlueprint, b: ShipBlueprint) -> bool:
		return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


# ── Runtime (player-built) registration — owned + persisted by a future ShipyardManager ─────────────

static func register_runtime(bp: ShipBlueprint) -> void:
	if bp == null or bp.id == &"":
		return
	_runtime[bp.id] = bp


static func unregister_runtime(id: StringName) -> void:
	_runtime.erase(id)


# ── Mod registration (ModLoader-driven, mirrors WeaponBlueprintRegistry) ────────────────────────────

static func register_mod_blueprint(bp: ShipBlueprint, mod_id: String) -> void:
	_ensure_scanned()
	if bp == null:
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(b: ShipBlueprint) -> bool: return b.id != bp.id)
	list.append(bp)
	_mod[mod_id] = list


static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)
