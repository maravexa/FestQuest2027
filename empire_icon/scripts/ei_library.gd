## EILibrary — code-defined configuration for Empire Icon: the four RTS resources, building
## definitions, civilization-tier progression, population/unit tuning, and skirmish maps.
##
## Self-contained bootstrap data (matches td_level_library.gd's "code now, .tres later" approach).
## All gameplay tuning lives here so balancing is one-file.
class_name EILibrary
extends RefCounted

# ---------------------------------------------------------------------------
# Editable data layer (.tres overrides with code-defined fallback)
# ---------------------------------------------------------------------------
# Buildings / ships / faction identity are code-defined here (the bootstrap source of truth) but can
# be promoted to authored .tres by the Empire Icon Faction Editor: building_defs()/ship_defs()/
# faction_def() load an override from empire_icon/data/<kind>/ when present, else use the code default,
# and cache the result so editor edits are live and building_def(id) returns the same instance. After a
# Save-to-Core the editor calls reload() to refresh the caches. Missing files (e.g. empire_icon/ data
# stripped) fall back to the code defaults, so the "delete empire_icon/ and the rest still works"
# invariant holds.

const DATA_BUILDINGS: String = "res://empire_icon/data/buildings/"
const DATA_SHIPS: String = "res://empire_icon/data/ships/"
const DATA_FACTIONS: String = "res://empire_icon/data/factions/"
## Directory holding editor-imported 2D building/ship profile images.
const DATA_THUMBS: String = "res://empire_icon/assets/thumbs/"

## The six Season-25 playable guilds (the only factions Empire Icon uses).
const S25_GUILDS: Array[int] = [
	Constants.GuildFaction.IMPERIAL_LEGION,
	Constants.GuildFaction.MAGES_GUILD,
	Constants.GuildFaction.TRASHFIGHTERS,
	Constants.GuildFaction.BARDS_COLLEGE,
	Constants.GuildFaction.GOURMET_GUILD,
	Constants.GuildFaction.SHADOW_LEGION,
]

## Sentinel faction id for the shared, editable DEFAULT research-tree template (EIResearchTemplate).
## NOT a playable guild — it exists so the generic template tree shows as its own entry in the editors'
## faction dropdown, seeds newly-created factions, and is the runtime fallback any faction with no
## authored research inherits. Persisted (when edited) as data/factions/template.tres.
const TEMPLATE_FACTION: int = 1000
## Editor-created custom faction ids start here, above the template sentinel (and the guild enum).
const FIRST_CUSTOM_FACTION: int = 1001

# Session caches (static — refreshed via reload() after a Save-to-Core).
static var _buildings_cache: Array[EIBuildingDef] = []
static var _ships_cache: Array[EIShipDef] = []
static var _faction_cache: Dictionary = {}  # faction int -> EIFactionDef
static var _data_loaded: bool = false

## Load the building/ship/faction overrides into the caches once (idempotent).
static func _ensure_loaded() -> void:
	if _data_loaded:
		return
	_data_loaded = true
	_buildings_cache = _load_building_defs()
	_ships_cache = _load_ship_defs()
	_faction_cache = _load_faction_defs()

## Drop the caches and re-load (call after the Faction Editor saves a .tres so changes go live).
## Mod-contributed defs are kept (they live in their own lists, owned by ModLoader).
static func reload() -> void:
	_data_loaded = false
	_buildings_cache = []
	_ships_cache = []
	_faction_cache = {}
	_ensure_loaded()

# ---------------------------------------------------------------------------
# Mod-contributed defs (ModLoader-driven; res://mods/ + user://mods/)
# ---------------------------------------------------------------------------
# A mod ships ei_buildings.json / ei_ships.json / ei_factions.json; ModLoader converts each entry to
# the matching Resource and registers it here. New buildings/ships append after the code defaults;
# a faction entry overrides one of the six guilds' identity. All are dropped as a group when the mod
# is disabled. Provenance maps let browsers/editors group by mod pack.

static var _mod_buildings: Array[EIBuildingDef] = []
static var _mod_ships: Array[EIShipDef] = []
static var _mod_factions: Dictionary = {}        # faction int -> EIFactionDef
static var _mod_building_owner: Dictionary = {}  # building id(StringName) -> mod_id(String)
static var _mod_ship_owner: Dictionary = {}       # ship id(StringName) -> mod_id(String)
static var _mod_faction_owner: Dictionary = {}    # faction int -> mod_id(String)

static func register_mod_building(def: EIBuildingDef, mod_id: String) -> void:
	if not preload("res://shared/util/mod_content_validation.gd").errors("ei_building", def).is_empty(): return
	if def == null:
		return
	_mod_buildings = _mod_buildings.filter(func(b: EIBuildingDef) -> bool: return b.id != def.id)
	_mod_buildings.append(def)
	_mod_building_owner[def.id] = mod_id

static func register_mod_ship(def: EIShipDef, mod_id: String) -> void:
	if not preload("res://shared/util/mod_content_validation.gd").errors("ei_ship", def).is_empty(): return
	if def == null:
		return
	_mod_ships = _mod_ships.filter(func(s: EIShipDef) -> bool: return s.id != def.id)
	_mod_ships.append(def)
	_mod_ship_owner[def.id] = mod_id

static func register_mod_faction(def: EIFactionDef, mod_id: String) -> void:
	if def == null:
		return
	_mod_factions[def.faction] = def
	_mod_faction_owner[def.faction] = mod_id

## Drops every def contributed by `mod_id` (ModLoader.set_mod_enabled / unregister_mod).
static func unregister_mod(mod_id: String) -> void:
	var kept_b: Array[EIBuildingDef] = []
	for b: EIBuildingDef in _mod_buildings:
		if String(_mod_building_owner.get(b.id, "")) == mod_id:
			_mod_building_owner.erase(b.id)
		else:
			kept_b.append(b)
	_mod_buildings = kept_b
	var kept_s: Array[EIShipDef] = []
	for s: EIShipDef in _mod_ships:
		if String(_mod_ship_owner.get(s.id, "")) == mod_id:
			_mod_ship_owner.erase(s.id)
		else:
			kept_s.append(s)
	_mod_ships = kept_s
	for faction: int in _mod_faction_owner.keys().duplicate():
		if String(_mod_faction_owner.get(faction, "")) == mod_id:
			_mod_faction_owner.erase(faction)
			_mod_factions.erase(faction)

## The mod that contributed a building / ship, or "" for a code-default / authored def.
static func mod_id_for_building(id: StringName) -> String:
	return String(_mod_building_owner.get(id, ""))

static func mod_id_for_ship(id: StringName) -> String:
	return String(_mod_ship_owner.get(id, ""))

## For each code-default building, prefer an authored override .tres when present, THEN append any
## authored building whose id isn't a code default (so a modder can ADD a new building purely by data).
static func _load_building_defs() -> Array[EIBuildingDef]:
	var out: Array[EIBuildingDef] = []
	var seen: Dictionary = {}
	for d: EIBuildingDef in _default_building_defs():
		seen[d.id] = true
		var path: String = building_def_path(d.id)
		if ResourceLoader.exists(path):
			var loaded: EIBuildingDef = ResourceLoader.load(path, "EIBuildingDef") as EIBuildingDef
			if loaded != null:
				out.append(loaded)
				continue
		out.append(d)
	for extra in _scan_extra_defs(DATA_BUILDINGS, "EIBuildingDef", seen):
		if extra is EIBuildingDef:
			out.append(extra)
	return out

## For each code-default ship, prefer an authored override .tres when present, THEN append any authored
## ship whose id isn't a code default (modders can add a new ship purely by data).
static func _load_ship_defs() -> Array[EIShipDef]:
	var out: Array[EIShipDef] = []
	var seen: Dictionary = {}
	for d: EIShipDef in _default_ship_defs():
		seen[d.id] = true
		var path: String = ship_def_path(d.id)
		if ResourceLoader.exists(path):
			var loaded: EIShipDef = ResourceLoader.load(path, "EIShipDef") as EIShipDef
			if loaded != null:
				out.append(loaded)
				continue
		out.append(d)
	for extra in _scan_extra_defs(DATA_SHIPS, "EIShipDef", seen):
		if extra is EIShipDef:
			out.append(extra)
	return out

## Modding hook: scan `dir` for authored <something>.tres of type `type_hint` and return those whose
## `id` is NOT already in `seen` (the code-default ids + their overrides, loaded above). This is what
## lets a modder ADD a brand-new building / ship — drop an <id>.tres in data/buildings/ or data/ships/
## with a fresh id and it loads at startup (and shows up in the Faction Editor, which iterates these).
## The data dir is OPTIONAL: a missing/empty dir yields nothing, so "delete empire_icon/ and the rest
## still works" holds. Each returned def's id is added to `seen` so duplicates across calls are skipped.
static func _scan_extra_defs(dir: String, type_hint: String, seen: Dictionary) -> Array:
	# ResourceLibrary rather than a bare .tres filter: exported builds list these as
	# `<name>.tres.remap`, so the filter matched nothing and only the code defaults survived.
	# An empty result still means "data dir absent → no extras", exactly as before.
	var out: Array = []
	for path: String in ResourceLibrary.list_resource_paths(dir):
		var res: Resource = ResourceLoader.load(path, type_hint)
		var rid: Variant = res.get("id") if res != null else null
		if rid != null and not seen.has(rid):
			seen[rid] = true
			out.append(res)
	return out

## Build the per-faction definition map: an authored .tres override per guild when present, else a
## code default seeded from the existing constants. Also loads the research-tree template (its own
## pseudo-faction) and every editor-created custom faction, then BAKES an independent copy of the
## template tree into any faction with no authored research — so the in-match research popup, the AI
## research loop, and the level-up gate are never empty for an unauthored faction.
static func _load_faction_defs() -> Dictionary:
	var out: Dictionary = {}
	# The shared, editable research-tree template first (regenerate the code default if an authored
	# override was somehow saved with an empty tree, so the seed/fallback below always has nodes).
	var template_def: EIFactionDef = _load_one_faction_def(TEMPLATE_FACTION)
	if template_def.research_items.is_empty():
		template_def.research_items = EIResearchTemplate.build()
	out[TEMPLATE_FACTION] = template_def
	# The six guilds, then any editor-created custom factions discovered on disk.
	for faction: int in S25_GUILDS:
		out[faction] = _load_one_faction_def(faction)
	for cid: int in _scan_custom_faction_ids():
		out[cid] = _load_one_faction_def(cid)
	# Bake an independent COPY of the template into every non-template faction lacking its own research,
	# so unauthored factions get a working tree without sharing (and risking mutation of) the template's
	# instances. Authored factions (non-empty research) keep their own tree untouched.
	for key in out.keys():
		if int(key) == TEMPLATE_FACTION:
			continue
		var fd: EIFactionDef = out[key]
		if fd != null and fd.research_items.is_empty():
			fd.research_items = _duplicate_research_items(template_def.research_items)
	return out


## Load one faction's authored .tres override when present, else its code default.
static func _load_one_faction_def(faction: int) -> EIFactionDef:
	var path: String = faction_def_path(faction)
	if ResourceLoader.exists(path):
		var loaded: EIFactionDef = ResourceLoader.load(path, "EIFactionDef") as EIFactionDef
		if loaded != null:
			return loaded
	return _default_faction_def(faction)


## Scan data/factions/ for editor-created custom faction overrides (faction_<id>.tres). The six guilds
## save under their lowercase key (e.g. imperial_legion.tres) and the template as template.tres, so only
## genuine custom factions match here.
static func _scan_custom_faction_ids() -> Array[int]:
	var ids: Array[int] = []
	# ResourceLibrary rather than a bare .tres filter: exported builds list these as
	# `<name>.tres.remap`, so the filter matched nothing and every custom faction went missing.
	# The name test runs on the file name, which ResourceLibrary has already trimmed back to
	# "faction_<n>.tres", so the substr offsets below are unchanged.
	for path: String in ResourceLibrary.list_resource_paths(DATA_FACTIONS):
		var fname: String = path.get_file()
		if fname.begins_with("faction_"):
			var num: String = fname.substr(8, fname.length() - 13)  # strip "faction_" (8) + ".tres" (5)
			if num.is_valid_int() and not ids.has(int(num)):
				ids.append(int(num))
	return ids

## A code-default EIFactionDef for a guild, seeded from the game-wide constants + the EI name maps. The
## template sentinel and editor-created custom factions (no guild constants) get neutral defaults.
static func _default_faction_def(faction: int) -> EIFactionDef:
	var d := EIFactionDef.new()
	d.faction = faction
	if faction == TEMPLATE_FACTION:
		d.display_name = "Default Template"
		d.fill_color = Color(0.46, 0.49, 0.55)
		d.secondary_color = Color(0.62, 0.65, 0.72)
		d.edge_color = Color(0.12, 0.13, 0.16)
		d.art_code = "IL"
		d.building_names = {}
		d.building_model_overrides = {}
		d.building_thumb_overrides = {}
		d.research_items = EIResearchTemplate.build()
		return d
	var is_guild: bool = S25_GUILDS.has(faction)
	d.display_name = String(Constants.GUILD_DISPLAY_NAMES.get(faction, "Faction %d" % (faction - TEMPLATE_FACTION)))
	d.fill_color = Constants.GUILD_FILL_COLORS.get(faction, Color(0.50, 0.52, 0.58))
	d.secondary_color = Constants.GUILD_ALT_COLORS.get(faction, Color(0.66, 0.68, 0.74))
	d.edge_color = Constants.GUILD_COLORS.get(faction, Color(0.12, 0.13, 0.16))
	d.art_code = _convention_art_code(faction) if is_guild else "IL"
	d.building_names = {
		"camp": String(CAMP_NAMES.get(faction, "Camp")),
		"outpost": String(OUTPOST_NAMES.get(faction, "Outpost")),
		"barracks": String(BARRACKS_NAMES.get(faction, "Barracks")),
	}
	d.building_model_overrides = {}
	d.building_thumb_overrides = {}
	return d

## The EIFactionDef for a guild (cached; falls back to a fresh code default for a non-S25 faction).
## A mod-contributed faction override wins over the authored/code default.
static func faction_def(faction: int) -> EIFactionDef:
	_ensure_loaded()
	if _mod_factions.has(faction):
		return _mod_factions[faction]
	if _faction_cache.has(faction):
		return _faction_cache[faction]
	var d: EIFactionDef = _default_faction_def(faction)
	_faction_cache[faction] = d
	return d

## Empire-Icon-local fill color for a faction (the EIFactionDef override; defaults to the game-wide
## Constants.GUILD_FILL_COLORS). EI visuals call THIS, never Constants directly, so a faction recolor
## in the editor stays local to Empire Icon.
static func faction_fill_color(faction: int) -> Color:
	var fd: EIFactionDef = faction_def(faction)
	return fd.fill_color if fd != null else Constants.GUILD_FILL_COLORS.get(faction, Color(0.5, 0.5, 0.55))

## Empire-Icon-local edge/border color for a faction (EIFactionDef override; defaults to GUILD_COLORS).
static func faction_edge_color(faction: int) -> Color:
	var fd: EIFactionDef = faction_def(faction)
	return fd.edge_color if fd != null else Constants.GUILD_COLORS.get(faction, Color(0.1, 0.1, 0.12))

## Empire-Icon-local SECONDARY/accent color for a faction (EIFactionDef override; defaults to the
## game-wide Constants.GUILD_ALT_COLORS). Painted onto a building GLB's SECONDARY material slot by
## EIFactionPainter, the companion to faction_fill_color (the PRIMARY slot).
static func faction_secondary_color(faction: int) -> Color:
	var fd: EIFactionDef = faction_def(faction)
	return fd.secondary_color if fd != null else Constants.GUILD_ALT_COLORS.get(faction, Color(0.7, 0.7, 0.72))

## Every research-tree item for a faction (the canonical Empire Icon tech tree). Lives on the faction's
## EIFactionDef, so it round-trips through the Faction / Research-Tree editors' Save-to-Core. Unauthored
## factions have an independent copy of the template tree baked in at load (see _load_faction_defs), so
## this is never empty in a live match for any real faction.
static func faction_research_items(faction: int) -> Array:
	var fd: EIFactionDef = faction_def(faction)
	return fd.research_items if fd != null else []

## A fresh copy of the generic DEFAULT research tree (EIResearchTemplate). The runtime fallback the
## editors / loaders seed unauthored factions with; also what the "New Faction" button copies.
static func default_research_template() -> Array[EIResearchItem]:
	return EIResearchTemplate.build()

## Deep-copy a list of research items (duplicate(true) so the copy owns independent EIResearchItem +
## EIResearchEffect instances — editing a seeded faction never mutates the template it came from).
static func _duplicate_research_items(src: Array) -> Array[EIResearchItem]:
	var out: Array[EIResearchItem] = []
	for it in src:
		if it is EIResearchItem:
			out.append((it as EIResearchItem).duplicate(true) as EIResearchItem)
	return out

## Faction ids the Faction / Research-Tree editors list: the editable template first, then the six
## guilds, then any editor-created custom factions (sorted). The skirmish faction picker is unchanged —
## custom/template factions are authoring artifacts, not yet playable.
static func editor_faction_ids() -> Array[int]:
	_ensure_loaded()
	var ids: Array[int] = [TEMPLATE_FACTION]
	ids.append_array(S25_GUILDS)
	var customs: Array[int] = []
	for key in _faction_cache.keys():
		var fid: int = int(key)
		if fid >= FIRST_CUSTOM_FACTION and not customs.has(fid):
			customs.append(fid)
	customs.sort()
	ids.append_array(customs)
	return ids

## Create a new editor-authored faction seeded from the current template tree (deep-copied), registered
## live in the cache so it appears in the editors immediately. Save-to-Core persists it as
## data/factions/faction_<id>.tres; until then it lives only in this session's cache.
static func create_custom_faction() -> EIFactionDef:
	_ensure_loaded()
	var new_id: int = _next_custom_faction_id()
	var d := EIFactionDef.new()
	d.faction = new_id
	d.display_name = "New Faction %d" % (new_id - TEMPLATE_FACTION)
	d.fill_color = Color(0.50, 0.52, 0.58)
	d.secondary_color = Color(0.66, 0.68, 0.74)
	d.edge_color = Color(0.12, 0.13, 0.16)
	d.art_code = "IL"
	d.building_names = {}
	d.building_model_overrides = {}
	d.building_thumb_overrides = {}
	d.research_items = _duplicate_research_items(faction_research_items(TEMPLATE_FACTION))
	_faction_cache[new_id] = d
	return d

## The next free custom faction id (above every cached and on-disk custom faction).
static func _next_custom_faction_id() -> int:
	var next_id: int = FIRST_CUSTOM_FACTION
	for key in _faction_cache.keys():
		var fid: int = int(key)
		if fid >= next_id:
			next_id = fid + 1
	for cid: int in _scan_custom_faction_ids():
		if cid >= next_id:
			next_id = cid + 1
	return next_id

## The research items attached to one SUBJECT (a building or a unit) at one level — the per-level
## "research array". The subject kind disambiguates a building id from a unit card id (they never collide
## in practice, but matching the kind keeps the two trees independent).
static func research_items_for_subject(faction: int, subject_kind: int, subject_id: StringName, level: int) -> Array:
	var out: Array = []
	for it: EIResearchItem in faction_research_items(faction):
		if it != null and it.subject_kind == subject_kind and it.building_id == subject_id and it.building_level == level:
			out.append(it)
	return out

## Back-compat: the research items attached to one BUILDING at one level.
static func research_items_for(faction: int, building_id: StringName, level: int) -> Array:
	return research_items_for_subject(faction, EIResearchItem.SubjectKind.BUILDING, building_id, level)

## How many research-tree levels a building exposes: the command center spans the four civ tiers
## (COMMON→EXOTIC); every other building spans its own 1..max_level.
static func research_levels_for(def: EIBuildingDef) -> int:
	if def == null:
		return 1
	if def.is_command_center:
		return CIV_TIERS.size()
	return maxi(def.max_level, 1)

## How many research-tree levels a SUBJECT exposes. A unit spans the four rarity-tier levels (1→4); a
## building defers to research_levels_for. Drives the canvas's row count for the selected subject.
static func research_levels_for_subject(subject_kind: int, subject_id: StringName) -> int:
	if subject_kind == EIResearchItem.SubjectKind.UNIT:
		return UNIT_MAX_LEVEL
	return research_levels_for(building_def(subject_id))

# Canonical lowercase key per guild, used for faction .tres filenames + thumbnail names.
static func faction_key(faction: int) -> String:
	match faction:
		Constants.GuildFaction.IMPERIAL_LEGION: return "imperial_legion"
		Constants.GuildFaction.MAGES_GUILD:     return "mages_guild"
		Constants.GuildFaction.TRASHFIGHTERS:   return "trashfighters"
		Constants.GuildFaction.BARDS_COLLEGE:   return "bards_college"
		Constants.GuildFaction.GOURMET_GUILD:   return "gourmet_guild"
		Constants.GuildFaction.SHADOW_LEGION:   return "shadow_legion"
		TEMPLATE_FACTION:                       return "template"
		_:                                      return "faction_%d" % faction

## res:// paths the editor writes overrides to (and the loaders read from).
static func building_def_path(id: StringName) -> String:
	return DATA_BUILDINGS + String(id) + ".tres"

static func ship_def_path(id: StringName) -> String:
	return DATA_SHIPS + String(id) + ".tres"

static func faction_def_path(faction: int) -> String:
	return DATA_FACTIONS + faction_key(faction) + ".tres"

# ---------------------------------------------------------------------------
# Resources
# ---------------------------------------------------------------------------

enum ResourceKind { FOOD = 0, WOOD = 1, STONE = 2, METAL = 3 }

const RESOURCE_NAMES: Dictionary = {
	ResourceKind.FOOD: "Food",
	ResourceKind.WOOD: "Wood",
	ResourceKind.STONE: "Stone",
	ResourceKind.METAL: "Metal",
}

const RESOURCE_COLORS: Dictionary = {
	ResourceKind.FOOD: Color("#E0524A"),   # berry red
	ResourceKind.WOOD: Color("#5AA336"),   # forest green
	ResourceKind.STONE: Color("#9AA0A6"),  # grey
	ResourceKind.METAL: Color("#B5793A"),  # ore brown
}

## Starting stockpile for every faction.
const START_RESOURCES: Dictionary = {     
	ResourceKind.FOOD: 200, ResourceKind.WOOD: 200, ResourceKind.STONE: 100, ResourceKind.METAL: 50,
}

## Each villager carries this much per trip; gather rate is amount/sec while harvesting.
## Base harvesting speed is a deliberate 1 unit/sec (villagers AND fighters, all four resources) —
## gathering used to be ~4×/sec, which filled stockpiles far too quickly.
const CARRY_CAPACITY: int = 10
const GATHER_RATE: float = 1.0

# ---------------------------------------------------------------------------
# Population
# ---------------------------------------------------------------------------

const BASE_POP_CAP: int = 10
const POP_COST_BY_RARITY: Dictionary = {
	Constants.Rarity.COMMON: 1,  # villager
	Constants.Rarity.ODD: 2,     # fighter
	Constants.Rarity.RARE: 3,    # hero
	Constants.Rarity.EXOTIC: 4,  # hero
}

static func pop_cost_for(rarity: int) -> int:
	return int(POP_COST_BY_RARITY.get(rarity, 1))

# ---------------------------------------------------------------------------
# Civilization tiers
# ---------------------------------------------------------------------------

## Order of advancement. You START at COMMON; you can advance up to EXOTIC (3 level-ups).
const CIV_TIERS: Array[int] = [
	Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC,
]

## Seconds to complete a purchased level-up.
const LEVEL_UP_SECONDS: float = 30.0

## Resource cost to PURCHASE the advance INTO the given tier (keyed by target tier).
const LEVEL_UP_COST: Dictionary = {
	Constants.Rarity.ODD:    {ResourceKind.FOOD: 200, ResourceKind.WOOD: 100},
	Constants.Rarity.RARE:   {ResourceKind.FOOD: 400, ResourceKind.WOOD: 200, ResourceKind.METAL: 100},
	Constants.Rarity.EXOTIC: {ResourceKind.FOOD: 700, ResourceKind.STONE: 300, ResourceKind.METAL: 250},
}

static func next_tier(current: int) -> int:
	var idx: int = CIV_TIERS.find(current)
	if idx < 0 or idx >= CIV_TIERS.size() - 1:
		return -1
	return CIV_TIERS[idx + 1]

# ---------------------------------------------------------------------------
# Unit levels (per-unit XP progression, mirroring the civ rarity tiers)
# ---------------------------------------------------------------------------
# Every individual unit levels up 1→4 by EARNING XP in the field (it is never bought with resources).
# The four levels map onto the same rarity tiers the civilization + buildings use (Common→Exotic), so a
# unit's level reads with the same copper/silver/gold/purple language everywhere (popup borders, etc.).

## Max unit level (= the four rarity tiers).
const UNIT_MAX_LEVEL: int = 4

## XP required to advance FROM a given (1-based) unit level to the next. A unit at level L needs
## UNIT_XP_TO_NEXT[L] XP (accumulated since its last level-up) to reach L+1. Level 4 is the cap, so its
## entry is the documented ceiling but is never actually consumed (there is no level 5).
const UNIT_XP_TO_NEXT: Dictionary = {
	1: 50,
	2: 125,
	3: 250,
	4: 500,
}

## XP payouts for the tasks a unit performs (the deliberate design: units level by DOING, not paying).
const XP_PER_RESOURCE_HARVESTED: float = 0.2   # 1 XP per 5 resources (2 XP for a typical 10 harvest)
const XP_PER_DAMAGE_DEALT: float = 0.1          # 1 XP per 10 points of damage inflicted (any source)
const XP_PER_UNIT_KILL: int = 10                # 10 XP per enemy unit killed
const XP_HELP_BUILD: int = 5                    # 5 XP for helping construct a building
const XP_HELP_DESTROY: int = 10                 # 10 XP for helping destroy an enemy building

## Stat bonus per unit level above 1 (additive fraction): each level grants +15% max HP and +15% attack,
## so a level-4 unit is +45% on both. Applied multiplicatively on top of research buffs (see
## EIUnit.apply_research_buffs), so leveling and research stack cleanly.
const UNIT_LEVEL_STAT_BONUS: float = 0.15

## How long after a hero dies it respawns. A hero comes back fresh at level 1 (death wipes all of its
## levels/XP — see EIWorld.report_unit_died → EIFactionState.respawn_hero). Only heroes respawn.
const HERO_RESPAWN_SECONDS: float = 60.0

## XP needed to advance from `level` (0 at / past the cap, so callers can treat 0 as "maxed").
static func unit_xp_to_next(level: int) -> int:
	if level >= UNIT_MAX_LEVEL:
		return 0
	return int(UNIT_XP_TO_NEXT.get(level, 0))

## The rarity tier a (1-based) unit/building level maps to (Common→Exotic), clamped to the valid range.
static func level_rarity(level: int) -> int:
	var idx: int = clampi(level - 1, 0, CIV_TIERS.size() - 1)
	return int(CIV_TIERS[idx])

## The rarity COLOR for a (1-based) level — copper / silver / gold / purple. Used to tint every popup
## border by the building's / unit's level so the menu reads its tier at a glance.
static func level_rarity_color(level: int) -> Color:
	return Constants.RARITY_COLORS.get(level_rarity(level), Color("#A38A00"))

## Resource cost to research a single gear (tech) node, scaling with its rarity.
static func gear_research_cost(rarity: int) -> Dictionary:
	match rarity:
		Constants.Rarity.COMMON:
			return {ResourceKind.WOOD: 40, ResourceKind.STONE: 20}
		Constants.Rarity.ODD:
			return {ResourceKind.WOOD: 80, ResourceKind.STONE: 60, ResourceKind.METAL: 30}
		Constants.Rarity.RARE:
			return {ResourceKind.STONE: 120, ResourceKind.METAL: 90}
		_:  # EXOTIC
			return {ResourceKind.STONE: 200, ResourceKind.METAL: 180, ResourceKind.FOOD: 150}

# ---------------------------------------------------------------------------
# Units (villager spawn / fighter recruit costs)
# ---------------------------------------------------------------------------

const VILLAGER_COST: Dictionary = {ResourceKind.FOOD: 50}
const VILLAGER_BUILD_TIME: float = 8.0
const FIGHTER_COST: Dictionary = {ResourceKind.FOOD: 60, ResourceKind.METAL: 20}
const FIGHTER_BUILD_TIME: float = 12.0

## Base move speed (world units/sec) per speed point on the card.
const MOVE_SPEED_PER_SPEED: float = 1.1
const MOVE_SPEED_BASE: float = 2.6

# Attack ranges (world units) by AttackType.
const RANGE_MELEE: float = 1.6
const RANGE_RANGED: float = 7.0
const RANGE_SPELL: float = 9.0

static func range_for_attack_type(attack_type: int) -> float:
	match attack_type:
		Constants.AttackType.MELEE:
			return RANGE_MELEE
		Constants.AttackType.SPELL:
			return RANGE_SPELL
		_:
			return RANGE_RANGED

# ---------------------------------------------------------------------------
# Buildings
# ---------------------------------------------------------------------------

## All four RTS resources — the single faction camp accepts every one of them.
const ALL_RESOURCES: Array[int] = [ResourceKind.FOOD, ResourceKind.WOOD, ResourceKind.STONE, ResourceKind.METAL]

## Farm harvest cycle: a slow timer (a circular bar fills over the farm), then a bulk harvest.
const FARM_HARVEST_INTERVAL: float = 60.0
## Food a farm yields PER garrisoned villager each cycle at farm LEVEL 1, plus the per-level increment
## (so level L gives FARM_FOOD_PER_UNIT_BASE + FARM_FOOD_PER_UNIT_PER_LEVEL·(L-1) food/unit). With the
## 5-villager garrison cap a level-1 farm tops out at 50 food/cycle, a level-4 farm at 80.
const FARM_FOOD_PER_UNIT_BASE: int = 10
const FARM_FOOD_PER_UNIT_PER_LEVEL: int = 2

## The three dock-built water units. Used to SCOPE ship research buffs (Improved Sails / Strong Frame /
## Cargo Nets / Storage Deck) to ships only — ships have no card, so research targets them by ship id.
const SHIP_IDS: Array[StringName] = [&"light_boat", &"transport_ship", &"war_ship"]

## Seconds for a single gear (tech) node to finish researching (no longer instant).
const RESEARCH_SECONDS: float = 20.0

## Per-faction barracks names (summons the guild's three Odd minions, level-gated).
const BARRACKS_NAMES: Dictionary = {
	Constants.GuildFaction.IMPERIAL_LEGION: "Legion Barracks",
	Constants.GuildFaction.MAGES_GUILD:     "Arcane Sanctum",
	Constants.GuildFaction.TRASHFIGHTERS:   "Scrap Pit",
	Constants.GuildFaction.BARDS_COLLEGE:   "Performers' Hall",
	Constants.GuildFaction.GOURMET_GUILD:   "Cook's Galley",
	Constants.GuildFaction.SHADOW_LEGION:   "Smugglers' Den",
}

## Resource cost to upgrade a barracks INTO the given level (keyed by target level 2 / 3).
const BARRACKS_UPGRADE_COST: Dictionary = {
	2: {ResourceKind.WOOD: 120, ResourceKind.METAL: 60},
	3: {ResourceKind.WOOD: 200, ResourceKind.METAL: 120, ResourceKind.STONE: 80},
}

## Seconds a building level-up takes (the button shows a translucent progress bar over this time).
const BUILDING_LEVEL_SECONDS: float = 20.0

## HP a single unit repairs per second when told to repair a damaged friendly building. Stacks per
## builder exactly like construction labour, so N units repairing heal the structure at 3·N HP/sec.
const REPAIR_RATE: float = 3.0

# --- Resource-drop-off AURA (camps + command centers speed nearby harvesting) -----------------------
# A camp / command center projects a translucent circular AURA (like a fishing circle) that speeds up
# harvesting for friendly units gathering within it. The field GROWS with the building's level. Camps
# give +10% and are sized as "aura levels" 1–4 (their own building level); command centers give +20% and
# are sized as aura levels 5–8 (a command center's aura starts as a level-5 camp and grows with the civ
# level). Only the single strongest aura covering a worker applies (they don't stack).
const CAMP_AURA_BONUS: float = 0.10
const COMMAND_CENTER_AURA_BONUS: float = 0.20
const AURA_BASE_RADIUS: float = 9.0
## Doubled (was 3.5) so the aura field grows twice as much with every level (camp 1–4 / command-center 5–8).
const AURA_RADIUS_PER_LEVEL: float = 7.0

## Aura radius (world units) for a 1–8 "aura level" (camp levels 1–4 → command-center levels 5–8).
static func aura_radius_for_level(aura_level: int) -> float:
	return AURA_BASE_RADIUS + AURA_RADIUS_PER_LEVEL * float(maxi(aura_level, 1) - 1)

# --- Camp → Command Center upgrade ------------------------------------------------------------------
# A camp at its max level can UPGRADE into a command center: a 60 s timed conversion that, on completion,
# replaces the camp with a fresh level-1 command center (which then carries the larger command-center aura).
const CAMP_TO_CC_SECONDS: float = 60.0
const CAMP_TO_CC_COST: Dictionary = {ResourceKind.WOOD: 200, ResourceKind.STONE: 150, ResourceKind.METAL: 80}

## Cost to upgrade a building from its current level to the next ({} if not upgradeable / maxed). The
## barracks keeps its hand-tuned table; every other building scales its own base cost by the target
## level so all buildings can be levelled up (capped at the civ level — see EIBuilding).
static func upgrade_cost(building_id: StringName, current_level: int) -> Dictionary:
	if building_id == &"barracks":
		return BARRACKS_UPGRADE_COST.get(current_level + 1, {})
	var def: EIBuildingDef = building_def(building_id)
	if def == null or def.is_command_center:
		return {}  # the command center advances via the civilization level-up, not a building upgrade
	var target: int = current_level + 1
	var mult: float = 0.6 * float(target - 1)
	var out: Dictionary = {}
	for res: int in def.cost.keys():
		out[res] = int(ceil(float(def.cost[res]) * mult))
	return out

## Per-faction camp names (one consolidated drop-off camp, themed per guild).
const CAMP_NAMES: Dictionary = {
	Constants.GuildFaction.IMPERIAL_LEGION: "Imperial Camp",
	Constants.GuildFaction.MAGES_GUILD:     "Mage Camp",
	Constants.GuildFaction.TRASHFIGHTERS:   "Recycler Camp",
	Constants.GuildFaction.BARDS_COLLEGE:   "Bard Camp",
	Constants.GuildFaction.GOURMET_GUILD:   "Gourmet Camp",
	Constants.GuildFaction.SHADOW_LEGION:   "Bandit Camp",
}

## Per-faction outpost names (garrisons fighters; fires one projectile/sec per garrisoned fighter).
const OUTPOST_NAMES: Dictionary = {
	Constants.GuildFaction.IMPERIAL_LEGION: "Imperial Outpost",
	Constants.GuildFaction.MAGES_GUILD:     "Mage Tower",
	Constants.GuildFaction.TRASHFIGHTERS:   "Recycler Outpost",
	Constants.GuildFaction.BARDS_COLLEGE:   "Firedancer Outpost",
	Constants.GuildFaction.GOURMET_GUILD:   "Griller Outpost",
	Constants.GuildFaction.SHADOW_LEGION:   "Pirate Outpost",
}

## The active building definitions (authored overrides merged over the code defaults, cached),
## followed by any mod-contributed buildings (ModLoader, from res://mods/ + user://mods/).
static func building_defs() -> Array[EIBuildingDef]:
	_ensure_loaded()
	var out: Array[EIBuildingDef] = []
	out.append_array(_buildings_cache)
	out.append_array(_mod_buildings)
	return out

## The code-defined default building definitions (the bootstrap source of truth; an authored
## empire_icon/data/buildings/<id>.tres overrides one of these — see _load_building_defs).
static func _default_building_defs() -> Array[EIBuildingDef]:
	var out: Array[EIBuildingDef] = []

	var cc := EIBuildingDef.new()
	cc.id = &"command_center"
	cc.display_name = "Command Center"
	cc.cost = {ResourceKind.WOOD: 250, ResourceKind.STONE: 150}
	cc.build_cost = 100.0
	cc.footprint = 5.25  # 50% larger (was 3.5); auto model_height tracks it (footprint * 1.2)
	cc.hp = 1500
	cc.model_shape = 2
	cc.pop_provided = 5
	cc.is_command_center = true
	out.append(cc)

	# Barracks — summons fighters. Starts at level 1 (one unit unlocked); each upgrade unlocks the
	# next of the faction's three Odd minions, up to level 3 (all three). Faction-themed name.
	var barracks := EIBuildingDef.new()
	barracks.id = &"barracks"
	barracks.display_name = "Barracks"
	barracks.cost = {ResourceKind.WOOD: 120, ResourceKind.STONE: 60}
	barracks.build_cost = 30.0
	barracks.footprint = 2.4
	barracks.hp = 600
	barracks.model_shape = 2
	barracks.faction_named = true
	barracks.is_barracks = true
	barracks.max_level = 3
	out.append(barracks)

	# One consolidated camp per faction (replaces the old food/logging/mining trio). Accepts ALL
	# resources, exactly like the command center; its display name is themed per guild.
	var camp := EIBuildingDef.new()
	camp.id = &"camp"
	camp.display_name = "Camp"
	camp.cost = {ResourceKind.WOOD: 100}
	camp.build_cost = 20.0
	camp.footprint = 2.0
	camp.hp = 400
	camp.model_shape = 2
	camp.faction_named = true
	camp.max_level = 4
	camp.accepts_resources = [ResourceKind.FOOD, ResourceKind.WOOD, ResourceKind.STONE, ResourceKind.METAL]
	out.append(camp)

	# Outpost — garrison up to five fighters; fires one ranged projectile/sec per garrisoned fighter.
	var outpost := EIBuildingDef.new()
	outpost.id = &"outpost"
	outpost.display_name = "Outpost"
	outpost.cost = {ResourceKind.WOOD: 120, ResourceKind.STONE: 100}
	outpost.build_cost = 25.0
	outpost.footprint = 1.8
	outpost.hp = 700
	outpost.model_shape = 1  # CYLINDER (tower)
	outpost.model_height = 1.8 * 2.6
	outpost.faction_named = true
	outpost.max_level = 4
	outpost.garrison_kind = EIBuildingDef.Garrison.FIGHTER
	outpost.garrison_capacity = 5
	outpost.attack_range = 12.0
	outpost.projectile_damage = 9
	outpost.fire_interval = 1.0
	out.append(outpost)

	# Farm — garrison up to five villagers; harvests on a slow 60 s cycle (a circular timer fills
	# over the building), yielding food_per_harvest + FARM_FOOD_PER_UNIT_PER_LEVEL·(level-1) food per
	# garrisoned villager each cycle (10/unit at L1, +2/unit per farm level), plus any FARM_FOOD_BONUS research.
	var farm := EIBuildingDef.new()
	farm.id = &"farm"
	farm.display_name = "Farm"
	farm.cost = {ResourceKind.WOOD: 100, ResourceKind.STONE: 40}
	farm.build_cost = 18.0
	farm.footprint = 6.6  # 3× larger (was 2.2)
	farm.hp = 350
	farm.model_shape = 2
	farm.model_height = 6.6 * 0.6  # keep the low/flat ratio at the new 3× footprint (was 2.2 * 0.6)
	farm.max_level = 4
	farm.garrison_kind = EIBuildingDef.Garrison.VILLAGER
	farm.garrison_capacity = 5
	farm.harvest_interval = FARM_HARVEST_INTERVAL
	farm.food_per_harvest = FARM_FOOD_PER_UNIT_BASE  # base food/garrisoned-villager at L1 (scales per level)
	out.append(farm)

	# House (formerly "Tent") — raises the population cap. Its data id stays &"tent" (the model paths
	# and save data key off it); only the player-facing display name changed to "House".
	var tent := EIBuildingDef.new()
	tent.id = &"tent"
	tent.display_name = "House"
	tent.cost = {ResourceKind.WOOD: 50}
	tent.build_cost = 15.0
	tent.footprint = 2.4  # houses are twice as large (was 1.2); auto model_height tracks it
	tent.hp = 150
	tent.model_shape = 3  # CAPSULE-ish tent
	tent.pop_provided = 5
	tent.max_level = 4
	out.append(tent)

	# Dock — the ship yard. Buildable ONLY on a shoreline (straddling land + water); it produces the
	# three water units (light boat / transport / war ship) and accepts FOOD so fishing boats can
	# deposit their catch. Sits half in the water (see EIWorld.place_building dock handling).
	var dock := EIBuildingDef.new()
	dock.id = &"dock"
	dock.display_name = "Dock"
	dock.cost = {ResourceKind.WOOD: 150, ResourceKind.STONE: 60}
	dock.build_cost = 30.0
	dock.footprint = 3.84  # 20% smaller than the previous 4.8 (still 1.6× the original 2.4)
	dock.hp = 600
	dock.model_shape = 2  # BOX
	dock.model_height = 0.0  # auto = footprint * 1.2, so the model size tracks the footprint (down 20% too)
	dock.is_dock = true
	dock.requires_shoreline = true
	dock.spawns_ships = true
	dock.max_level = 4
	dock.accepts_resources = [ResourceKind.FOOD]
	out.append(dock)

	return out

static func building_def(id: StringName) -> EIBuildingDef:
	for d: EIBuildingDef in building_defs():
		if d.id == id:
			return d
	return null

## Faction-resolved display name for a building def (camps/outposts are themed per guild; everything
## else uses the def's own display_name).
static func display_name_for(def: EIBuildingDef, faction: int) -> String:
	if def == null:
		return ""
	# A per-faction name override (EIFactionDef.building_names) wins — this is where the camp/outpost/
	# barracks themed names now live (seeded from the CAMP/OUTPOST/BARRACKS_NAMES maps).
	var fd: EIFactionDef = faction_def(faction)
	if fd != null:
		var nm: String = String(fd.building_names.get(String(def.id), ""))
		if nm != "":
			return nm
	match def.id:
		&"camp":
			return String(CAMP_NAMES.get(faction, def.display_name))
		&"outpost":
			return String(OUTPOST_NAMES.get(faction, def.display_name))
		&"barracks":
			return String(BARRACKS_NAMES.get(faction, def.display_name))
		_:
			return def.display_name

# ---------------------------------------------------------------------------
# Building / ship art models (real GLB assets under empire_icon/assets/)
# ---------------------------------------------------------------------------
# Buildings and ships render from authored GLB models that REPLACE the primitive placeholders
# (EIBuilding / EIUnit keep the primitive when a model can't be loaded — e.g. empire_icon/assets
# stripped — so the layer always renders). Building art is LEVEL-TIERED: a filename's trailing number
# is the building level. Three level art sets ship (1–3); higher building levels reuse the level-3
# model. Faction-prefixed art (command center / barracks / outpost / house→tent) comes in two guild
# sets — IL (Imperial Legion / Mages Guild / Gourmet Guild) and TF (Trashfighters / Bards College /
# Shadow Legion); the camp / dock / farm art is shared across factions (no prefix).
#
# FACTION COLOR is applied at LOAD by EIFactionPainter (not by shipping a recolored GLB per faction): it
# repaints each model's `Main` (primary) / `Secondary` material slots to the faction's colors, so the two
# IL/TF sets above cover all six guilds and any building with a `Main` material (incl. the shared farm)
# becomes faction-colored automatically. The old per-faction MG_/GG_/BC_/SL_Outpost*.glb recolors were
# therefore redundant (the convention path emits only IL_/TF_, which the painter recolors) and have been
# removed — Mages/Gourmet now render IL_Outpost and Bards/Shadow TF_Outpost, recolored at load.

const ASSET_BASE: String = "res://empire_icon/assets/"

## The building-art set ("IL" or "TF") a guild faction draws from. IL = Imperial Legion / Mages Guild /
## Gourmet Guild; TF = Trashfighters / Bards College / Shadow Legion.
static func faction_art_code(faction: int) -> String:
	var fd: EIFactionDef = faction_def(faction)
	if fd != null and fd.art_code != "":
		return fd.art_code
	return _convention_art_code(faction)

## The hard-coded IL/TF art-set mapping (the default before any editor override).
static func _convention_art_code(faction: int) -> String:
	match faction:
		Constants.GuildFaction.IMPERIAL_LEGION, Constants.GuildFaction.MAGES_GUILD, Constants.GuildFaction.GOURMET_GUILD:
			return "IL"
		_:  # TRASHFIGHTERS, BARDS_COLLEGE, SHADOW_LEGION
			return "TF"

## GLB model path for a building at the given faction + level, or "" when the building has no art set.
## The level clamps to the 1–3 art sets that ship (higher building levels reuse the level-3 model);
## camp / dock / farm models are shared across factions, the rest pick the faction's IL/TF set. A
## missing file is handled by the loader (EIBuilding keeps its primitive), so this never probes disk.
static func building_model_path(building_id: StringName, faction: int, level: int) -> String:
	# Editor overrides win: a per-faction model override (EIFactionDef), then a per-building override
	# (EIBuildingDef.model_path), then the level-tiered convention below.
	var fd: EIFactionDef = faction_def(faction)
	if fd != null:
		var ov: String = String(fd.building_model_overrides.get(String(building_id), ""))
		if ov != "":
			return ov
	var bdef: EIBuildingDef = building_def(building_id)
	if bdef != null and bdef.model_path != "":
		return bdef.model_path
	return _convention_building_model_path(building_id, faction, level)

## The level-tiered GLB convention (the default before any editor override).
static func _convention_building_model_path(building_id: StringName, faction: int, level: int) -> String:
	var lv: int = clampi(level, 1, 3)
	var code: String = faction_art_code(faction)
	match building_id:
		&"command_center":
			return "%s%s_CommandCenter%d.glb" % [ASSET_BASE, code, lv]
		&"barracks":
			return "%s%s_Barracks%d.glb" % [ASSET_BASE, code, lv]
		&"outpost":
			return "%s%s_Outpost%d.glb" % [ASSET_BASE, code, lv]
		&"tent":
			# House art: the IL set ships "<code>_House<n>_House.glb", the TF set "<code>_House<n>_Hut.glb".
			var suffix: String = "House" if code == "IL" else "Hut"
			return "%s%s_House%d_%s.glb" % [ASSET_BASE, code, lv, suffix]
		&"camp":
			return "%sCamp%d.glb" % [ASSET_BASE, lv]
		&"dock":
			return "%sDocks%d.glb" % [ASSET_BASE, lv]
		&"farm":
			return "%sFarm%d.glb" % [ASSET_BASE, lv]
		_:
			return ""

## GLB model path for a ship (light boat / transport / war ship), or "" when it has no art. Ships are
## not level-tiered — one hull model each.
static func ship_model_path(ship_id: StringName) -> String:
	var sdef: EIShipDef = ship_def(ship_id)
	if sdef != null and sdef.model_path != "":
		return sdef.model_path
	match ship_id:
		&"light_boat":
			return ASSET_BASE + "Light Boat.glb"
		&"transport_ship":
			return ASSET_BASE + "Transport Ship.glb"
		&"war_ship":
			return ASSET_BASE + "War Ship.glb"
		_:
			return ""

## 2D profile-image override path for a building under a faction ("" = none → use the 3D thumbnail).
## A per-faction override (EIFactionDef) wins over the per-building EIBuildingDef.thumbnail_path.
static func building_thumb_path(building_id: StringName, faction: int) -> String:
	var fd: EIFactionDef = faction_def(faction)
	if fd != null:
		var ov: String = String(fd.building_thumb_overrides.get(String(building_id), ""))
		if ov != "":
			return ov
	var bdef: EIBuildingDef = building_def(building_id)
	return bdef.thumbnail_path if bdef != null else ""

## 2D profile-image override path for a ship ("" = none → use the pictograph).
static func ship_thumb_path(ship_id: StringName) -> String:
	var sdef: EIShipDef = ship_def(ship_id)
	return sdef.thumbnail_path if sdef != null else ""

## Load a 2D image as a texture, tolerant of editor-written .png files that have no Godot import (the
## Faction Editor writes profile images straight to res://): prefers the imported resource, else reads
## the raw image off disk. Returns null on an empty/unloadable path.
static func load_image_texture(path: String) -> Texture2D:
	if path == "":
		return null
	if ResourceLoader.exists(path):
		var t: Texture2D = ResourceLoader.load(path) as Texture2D
		if t != null:
			return t
	var img := Image.new()
	if img.load(path) == OK:
		return ImageTexture.create_from_image(img)
	return null

# ---------------------------------------------------------------------------
# Ships (water units summoned at the Dock)
# ---------------------------------------------------------------------------
# Every ship fires one base projectile per fire_window (2 s) plus one extra shot per garrisoned
# unit, so a full garrison reaches (1 + capacity) shots / 2 s: light boat 4, transport 11, war
# ship 17. The light boat alone can fish (fill to 15 food at 0.5/sec, then deposit at a dock). The
# dock gates these three by level (see ship_unlock_level): a level-1 dock builds only the light boat.

## The active ship definitions (authored overrides merged over the code defaults, cached),
## followed by any mod-contributed ships (ModLoader, from res://mods/ + user://mods/).
static func ship_defs() -> Array[EIShipDef]:
	_ensure_loaded()
	var out: Array[EIShipDef] = []
	out.append_array(_ships_cache)
	out.append_array(_mod_ships)
	return out

## The code-defined default ship definitions (an authored empire_icon/data/ships/<id>.tres overrides
## one of these — see _load_ship_defs).
static func _default_ship_defs() -> Array[EIShipDef]:
	var out: Array[EIShipDef] = []

	var light := EIShipDef.new()
	light.id = &"light_boat"
	light.display_name = "Light Boat"
	light.cost = {ResourceKind.WOOD: 80}
	light.build_time = 10.0
	light.pop_cost = 2
	light.hp = 160
	light.garrison_capacity = 3
	light.attack_range = 11.0
	light.projectile_damage = 7
	light.fire_window = 2.0
	light.can_fish = true
	# Fishing nerf: a light boat now hauls only 15 food and catches at half rate (0.5 food/sec, i.e.
	# twice as long per fish), so the sea is no longer an early food faucet.
	light.fish_capacity = 15
	light.fish_rate = 0.5
	light.move_speed = 6.0
	light.model_height = 0.6
	light.model_radius = 0.8
	light.length_scale = 1.7
	out.append(light)

	var transport := EIShipDef.new()
	transport.id = &"transport_ship"
	transport.display_name = "Transport Ship"
	transport.cost = {ResourceKind.WOOD: 140, ResourceKind.METAL: 30}
	transport.build_time = 16.0
	transport.pop_cost = 3
	transport.hp = 320
	transport.garrison_capacity = 10
	transport.attack_range = 12.0
	transport.projectile_damage = 8
	transport.fire_window = 2.0
	transport.move_speed = 5.0
	transport.model_height = 0.8
	transport.model_radius = 1.1
	transport.length_scale = 2.0
	out.append(transport)

	var war := EIShipDef.new()
	war.id = &"war_ship"
	war.display_name = "War Ship"
	war.cost = {ResourceKind.WOOD: 220, ResourceKind.METAL: 120, ResourceKind.STONE: 60}
	war.build_time = 24.0
	war.pop_cost = 4
	war.hp = 520
	war.garrison_capacity = 16
	war.attack_range = 14.0
	war.projectile_damage = 12
	war.fire_window = 2.0
	war.move_speed = 4.0
	war.model_height = 1.0
	war.model_radius = 1.4
	war.length_scale = 2.2
	out.append(war)

	return out

static func ship_def(id: StringName) -> EIShipDef:
	for d: EIShipDef in ship_defs():
		if d.id == id:
			return d
	return null


## Dock level at which a ship unlocks: light boat at Lv1, transport at Lv2, war ship at Lv3 (the dock
## gates its three water units by level, exactly like the barracks gates its three Odd minions). So a
## fresh level-1 dock can build ONLY the light boat — transport/war need the dock levelled up.
static func ship_unlock_level(ship_id: StringName) -> int:
	var defs: Array[EIShipDef] = ship_defs()
	for i in range(defs.size()):
		if defs[i].id == ship_id:
			return i + 1
	return 1


## Human-readable resource cost, e.g. "60 Food, 20 Metal" (stable FOOD→WOOD→STONE→METAL order).
static func format_cost(cost: Dictionary) -> String:
	if cost == null or cost.is_empty():
		return "Free"
	var parts: PackedStringArray = PackedStringArray()
	for res: int in ALL_RESOURCES:
		if cost.has(res):
			parts.append("%d %s" % [int(cost[res]), RESOURCE_NAMES.get(res, "?")])
	return ", ".join(parts)

# ---------------------------------------------------------------------------
# Resource node scatter (per map)
# ---------------------------------------------------------------------------

## Per-node yield ranges. Trees are small (many of them); rocks/ore are richer but clustered.
const WOOD_PER_TREE_MIN: int = 30
const WOOD_PER_TREE_MAX: int = 50
const ROCK_AMOUNT_MIN: int = 60   # stone AND metal: 60–80 per rock
const ROCK_AMOUNT_MAX: int = 80
const FOOD_PER_BUSH: int = 120
## Rocks/ore spawn in clusters of this many nodes (random size per cluster).
const CLUSTER_MIN: int = 1
const CLUSTER_MAX: int = 20

## Yield of each LANDMARK resource ringing a FASTEST8 command center (large tree/rock/gold-ore/berry
## bush). A deliberately huge stockpile so a spoke can fuel a whole civ-research/build test run.
const LARGE_RESOURCE_AMOUNT: int = 55555

## Roll a single node's starting yield for a resource kind.
static func roll_node_amount(res: int, rng: RandomNumberGenerator) -> int:
	match res:
		ResourceKind.WOOD:
			return rng.randi_range(WOOD_PER_TREE_MIN, WOOD_PER_TREE_MAX)
		ResourceKind.STONE, ResourceKind.METAL:
			return rng.randi_range(ROCK_AMOUNT_MIN, ROCK_AMOUNT_MAX)
		_:  # FOOD
			return FOOD_PER_BUSH

# ---------------------------------------------------------------------------
# Biome props (real FF27 overworld assets) + metal-ore variants
# ---------------------------------------------------------------------------
# Food = real bush props; stone/metal = the rock props (metal dressed with a per-ore tint via
# RockMeshBuilder). Wood (trees) is now a lightweight built model (trunk + foliage, shared meshes)
# so the map can carry the 100×-denser forests cheaply — see EIResourceNode.

const PROP_BASE: String = "res://ff27/scenes/props/"

## The metal ore family — all deposit Metal, but each reads as a distinct ore (name + blob tint).
const METAL_ORES: Array[Dictionary] = [
	{"name": "Iron",   "color": Color("#A8AEB8")},
	{"name": "Copper", "color": Color("#C9743A")},
	{"name": "Tin",    "color": Color("#CFC9B0")},
	{"name": "Silver", "color": Color("#DDE3E8")},
	{"name": "Gold",   "color": Color("#E0B23A")},
	{"name": "Cobalt", "color": Color("#3C6FB0")},
]

## Directory of the real Quaternius tree/terrain models (shared with the FF27 overworld). Trees now
## render from these GLBs instead of the old built trunk+sphere; EIResourceNode falls back to the
## built tree if a model can't be loaded (e.g. ff27/ removed).
const TERRAIN_BASE: String = "res://ff27/assets/terrain/"

## Tree model filenames per biome (a small set per map type; one is picked at random per tree).
static func _biome_tree_scenes(map_type: int) -> Array:
	match map_type:
		EIMapType.MapType.HIGHLANDS:
			return ["Pine.glb", "Pine Trees.glb", "Pine-79gmlLnweB.glb", "Twisted Tree.glb"]
		EIMapType.MapType.ARCHIPELAGO:
			return ["Palm Trees.glb", "Tree-t9KbsfYdXz.glb", "Tree.glb"]
		EIMapType.MapType.MEADOWS:
			return ["Birch Trees.glb", "Maple Trees.glb", "Tree-qZtx0AHhcy.glb"]
		_:  # ISLAND (verdant)
			return ["Tree.glb", "Tree-QVOop92WmG.glb", "Tree-aVOxaHRPWe.glb"]

## Biome foliage palette for the fallback built trees (trunk stays brown; foliage varies by biome).
static func _biome_foliage(map_type: int) -> Array:
	match map_type:
		EIMapType.MapType.HIGHLANDS:
			return [Color("#3F6B3A"), Color("#4C7A42"), Color("#5E6B30")]
		EIMapType.MapType.ARCHIPELAGO:
			return [Color("#4FA35A"), Color("#3E8F6E"), Color("#5FB070")]
		EIMapType.MapType.MEADOWS:
			return [Color("#5AA336"), Color("#6FB04A"), Color("#86A93C")]
		_:  # ISLAND (verdant)
			return [Color("#3E8F45"), Color("#4FA35A"), Color("#2F7E3D")]

## Bush (food) prop filenames per map type — the biome's edible flora.
static func _biome_bushes(map_type: int) -> Array:
	match map_type:
		EIMapType.MapType.HIGHLANDS:
			return ["bush_plain_amber.tscn", "bush_plain_shade.tscn"]
		EIMapType.MapType.ARCHIPELAGO, EIMapType.MapType.MEADOWS:
			return ["bush_plain.tscn", "bush_plain_verdant.tscn"]
		_:  # ISLAND
			return ["bush_plain.tscn", "bush_plain_verdant.tscn"]

## Visual config for a resource node: a lightweight tree (wood), a real bush/rock prop (food/stone),
## or a per-ore-tinted mineral rock (metal). rng picks species/ore variants.
static func resource_visual(map_type: int, res: int, rng: RandomNumberGenerator) -> Dictionary:
	match res:
		ResourceKind.WOOD:
			# A real Quaternius tree model (random per biome); EIResourceNode scales it by the node's
			# wood amount and falls back to a built trunk+foliage (foliage_color) if the GLB won't load.
			return {
				"tree": true,
				"tree_scene": TERRAIN_BASE + _pick(_biome_tree_scenes(map_type), rng),
				"foliage_color": _pick_color(_biome_foliage(map_type), rng),
			}
		ResourceKind.FOOD:
			return {"scene": PROP_BASE + _pick(_biome_bushes(map_type), rng), "scale": 1.3}
		ResourceKind.STONE:
			return {"scene": PROP_BASE + "rock.tscn", "rock": true, "scale": rng.randf_range(1.2, 2.0)}
		_:  # METAL → a random ore variant, all depositing Metal
			var ore: Dictionary = METAL_ORES[rng.randi() % METAL_ORES.size()]
			return {"scene": PROP_BASE + "rock_mineral.tscn", "rock": true,
				"mineral_color": ore["color"], "ore_name": ore["name"], "scale": rng.randf_range(1.1, 1.8)}

## Visual config for one of the four OVERSIZED landmark resources that ring a FASTEST8 command center:
## a large tree (Wood), a large boulder (Stone), a large GOLD ore vein (Metal), and a large berry
## bush (Food). `scale_override` makes them read as giant map features regardless of their (huge) yield.
static func large_resource_visual(res: int) -> Dictionary:
	match res:
		ResourceKind.WOOD:
			return {"tree": true, "tree_scene": TERRAIN_BASE + "Tree.glb",
				"foliage_color": Color("#2F7E3D"), "scale_override": 3.6}
		ResourceKind.FOOD:
			return {"scene": PROP_BASE + "bush_plain_verdant.tscn", "scale_override": 4.0}
		ResourceKind.STONE:
			return {"scene": PROP_BASE + "rock.tscn", "rock": true, "scale_override": 3.4}
		_:  # METAL → a large GOLD ore landmark (always gold, unlike the random scatter ores)
			return {"scene": PROP_BASE + "rock_mineral.tscn", "rock": true,
				"mineral_color": Color("#E0B23A"), "ore_name": "Gold", "scale_override": 3.2}


static func _pick(options: Array, rng: RandomNumberGenerator) -> String:
	if options.is_empty():
		return ""
	return options[rng.randi() % options.size()]

static func _pick_color(options: Array, rng: RandomNumberGenerator) -> Color:
	if options.is_empty():
		return Color("#3E8F45")
	return options[rng.randi() % options.size()]

# ---------------------------------------------------------------------------
# Skirmish maps
# ---------------------------------------------------------------------------

## Code-defined skirmish maps, one per terrain type. half_size is the playable half-extent
## (world units from center); map_type is an EIMapType.MapType.
static func maps() -> Array[Dictionary]:
	return [
		# Maps are HALF the previous linear size (half_size halved) and trees are scattered in groves at
		# roughly HALF the previous density (so they read as forests with clearings, not a solid wall),
		# rendered from the real ff27/assets/terrain tree models and distance-culled so only nearby trees
		# draw. Stone/metal/food spawn as clusters (CLUSTER_MIN..MAX each) with open ground between them.
		{
			"id": &"ei_island_verdant",
			"display_name": "Verdant Isle (Island)",
			"map_type": EIMapType.MapType.ISLAND,
			"seed": 13705,
			"half_size": 160.0,
			"tree_count": 1500,
			"food_count": 260,
			"stone_clusters": 14,
			"metal_clusters": 10,
		},
		{
			"id": &"ei_meadows_open",
			"display_name": "Open Meadows (Meadows)",
			"map_type": EIMapType.MapType.MEADOWS,
			"seed": 28891,
			"half_size": 180.0,
			"tree_count": 1750,
			"food_count": 340,
			"stone_clusters": 15,
			"metal_clusters": 10,
		},
		{
			"id": &"ei_archipelago_shattered",
			"display_name": "Shattered Reach (Archipelago)",
			"map_type": EIMapType.MapType.ARCHIPELAGO,
			"seed": 41023,
			"half_size": 200.0,
			"tree_count": 1600,
			"food_count": 320,
			"stone_clusters": 14,
			"metal_clusters": 10,
		},
		{
			"id": &"ei_highlands_stormcrag",
			"display_name": "Stormcrag (Highlands)",
			"map_type": EIMapType.MapType.HIGHLANDS,
			"seed": 56118,
			"half_size": 190.0,
			"tree_count": 1750,
			"food_count": 300,
			"stone_clusters": 16,
			"metal_clusters": 11,
		},
		# Fastest Map 8 — a StarCraft-"fastest-map"-style hub-and-spoke arena: 8 spokes (4 cardinal + 4
		# diagonal) joined to a central hub by thin land bridges, with a glowing LAVA sea in the gaps.
		# Each spoke seats a command center ringed by four OVERSIZED landmark resources (large tree /
		# rock / gold ore / berry bush) worth LARGE_RESOURCE_AMOUNT each, so civ research + build orders
		# can be tested fast. Supports one faction per spoke (up to the number of S25 guilds). The light
		# procedural scatter just dresses the land; the landmark rings are the real economy.
		{
			"id": &"ei_fastest_map_8",
			"display_name": "Fastest Map 8 (Hub & Spoke)",
			"map_type": EIMapType.MapType.FASTEST8,
			"seed": 80808,
			"half_size": 220.0,
			"tree_count": 360,
			"food_count": 60,
			"stone_clusters": 6,
			"metal_clusters": 6,
			# A red, self-lit molten sea instead of blue water.
			"water_albedo": Color(0.62, 0.10, 0.03, 0.92),
			"water_emission": Color(0.95, 0.28, 0.05),
			"water_emission_energy": 1.6,
			"water_roughness": 0.55,
		},
	]

static func get_map(map_id: StringName) -> Dictionary:
	for m: Dictionary in maps():
		if m.get("id", &"") == map_id:
			return m
	return {}


## Authored or registered factions; the default-template editor sentinel is not playable.
static func is_known_faction(faction: int) -> bool:
	_ensure_loaded()
	return faction != TEMPLATE_FACTION and (faction in S25_GUILDS or _faction_cache.has(faction) or _mod_factions.has(faction))


## Registered balance content marks local match progression as practice.
static func has_registered_gameplay_content() -> bool:
	return not _mod_buildings.is_empty() or not _mod_ships.is_empty() or not _mod_factions.is_empty()
