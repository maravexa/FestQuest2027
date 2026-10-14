## IBStageLibrary — the Icon Brawl stage catalogue.
##
## Mirrors EILibrary / TDLevelLibrary's "code default + saved .tres" pattern: it always offers at least
## one code-built stage (so the bootstrap runs with no authored assets), then layers any .tres stages
## found under icon_brawl/data/stages/ (written by the IBStageEditor's Save-to-Core) on top. Mod stages
## can be registered at runtime via register_mod_stage(def, mod_id) and dropped via unregister_mod(mod_id).
##
## Static-only (no autoload): callers use IBStageLibrary.stages() / get_stage(id) / stage_def_path(id).
class_name IBStageLibrary
extends RefCounted

## Directory the stage editor writes saved .tres stages into (and this library scans on reload).
const STAGE_DIR: String = "res://icon_brawl/data/stages/"

## Session cache of the resolved stage list (code default + saved .tres + registered mods). Rebuilt by
## reload(); built lazily on first access.
static var _cache: Array[IBStageDef] = []
static var _built: bool = false
## Runtime-registered mod stages (kept across a reload so a mod's stage isn't dropped when the on-disk
## set is rescanned). Keyed by mod_id → Array[IBStageDef] (mirrors ShipRegistry/AmmoRegistry) so a whole
## pack's stages can be dropped cleanly by unregister_mod(mod_id).
static var _mod: Dictionary = {}


## Every available stage (code default first, then saved .tres, then registered mods). Never empty.
static func stages() -> Array[IBStageDef]:
	if not _built:
		reload()
	return _cache


## The stage with `id`, or the first stage (the default) when not found. Never null once stages() is
## non-empty (it always is — the code default is unconditional).
static func get_stage(id: StringName) -> IBStageDef:
	for s: IBStageDef in stages():
		if s != null and s.id == id:
			return s
	var all: Array[IBStageDef] = stages()
	return all[0] if not all.is_empty() else null


## The on-disk path the editor saves stage `id` to (and reload() scans for).
static func stage_def_path(id: StringName) -> String:
	return STAGE_DIR + String(id) + ".tres"


## Register (or replace) a mod-supplied stage in memory under `mod_id` (ModLoader-driven, mirrors
## ShipRegistry.register_mod_blueprint). Does not persist to disk (that is the editor's Save-to-Core job)
## — it just makes the stage selectable this session. Ignored for a null def or an empty id.
static func register_mod_stage(def: IBStageDef, mod_id: String) -> void:
	if not preload("res://shared/util/mod_content_validation.gd").errors("brawl_stage", def).is_empty(): return
	if def == null or def.id == &"":
		return
	var list: Array = _mod.get(mod_id, [])
	list = list.filter(func(s: IBStageDef) -> bool: return s.id != def.id)
	list.append(def)
	_mod[mod_id] = list
	# Fold it into the live cache immediately (replacing a same-id entry) so it shows up without a reload.
	if not _built:
		reload()
		return
	_merge_stage(def)


## Drops every stage contributed by `mod_id` and rebuilds the cache so the folded copies are removed too
## (called by ModLoader on disable/unregister).
static func unregister_mod(mod_id: String) -> void:
	if not _mod.has(mod_id):
		return
	_mod.erase(mod_id)
	if _built:
		reload()


## Rebuild the stage list from the code default + every .tres under STAGE_DIR + the registered mods.
## A saved .tres with the same id as the code default REPLACES it (so an author can re-tune the default).
static func reload() -> void:
	_built = true
	_cache = []
	_cache.append(_build_default_stage())
	_scan_disk_stages()
	for mid: String in _mod:
		for def: IBStageDef in _mod[mid]:
			_merge_stage(def)


## Scan STAGE_DIR for saved stage resources, merging each (by id) over the code default.
static func _scan_disk_stages() -> void:
	# ResourceLibrary rather than a bare .tres filter: exported builds list these as
	# `<name>.tres.remap`, so the filter matched nothing and no authored stage ever loaded.
	for path: String in ResourceLibrary.list_resource_paths(STAGE_DIR):
		var res: Resource = ResourceLoader.load(path)
		if res is IBStageDef and preload("res://shared/util/mod_content_validation.gd").errors("brawl_stage", res).is_empty():
			_merge_stage(res)


## Add `def` to the cache, replacing any existing entry with the same id (so disk/mod overrides default).
static func _merge_stage(def: IBStageDef) -> void:
	if def == null or def.id == &"":
		return
	for i: int in _cache.size():
		if _cache[i] != null and _cache[i].id == def.id:
			_cache[i] = def
			return
	_cache.append(def)


## The always-present 3-platform "Skybridge": a wide main floor + two smaller side platforms + a top
## respawn platform, with generous blast bounds. Built in code so Phase 3 runs with no authored .tres.
static func _build_default_stage() -> IBStageDef:
	var s := IBStageDef.new()
	s.id = &"ib_skybridge"
	s.display_name = "Skybridge"
	# (center_x, center_y, half_width, half_height). The main floor sits at y=0; two side ledges above it.
	s.platforms = [
		Vector4(0.0, 0.0, 9.0, 0.5),     # main floor (solid)
		Vector4(-6.5, 4.0, 2.6, 0.35),   # left ledge (pass-through)
		Vector4(6.5, 4.0, 2.6, 0.35),    # right ledge (pass-through)
		Vector4(0.0, 11.5, 3.0, 0.4),    # top respawn platform (solid)
	]
	s.pass_through = [false, true, true, false]
	s.blast_min = Vector2(-26.0, -16.0)
	s.blast_max = Vector2(26.0, 20.0)
	s.respawn_center = Vector2(0.0, 13.0)
	return s
