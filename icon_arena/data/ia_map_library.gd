## IAMapLibrary — the Icon Arena arena maps.
##
## Mirrors TDLevelLibrary: get_maps() / get_map_def() hand the menu, world, and editor a typed IAMapDef,
## and an authored icon_arena/data/maps/<id>.tres override wins per id. The built-in default is authored
## in code (self-contained, hand-verifiable without the editor) so the bootstrap runs with NO asset files.
##
## map_def_path() / reload() match the TD library so the Map Editor's Save-to-Core path is identical.
class_name IAMapLibrary
extends RefCounted

## Where the Map Editor writes authored map overrides (loaded over the code defaults).
const DATA_MAPS: String = "res://icon_arena/data/maps/"

const PROVING_GROUND_ID: StringName = &"ia_m1_proving_ground"

## Session cache of the active maps (authored .tres overrides merged over the code defaults).
static var _cache: Array[IAMapDef] = []
static var _loaded: bool = false

## Mod-contributed maps, keyed by mod_id → Array[IAMapDef] (mirrors ShipRegistry/AmmoRegistry) so a
## whole pack's maps can be dropped cleanly by unregister_mod(mod_id).
static var _mod: Dictionary = {}


## Every arena map (authored .tres wins per id), followed by any mod-contributed maps.
static func get_maps() -> Array[IAMapDef]:
	_ensure_loaded()
	var out: Array[IAMapDef] = []
	out.append_array(_cache)
	for mid: String in _mod:
		out.append_array(_mod[mid])
	return out


## One map by id as a FRESH, editable IAMapDef (authored override duplicated so edits don't mutate the
## loader's cached resource), else one built from the code default, else null.
static func get_map_def(map_id: StringName) -> IAMapDef:
	var path: String = map_def_path(map_id)
	if ResourceLoader.exists(path):
		var def: IAMapDef = ResourceLoader.load(path, "IAMapDef") as IAMapDef
		if def != null and preload("res://shared/util/mod_content_validation.gd").errors("arena_map", def).is_empty():
			return def.duplicate(true) as IAMapDef
	if map_id == PROVING_GROUND_ID:
		return _proving_ground()
	for mid: String in _mod:
		for def: IAMapDef in _mod[mid]:
			if def.id == map_id:
				return def.duplicate(true) as IAMapDef
	return null


## The default map (first in the list) — what the menu/world fall back to.
static func default_map() -> IAMapDef:
	var maps: Array[IAMapDef] = get_maps()
	if maps.is_empty():
		return _proving_ground()
	return maps[0]


## res:// path the editor saves a map override to / the loader reads from.
static func map_def_path(map_id: StringName) -> String:
	return DATA_MAPS + String(map_id) + ".tres"


## Drop the cache and re-load (call after the Map Editor saves a .tres so the change goes live).
static func reload() -> void:
	_loaded = false
	_cache = []
	_ensure_loaded()


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_cache = []
	for id: StringName in _default_ids():
		var path: String = map_def_path(id)
		if ResourceLoader.exists(path):
			var def: IAMapDef = ResourceLoader.load(path, "IAMapDef") as IAMapDef
			if def != null and preload("res://shared/util/mod_content_validation.gd").errors("arena_map", def).is_empty():
				_cache.append(def)
				continue
		_cache.append(_build_default(id))


static func _default_ids() -> Array[StringName]:
	return [PROVING_GROUND_ID]


static func _build_default(id: StringName) -> IAMapDef:
	if id == PROVING_GROUND_ID:
		return _proving_ground()
	return _proving_ground()


# ---------------------------------------------------------------------------
# Code-default map
# ---------------------------------------------------------------------------

## A flat 60×60 proving ground with four box-cover blocks, two spawns (player + one dummy region),
## two command posts, and two flags — enough to exercise spawning / cover / mode markers.
static func _proving_ground() -> IAMapDef:
	var m := IAMapDef.new()
	m.id = PROVING_GROUND_ID
	m.display_name = "Proving Ground"
	m.ground_size = Vector2(60.0, 60.0)
	m.ground_color = Color(0.30, 0.34, 0.28)
	m.obstacles = [
		{"pos": Vector3(-10.0, 1.0, -8.0), "size": Vector3(4.0, 2.0, 4.0)},
		{"pos": Vector3(12.0, 1.0, 6.0), "size": Vector3(4.0, 2.0, 4.0)},
		{"pos": Vector3(0.0, 1.5, 14.0), "size": Vector3(8.0, 3.0, 2.0)},
		{"pos": Vector3(0.0, 1.5, -14.0), "size": Vector3(8.0, 3.0, 2.0)},
	]
	m.spawns = [
		Vector3(0.0, 0.0, 22.0),    # player
		Vector3(-6.0, 0.0, -22.0),  # dummy
		Vector3(6.0, 0.0, -22.0),   # dummy
	]
	m.command_posts = [Vector3(-16.0, 0.0, 0.0), Vector3(16.0, 0.0, 0.0)]
	m.flags = [Vector3(0.0, 0.0, 24.0), Vector3(0.0, 0.0, -24.0)]
	m.weapon_pickups = [Vector3(0, 0, 19)]
	m.default_mode = &"deathmatch"
	return m


# ---------------------------------------------------------------------------
# Mod hook (bootstrap stub)
# ---------------------------------------------------------------------------

## Registers (or replaces) a mod-contributed arena map under `mod_id` (ModLoader-driven, mirrors
## ShipRegistry.register_mod_blueprint). A re-register with the same map id within a pack replaces it.
static func register_mod_map(def: IAMapDef, mod_id: String) -> void:
	if not preload("res://shared/util/mod_content_validation.gd").errors("arena_map", def).is_empty(): return
	if def == null or def.id == &"":
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(m: IAMapDef) -> bool: return m.id != def.id)
	list.append(def)
	_mod[mod_id] = list


## Drops every map contributed by `mod_id` (called by ModLoader on disable/unregister).
static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)
