## CharacterRegistry — the single source of truth for every selectable character, merging three
## sources into one ordered roster:
##
##   1. builtin — CharacterRoster's hardcoded seed (the shipped bodies / base rigs).
##   2. core    — CharacterDef .tres files under CORE_DIR (res://shared/data/characters/). These are
##                the developer's own saved characters: ADD-ONLY. The registry exposes register_core()
##                and reload_core() but deliberately has NO delete_core() — core files can only be
##                added or overwritten, never removed from inside the game (see the editor's guard).
##   3. mod     — CharacterDef entries loaded from user://mods/<mod>/characters.json by ModLoader,
##                kept per mod so a mod can be unregistered cleanly. Shareable / exportable.
##
## Pure static data, like CharacterRoster / CosmeticsCatalog — no autoload, no scene deps, so it can
## be read from anywhere (including PlayerCharacter's _ready) with no autoload-ordering hazard. State
## lives in static vars, lazily initialised on first access; ModLoader registers / unregisters mod
## characters as it scans, and the Character Creator re-pulls the roster after each save.
##
## Custom characters are PRESETS over a built-in base rig (base_id), not new meshes: a CharacterDef
## resolves to a roster entry that borrows its base body's GLB + placement, then layers the def's
## cosmetics + loadout. This keeps the whole feature runtime-only (no GLB import step).
class_name CharacterRegistry

## Folder holding the developer's core CharacterDef .tres files (the Save-to-Core target).
const CORE_DIR: String = "res://shared/data/characters/"

static var _initialized: bool = false
## Core CharacterDefs, in scan order.
static var _core: Array[CharacterDef] = []
## mod_id(String) → Array[CharacterDef] for that mod (preserves per-mod grouping for unregister).
static var _mod: Dictionary = {}


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Initialisation
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Loads the core .tres files once. Idempotent — safe to call from any entry point; the first call
## scans, later calls no-op. Mod registration is additive and independent of this.
static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_scan_core()


## (Re)scans CORE_DIR for CharacterDef .tres files, rebuilding the core list. Called once at init and
## again by register_core() after a Save-to-Core so the new file is picked up live.
static func reload_core() -> void:
	_initialized = true
	_scan_core()


static func _scan_core() -> void:
	_core.clear()
	var dir: DirAccess = DirAccess.open(CORE_DIR)
	if dir == null:
		return  # No core characters authored yet — totally normal.
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var path: String = CORE_DIR + file_name
			var res: Resource = load(path)
			if res is CharacterDef:
				var def: CharacterDef = res as CharacterDef
				def.source = &"core"
				def.tres_path = path
				if def.id == &"":
					def.id = StringName(file_name.get_basename())
				_core.append(def)
			else:
				push_warning("CharacterRegistry: '%s' is not a CharacterDef; skipped." % path)
		file_name = dir.get_next()
	dir.list_dir_end()


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Roster queries (consumed via the CharacterRoster facade)
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Every character as a normalised roster entry, in source order (builtin → core → mod), de-duplicated
## by id (the first occurrence wins, so a built-in is never shadowed by a same-id custom entry).
static func all_entries() -> Array[Dictionary]:
	_ensure_init()
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for entry: Dictionary in CharacterRoster.builtin_all():
		var id: StringName = entry.get("id", &"")
		if seen.has(id):
			continue
		seen[id] = true
		out.append(entry)
	for def: CharacterDef in _all_defs():
		if seen.has(def.id):
			continue
		seen[def.id] = true
		out.append(def.to_roster_entry())
	return out


## The player-selectable characters only (the Character Creator's switch list).
static func playable_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in all_entries():
		if bool(entry.get("playable", false)):
			out.append(entry)
	return out


## The developer's Save-to-Core characters as normalised roster entries, in scan order (built-ins and
## mod characters excluded). Backs the Card Editor's Card3D "My Characters" object group, where a card
## maps to one of these to render it as that character.
static func core_entries() -> Array[Dictionary]:
	_ensure_init()
	var out: Array[Dictionary] = []
	for def: CharacterDef in _core:
		out.append(def.to_roster_entry())
	return out


## The normalised entry for `id`, or {} when unknown.
static func get_entry(id: StringName) -> Dictionary:
	for entry: Dictionary in all_entries():
		if entry.get("id", &"") == id:
			return entry
	return {}


static func has(id: StringName) -> bool:
	return not get_entry(id).is_empty()


static func is_playable(id: StringName) -> bool:
	return bool(get_entry(id).get("playable", false))


## The CharacterDef backing `id` (core or mod), or null for a built-in / unknown id. Used by the
## creator (to seed the working def for editing) and by PlayerCharacter (to default a custom
## character's cosmetics to its authored look).
static func get_def(id: StringName) -> CharacterDef:
	_ensure_init()
	for def: CharacterDef in _all_defs():
		if def.id == id:
			return def
	return null


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Core registration (ADD-ONLY — there is intentionally no delete_core())
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Registers (or refreshes) a core CharacterDef after a Save-to-Core write. Re-scans CORE_DIR so the
## on-disk file becomes the live entry; this is the only mutation path for core characters and it can
## only add / overwrite, never remove.
static func register_core(_def: CharacterDef) -> void:
	reload_core()


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Mod registration (ModLoader-driven)
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Registers one mod character (built by from_json). Replaces any prior def with the same id within
## that mod, so re-loading a mod is clean.
static func register_mod_character(def: CharacterDef) -> void:
	_ensure_init()
	var list: Array = _mod.get(def.mod_id, [])
	list = list.filter(func(d: CharacterDef) -> bool: return d.id != def.id)
	list.append(def)
	_mod[def.mod_id] = list


## Drops every character contributed by `mod_id` (called by ModLoader.unregister_mod / disable_mod).
static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)


## Builds a mod CharacterDef from a characters.json entry. The id is prefixed "mod_<mod_id>_" (like
## ModLoader's card ids) to prevent collisions across mods and with built-ins. Returns null when the
## entry is malformed or names an unknown base rig.
static func from_json(data: Dictionary, mod_id: String) -> CharacterDef:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("CharacterRegistry: mod '%s' has a character with no id; skipped." % mod_id)
		return null
	var base_id: StringName = StringName(str(data.get("base_id", "hero")))
	if not CharacterRoster.is_builtin_playable(base_id):
		push_warning("CharacterRegistry: mod '%s' character '%s' has unknown base_id '%s'; skipped." % [mod_id, raw_id, base_id])
		return null

	var def: CharacterDef = CharacterDef.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.description = str(data.get("description", ""))
	def.base_id = base_id
	def.season = Constants.Season.MOD
	def.cosmetics = CosmeticsCatalog.normalize(data.get("cosmetics", {}))
	def.loadout = _loadout_from_json(data.get("loadout", {}))
	def.source = &"mod"
	def.mod_id = mod_id
	return def


## Reverses CharacterDef.to_json's loadout encoding: string slot keys → int-keyed { slot: item_id }.
static func _loadout_from_json(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if raw is Dictionary:
		for key: Variant in raw:
			out[int(str(key))] = str(raw[key])
	return out


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Helpers
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Core defs followed by every mod's defs (flattened), in a stable order.
static func _all_defs() -> Array[CharacterDef]:
	var out: Array[CharacterDef] = []
	out.append_array(_core)
	var mod_ids: Array = _mod.keys()
	mod_ids.sort()
	for mid: String in mod_ids:
		for def: CharacterDef in _mod[mid]:
			out.append(def)
	return out
