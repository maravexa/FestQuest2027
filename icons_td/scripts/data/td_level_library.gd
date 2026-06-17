## TDLevelLibrary — the IconsTD campaign levels.
##
## The runtime representation is TDMapDef: get_levels() / get_level() hand the engine, menus, and
## editor a typed TDMapDef, and an authored icons_td/data/maps/<id>.tres override wins per id — so a
## modder authors one typed resource and there is no parallel level Dictionary to keep in sync.
##
## The built-in defaults are still authored here as plain Dictionaries (self-contained, easy to
## hand-verify without the editor) and converted to TDMapDef once at load via _level_to_def. Each
## level references enemy *rarity tiers*, not specific card_ids — TDEngine resolves the actual S25
## creature CardDefinitions from CardDatabase at runtime, so the wave tables never drift against
## card-file renames.
##
## Code-default level dictionary schema (mirrors the TDMapDef fields):
##   id            : StringName   — stable level id (save key)
##   display_name  : String
##   tier          : Constants.Rarity — bounty-poster colour + campaign gating order
##   cols, rows    : int          — grid dimensions
##   path          : Array[Vector2i] — ordered cells the creep walks (entry → exit)
##   base_hp       : int          — lives; reaches-end leaks subtract from this
##   start_essence : int          — placement currency the player starts with (10 = one tower; all
##                                  Icons cost Constants.TD_TOWER_COST, so the opener is one tower)
##   waves         : Array[Dictionary]
##
## Wave dictionary schema:
##   rarity   : Constants.Rarity — creature rarity to draw from the S25 pool
##   count    : int             — number of creeps in the wave
##   hp_mult  : float           — HP scalar applied on spawn
##   interval : float           — seconds between spawns
##   boss     : bool (optional) — draw an ICON instead of a MINION, single tough creep
##   reward   : int (optional)  — essence granted when the wave is fully cleared
class_name TDLevelLibrary
extends RefCounted

## Where the Map Editor writes authored map overrides (loaded over the code defaults below).
const DATA_MAPS: String = "res://icons_td/data/maps/"

# Session cache: the active levels as TDMapDefs (authored .tres overrides merged over the code
# defaults). TDMapDef is the single runtime representation — the engine, menus, and editor all
# consume it, so there is no parallel level Dictionary to keep in sync.
static var _cache: Array[TDMapDef] = []
static var _loaded: bool = false

## Returns every campaign level (as TDMapDef) in display/gating order (authored .tres wins per id),
## followed by any mod-contributed levels (ModLoader, from res://mods/ + user://mods/).
static func get_levels() -> Array[TDMapDef]:
	_ensure_loaded()
	var out: Array[TDMapDef] = []
	out.append_array(_cache)
	out.append_array(_mod_levels)
	return out

## Returns one level by id as a TDMapDef, or null if unknown.
static func get_level(level_id: StringName) -> TDMapDef:
	for lvl: TDMapDef in get_levels():
		if lvl.id == level_id:
			return lvl
	return null

## The code-defined default levels (the bootstrap source of truth; a icons_td/data/maps/<id>.tres
## overrides one of these — see _ensure_loaded).
static func _default_levels() -> Array[Dictionary]:
	return [
		_level_one(),
		_level_two(),
		_level_three(),
		_level_four(),
		_level_five(),
	]

## Build the level cache: for each default level, prefer an authored TDMapDef .tres when present,
## else convert the code-default Dictionary into a TDMapDef once.
static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_cache = []
	for d: Dictionary in _default_levels():
		var path: String = map_def_path(d["id"])
		if ResourceLoader.exists(path):
			var def: TDMapDef = ResourceLoader.load(path, "TDMapDef") as TDMapDef
			if def != null:
				_cache.append(def)
				continue
		_cache.append(_level_to_def(d))

## Drop the cache and re-load (call after the Map Editor saves a .tres so changes go live).
## Mod-contributed levels are kept (they live in their own list, owned by ModLoader).
static func reload() -> void:
	_loaded = false
	_cache = []
	_ensure_loaded()

# ---------------------------------------------------------------------------
# Mod-contributed levels (ModLoader-driven; res://mods/ + user://mods/)
# ---------------------------------------------------------------------------
# A mod ships td_levels.json; ModLoader converts each entry to a TDMapDef (id prefixed
# "mod_<mod_id>_") and registers it here. These append after the campaign levels and are dropped as a
# group when their mod is disabled/unregistered. The provenance map lets browsers group by mod pack.

static var _mod_levels: Array[TDMapDef] = []
static var _mod_owner: Dictionary = {}  # level_id(StringName) -> mod_id(String)

## Registers (or refreshes) one mod-contributed level. Re-loading a mod replaces its prior entry.
static func register_mod_level(def: TDMapDef, mod_id: String) -> void:
	if def == null:
		return
	_mod_levels = _mod_levels.filter(func(l: TDMapDef) -> bool: return l.id != def.id)
	_mod_levels.append(def)
	_mod_owner[def.id] = mod_id

## Drops every level contributed by `mod_id` (ModLoader.disable_mod / unregister_mod).
static func unregister_mod(mod_id: String) -> void:
	var kept: Array[TDMapDef] = []
	for lvl: TDMapDef in _mod_levels:
		if String(_mod_owner.get(lvl.id, "")) == mod_id:
			_mod_owner.erase(lvl.id)
		else:
			kept.append(lvl)
	_mod_levels = kept

## The mod that contributed `level_id`, or "" for a built-in / authored level.
static func mod_id_for(level_id: StringName) -> String:
	return String(_mod_owner.get(level_id, ""))

## res:// path the editor saves a map override to / the loader reads from.
static func map_def_path(level_id: StringName) -> String:
	return DATA_MAPS + String(level_id) + ".tres"

## A fresh, editable TDMapDef for a level id: the authored override (duplicated so edits don't mutate
## the loader's cached resource) when present, else one built from the code-default Dictionary.
static func get_map_def(level_id: StringName) -> TDMapDef:
	var path: String = map_def_path(level_id)
	if ResourceLoader.exists(path):
		var def: TDMapDef = ResourceLoader.load(path, "TDMapDef") as TDMapDef
		if def != null:
			return def.duplicate(true) as TDMapDef
	for d: Dictionary in _default_levels():
		if d["id"] == level_id:
			return _level_to_def(d)
	return null


## The runtime level Dictionary → a TDMapDef (for seeding the editor from a code default).
static func _level_to_def(d: Dictionary) -> TDMapDef:
	var def := TDMapDef.new()
	def.id = d["id"]
	def.display_name = String(d.get("display_name", ""))
	def.tier = int(d.get("tier", 0))
	def.cols = int(d.get("cols", 14))
	def.rows = int(d.get("rows", 9))
	def.path.assign(d.get("path", []))
	def.base_hp = int(d.get("base_hp", 20))
	def.start_essence = int(d.get("start_essence", 10))
	var w: Array[Dictionary] = []
	w.assign((d.get("waves", []) as Array).duplicate(true))
	def.waves = w
	def.cell_colors = (d.get("cell_colors", {}) as Dictionary).duplicate(true)
	def.cell_textures = (d.get("cell_textures", {}) as Dictionary).duplicate(true)
	def.path_color = d.get("path_color", Color(0, 0, 0, 0))
	def.tower_color = d.get("tower_color", Color(0, 0, 0, 0))
	return def

# ---------------------------------------------------------------------------
# Path helpers
# ---------------------------------------------------------------------------

## Builds a serpentine path that snakes across full rows, joined by vertical connector
## segments at the turn columns so the lane is fully contiguous (every consecutive pair of
## path cells is grid-adjacent). Without the connectors the lane jumped straight from the end
## of one row to the start of the next, leaving the cells in between buildable — so creeps
## (which move in straight lines between consecutive path points) cut across tower squares.
static func _serpentine(cols: int, lane_rows: Array[int]) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var left_to_right: bool = true
	for i: int in range(lane_rows.size()):
		var r: int = lane_rows[i]
		if left_to_right:
			for c: int in range(cols):
				path.append(Vector2i(c, r))
		else:
			for c: int in range(cols - 1, -1, -1):
				path.append(Vector2i(c, r))
		# Drop a vertical connector down the turn column to the next lane row, filling every
		# intermediate cell so the path stays unbroken. (No-op when lanes are adjacent.)
		if i < lane_rows.size() - 1:
			var turn_col: int = (cols - 1) if left_to_right else 0
			var next_r: int = lane_rows[i + 1]
			for rr: int in range(r + 1, next_r):
				path.append(Vector2i(turn_col, rr))
		left_to_right = not left_to_right
	return path

# ---------------------------------------------------------------------------
# Levels
# ---------------------------------------------------------------------------

static func _level_one() -> Dictionary:
	return {
		"id": &"td_l1_harbor_approach",
		"display_name": "Harbor Approach",
		"tier": Constants.Rarity.COMMON,
		"cols": 14,
		"rows": 9,
		"path": _serpentine(14, [1, 4, 7]),
		"base_hp": 20,
		"start_essence": 10,
		"waves": [
			{"rarity": Constants.Rarity.COMMON, "count": 6, "hp_mult": 0.9, "interval": 1.1, "reward": 3},
			{"rarity": Constants.Rarity.COMMON, "count": 8, "hp_mult": 1.0, "interval": 1.0, "reward": 3},
			{"rarity": Constants.Rarity.COMMON, "count": 10, "hp_mult": 1.15, "interval": 0.9, "reward": 4},
			{"rarity": Constants.Rarity.ODD, "count": 1, "hp_mult": 2.5, "interval": 1.0, "boss": true, "reward": 6},
		],
	}

static func _level_two() -> Dictionary:
	return {
		"id": &"td_l2_market_row",
		"display_name": "Market Row",
		"tier": Constants.Rarity.ODD,
		"cols": 14,
		"rows": 9,
		"path": _serpentine(14, [1, 3, 5, 7]),
		"base_hp": 20,
		"start_essence": 10,
		"waves": [
			{"rarity": Constants.Rarity.COMMON, "count": 8, "hp_mult": 1.1, "interval": 0.95, "reward": 3},
			{"rarity": Constants.Rarity.ODD, "count": 8, "hp_mult": 1.0, "interval": 0.9, "reward": 4},
			{"rarity": Constants.Rarity.ODD, "count": 12, "hp_mult": 1.15, "interval": 0.8, "reward": 4},
			{"rarity": Constants.Rarity.RARE, "count": 1, "hp_mult": 3.0, "interval": 1.0, "boss": true, "reward": 8},
		],
	}

static func _level_three() -> Dictionary:
	return {
		"id": &"td_l3_guild_gate",
		"display_name": "Guild Gate",
		"tier": Constants.Rarity.RARE,
		"cols": 16,
		"rows": 9,
		"path": _serpentine(16, [1, 3, 5, 7]),
		"base_hp": 18,
		"start_essence": 10,
		"waves": [
			{"rarity": Constants.Rarity.ODD, "count": 10, "hp_mult": 1.1, "interval": 0.85, "reward": 4},
			{"rarity": Constants.Rarity.RARE, "count": 8, "hp_mult": 1.0, "interval": 0.8, "reward": 5},
			{"rarity": Constants.Rarity.RARE, "count": 12, "hp_mult": 1.2, "interval": 0.75, "reward": 5},
			{"rarity": Constants.Rarity.RARE, "count": 1, "hp_mult": 3.5, "interval": 1.0, "boss": true, "reward": 10},
		],
	}

static func _level_four() -> Dictionary:
	return {
		"id": &"td_l4_inner_keep",
		"display_name": "Inner Keep",
		"tier": Constants.Rarity.EXOTIC,
		"cols": 16,
		"rows": 11,
		"path": _serpentine(16, [1, 3, 5, 7, 9]),
		"base_hp": 16,
		"start_essence": 10,
		"waves": [
			{"rarity": Constants.Rarity.RARE, "count": 12, "hp_mult": 1.15, "interval": 0.8, "reward": 5},
			{"rarity": Constants.Rarity.RARE, "count": 14, "hp_mult": 1.3, "interval": 0.7, "reward": 5},
			{"rarity": Constants.Rarity.EXOTIC, "count": 10, "hp_mult": 1.2, "interval": 0.7, "reward": 6},
			{"rarity": Constants.Rarity.EXOTIC, "count": 2, "hp_mult": 4.0, "interval": 1.5, "boss": true, "reward": 14},
		],
	}

static func _level_five() -> Dictionary:
	return {
		"id": &"td_l5_throne_siege",
		"display_name": "Throne Siege",
		"tier": Constants.Rarity.EXOTIC,
		"cols": 18,
		"rows": 11,
		"path": _serpentine(18, [1, 3, 5, 7, 9]),
		"base_hp": 15,
		"start_essence": 10,
		"waves": [
			{"rarity": Constants.Rarity.RARE, "count": 14, "hp_mult": 1.3, "interval": 0.7, "reward": 5},
			{"rarity": Constants.Rarity.EXOTIC, "count": 12, "hp_mult": 1.3, "interval": 0.65, "reward": 6},
			{"rarity": Constants.Rarity.EXOTIC, "count": 16, "hp_mult": 1.5, "interval": 0.6, "reward": 7},
			{"rarity": Constants.Rarity.EXOTIC, "count": 3, "hp_mult": 4.5, "interval": 1.5, "boss": true, "reward": 20},
		],
	}
