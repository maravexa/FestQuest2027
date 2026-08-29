## ZoneData — static data for all 9 cells and 9 territories (= biomes) of the FF27
## overworld. Pure static data with no scene dependencies; usable from anywhere in the
## project. The cell grid only places the original five; the four new biomes live on
## the painted biome map (zone painter / infinite biome map) and the Zone tab.
class_name ZoneData

## Global horizontal scale factor for the overworld ground plane and everything
## placed on it. The base layout is authored on a 120×120 grid with 40-unit cells;
## multiplying by WORLD_SCALE expands the ground plane (and proportionally spreads
## every object placed relative to a cell) without changing object sizes or
## elevation. Set to 1.0 for the original compact map.
const WORLD_SCALE: float = 10.0

## Base (unscaled) dimensions of the authored grid. Consumers should derive their
## working dimensions from these multiplied by WORLD_SCALE so there is a single
## source of truth for map size.
const BASE_WORLD_SIZE: float = 120.0   # full world extent on each axis
const BASE_CELL_SPAN: float = 40.0     # distance between adjacent cell centers
const BASE_CELL_OFFSET: float = 20.0   # half-cell offset to the first cell center

## Vertical scale factor for terrain elevation. The authored per-cell elevations
## describe the *baseline* height field (lowest cell at y=0); multiplying by
## HEIGHT_SCALE exaggerates the height difference between zones to match the
## expanded horizontal footprint. The lowest cell stays at y=0, so the whole map
## grows taller rather than floating upward. Set to 1.0 for the original gentle
## terrain.
const HEIGHT_SCALE: float = 10.0

## Territory = biome. The first five are the original zones, renamed for the biome map
## (Parking Lot → Badlands, The Capitol → City, Murkwater Marsh → Bog, Trashfighter
## Highlands → Highlands, Pinefrost Mountain → Frost Mountains). Enum IDENTIFIERS keep
## their legacy names and values are append-only — territory ints are save keys.
enum Territory {
	PARKING_LOT,
	THE_CAPITOL,
	MURKWATER_MARSH,
	TRASHFIGHTER_HIGHLANDS,
	PINEFROST_MOUNTAIN,
	ANCIENT_FOREST,
	DESERT,
	TUNDRA,
	MEADOW,
	OCEAN,
	ISLAND,
	# Island-map biomes (the FestQuest "Island Map" test). Appended — territory ints are
	# append-only save keys — and deliberately kept OUT of BiomeData.BIOMES so the
	# infinite-map biome roster (BiomeData.all_biomes) never selects them; they only ever
	# appear on the generated island map, driven by its per-vertex territory mask.
	VOLCANO,
	LAGOON,
	BEACH,
	HILLS,
	DOCKS,
	FORT,
	# The island map's three concentric OCEAN depth biomes (shallow near the shore → deep far out),
	# the inverse of the island's height rings. Appended (append-only save keys) and likewise kept
	# OUT of BiomeData.BIOMES so the infinite roster never selects them — they are produced only by
	# IslandOceanProvider's radial field. OCEAN (above) is the middle "blue" depth.
	SHALLOW_OCEAN,
	DEEP_OCEAN,
	# The proc-gen ocean ISLANDS' interior — identical to HILLS but it takes over just above the beach
	# (a few percent over shore height) rather than only at altitude, so those islands read grassy.
	GRASS
}

enum Guild {
	IMPERIAL_LEGION,
	MAGES_GUILD,
	TRASHFIGHTERS,
	GOURMET_GUILD,
	BARDS_COLLEGE,
	SHADOW_LEGION
}

## Cell definitions: cell_id -> { territory, elevation, grid_row, grid_col, guild_hq, display_name, color }
## Grid layout (Godot coords, +X east, -Z north):
##   Row 1 (south) = cells 1-3 → Z: -80 to -120
##   Row 2 (mid)   = cells 4-6 → Z: -40 to -80
##   Row 3 (north) = cells 7-9 → Z: 0 to -40
## grid_col 1=east, 2=center, 3=west (X: 80-120, 40-80, 0-40)
const CELLS: Dictionary = {
	1: {
		"territory": Territory.PINEFROST_MOUNTAIN,
		"elevation": 20.0,
		"grid_row": 1, "grid_col": 1,
		"guild_hq": Guild.MAGES_GUILD,
		"display_name": "Frost Mountains",
		"color": Color(0.1, 0.2, 0.6)  # blue-ish
	},
	2: {
		"territory": Territory.THE_CAPITOL,
		"elevation": 14.0,
		"grid_row": 1, "grid_col": 2,
		"guild_hq": Guild.IMPERIAL_LEGION,
		"display_name": "City",
		"color": Color(0.6, 0.15, 0.15)  # red
	},
	3: {
		"territory": Territory.PARKING_LOT,
		"elevation": 8.0,
		"grid_row": 1, "grid_col": 3,
		"guild_hq": null,
		"display_name": "Badlands",
		"color": Color(0.35, 0.35, 0.32)  # gray
	},
	4: {
		"territory": Territory.TRASHFIGHTER_HIGHLANDS,
		"elevation": 16.0,
		"grid_row": 2, "grid_col": 1,
		"guild_hq": null,
		"display_name": "Highlands",
		"color": Color(0.15, 0.45, 0.1)  # green
	},
	5: {
		"territory": Territory.THE_CAPITOL,
		"elevation": 10.0,
		"grid_row": 2, "grid_col": 2,
		"guild_hq": Guild.GOURMET_GUILD,
		"display_name": "City",
		"color": Color(0.7, 0.3, 0.1)  # orange
	},
	6: {
		"territory": Territory.PARKING_LOT,
		"elevation": 8.0,
		"grid_row": 2, "grid_col": 3,
		"guild_hq": null,
		"display_name": "Badlands",
		"color": Color(0.35, 0.35, 0.32)  # gray
	},
	7: {
		"territory": Territory.TRASHFIGHTER_HIGHLANDS,
		"elevation": 12.0,
		"grid_row": 3, "grid_col": 1,
		"guild_hq": Guild.TRASHFIGHTERS,
		"display_name": "Highlands",
		"color": Color(0.15, 0.45, 0.1)  # green
	},
	8: {
		"territory": Territory.MURKWATER_MARSH,
		"elevation": 4.0,
		"grid_row": 3, "grid_col": 2,
		"guild_hq": Guild.BARDS_COLLEGE,
		"display_name": "Bog",
		"color": Color(0.3, 0.15, 0.5)  # purple
	},
	9: {
		"territory": Territory.MURKWATER_MARSH,
		"elevation": 0.0,
		"grid_row": 3, "grid_col": 3,
		"guild_hq": null,
		"display_name": "Bog",
		"color": Color(0.3, 0.15, 0.5)  # purple
	}
}

## Adjacency: each cell's reachable neighbors (excluding the 5↔4 blocked shortcut).
## The shortcut is added dynamically by ZoneManager when cell 4 is first visited.
const CONNECTIONS: Dictionary = {
	1: [2, 4],
	2: [1, 3, 5],
	3: [2, 6],
	4: [1, 7],    # 4↔5 shortcut NOT listed here — added dynamically on unlock
	5: [2, 8],    # 4↔5 shortcut NOT listed here — added dynamically on unlock
	6: [3],       # Only exit is driveway to cell 3. NO path to 5 or 9.
	7: [4, 8],
	8: [5, 7, 9],
	9: [8]
}

## Blocked shortcuts unlocked by progression.
const BLOCKED_SHORTCUTS: Dictionary = {
	5: {"to": 4, "unlock_when_visited": 4},
	4: {"to": 5, "unlock_when_visited": 4}
}

## Canonical unlock order for reference (not enforced yet).
const UNLOCK_ORDER: Array = [6, 3, 2, 5, 8, 9, 8, 7, 4, 1, 2]

const SPAWN_CELL: int = 6

const TERRITORY_NAMES: Dictionary = {
	Territory.PARKING_LOT: "Badlands",
	Territory.THE_CAPITOL: "City",
	Territory.MURKWATER_MARSH: "Bog",
	Territory.TRASHFIGHTER_HIGHLANDS: "Highlands",
	Territory.PINEFROST_MOUNTAIN: "Frost Mountains",
	Territory.ANCIENT_FOREST: "Ancient Forest",
	Territory.DESERT: "Desert",
	Territory.TUNDRA: "Tundra",
	Territory.MEADOW: "Meadow",
	Territory.OCEAN: "Ocean",
	Territory.ISLAND: "Island",
	Territory.VOLCANO: "Volcano",
	Territory.LAGOON: "Lagoon",
	Territory.BEACH: "Beach",
	Territory.HILLS: "Hills",
	Territory.DOCKS: "Docks",
	Territory.FORT: "Fort",
	Territory.SHALLOW_OCEAN: "Shallows",
	Territory.DEEP_OCEAN: "Deep Ocean",
	Territory.GRASS: "Grass"
}

## Display colour per territory — used by the zone painter's overlay / thumbnails and
## the Zone tab. (Cell colours in CELLS vary per cell; these are the canonical one-per-
## territory swatches.)
const TERRITORY_COLORS: Dictionary = {
	Territory.PARKING_LOT: Color(0.35, 0.35, 0.32),
	Territory.THE_CAPITOL: Color(0.7, 0.3, 0.1),
	Territory.MURKWATER_MARSH: Color(0.3, 0.15, 0.5),
	Territory.TRASHFIGHTER_HIGHLANDS: Color(0.15, 0.45, 0.1),
	Territory.PINEFROST_MOUNTAIN: Color(0.1, 0.2, 0.6),
	Territory.ANCIENT_FOREST: Color(0.05, 0.3, 0.12),
	Territory.DESERT: Color(0.8, 0.68, 0.4),
	Territory.TUNDRA: Color(0.65, 0.78, 0.8),
	Territory.MEADOW: Color(0.45, 0.7, 0.3),
	Territory.OCEAN: Color(0.12, 0.34, 0.55),
	Territory.ISLAND: Color(0.86, 0.78, 0.52),
	Territory.VOLCANO: Color(0.32, 0.16, 0.13),  # dark basalt / cooled lava
	Territory.LAGOON: Color(0.18, 0.62, 0.66),   # bright turquoise water
	Territory.BEACH: Color(0.9, 0.82, 0.58),     # pale sand
	Territory.HILLS: Color(0.36, 0.6, 0.26),     # lush green
	Territory.DOCKS: Color(0.55, 0.45, 0.32),    # weathered wood / wet sand
	Territory.FORT: Color(0.62, 0.6, 0.56),      # grey stone
	Territory.SHALLOW_OCEAN: Color(0.3, 0.62, 0.66),  # bright shallow teal
	Territory.DEEP_OCEAN: Color(0.06, 0.18, 0.38),    # dark deep blue
	Territory.GRASS: Color(0.36, 0.6, 0.26),          # grassy green (same as Hills)
}

const GUILD_NAMES: Dictionary = {
	Guild.IMPERIAL_LEGION: "Imperial Legion",
	Guild.MAGES_GUILD: "Mages Guild",
	Guild.TRASHFIGHTERS: "Trashfighters",
	Guild.GOURMET_GUILD: "Gourmet Guild",
	Guild.BARDS_COLLEGE: "Bards College",
	Guild.SHADOW_LEGION: "Shadow Legion"
}

const GUILD_COLORS: Dictionary = {
	Guild.IMPERIAL_LEGION: Color.RED,
	Guild.MAGES_GUILD: Color(0.2, 0.4, 0.9),
	Guild.TRASHFIGHTERS: Color.GREEN,
	Guild.GOURMET_GUILD: Color(0.9, 0.5, 0.1),
	Guild.BARDS_COLLEGE: Color(0.6, 0.2, 0.8),
	Guild.SHADOW_LEGION: Color(0.15, 0.15, 0.15)
}

# ── Vegetation tables ───────────────────────────────────────────────────────────
# Which scene assets can grow in each territory. WorldBuilder scatters vegetation only
# where the terrain's painted vegetation mask says it may (see TerrainGenerator), and at
# each spawn point picks an asset from the owning territory's table here — so the painted
# mask defines WHERE vegetation grows and the table defines WHAT, making biomes composable.
# Asset ids must exist in SceneAssetRegistry.ASSETS. An empty table (e.g. the built-up
# Capitol / Parking Lot) means nothing grows there even where the mask is painted.
const VEGETATION_TABLES: Dictionary = {
	Territory.PINEFROST_MOUNTAIN: [&"tree_pine", &"bush_redberry", &"bush_plain", &"rock", &"flower_frostbloom"],
	Territory.TRASHFIGHTER_HIGHLANDS: [&"bush_blackberry", &"tree_oak", &"bush_plain", &"bush_thorn", &"flower_highland_marigold"],
	Territory.MURKWATER_MARSH: [&"tree_willow", &"bush_thorn", &"bush_plain", &"bush_purpleberry", &"flower_marsh_orchid"],
	# The built-up zones grow no trees or bushes, but each gets its own signature flower so a
	# painted vegetation patch sprinkles blooms (and nothing else) across the Capitol / Parking Lot.
	Territory.THE_CAPITOL: [&"flower_imperial_poppy"],
	Territory.PARKING_LOT: [&"flower_crackweed_bloom"],
}

## Active map's vegetation tables (Territory -> Array[StringName] of asset ids). Returns
## the active map's per-map override when one is registered and non-empty, otherwise the
## built-in default table above.
static func vegetation_tables() -> Dictionary:
	var def: MapDefinition = _active_definition()
	if def and not def.vegetation_tables.is_empty():
		return def.vegetation_tables
	return VEGETATION_TABLES

# ── Mushroom spawn tables ───────────────────────────────────────────────────────
# Which mushroom asset(s) belong to each territory. Unlike the vegetation tables — whose props
# scatter en masse from the painted vegetation mask — mushrooms are placed ONE-per-zone, the same
# way NPCs are (see NPCData.spawn_tables / NPCSpawner): WorldBuilder._build_mushrooms() drops a
# single mushroom into each cell, picking the species from the owning territory's table here.
# Every territory carries exactly one signature mushroom. Asset ids must exist in
# SceneAssetRegistry.ASSETS.
const MUSHROOM_SPAWN_TABLES: Dictionary = {
	Territory.PINEFROST_MOUNTAIN: [&"mushroom_frostcap"],
	Territory.THE_CAPITOL: [&"mushroom_imperial_toadstool"],
	Territory.MURKWATER_MARSH: [&"mushroom_bog_glowshroom"],
	Territory.TRASHFIGHTER_HIGHLANDS: [&"mushroom_scrapcap"],
	Territory.PARKING_LOT: [&"mushroom_concrete_morel"],
	# The new biomes borrow existing mushroom species until they get signature ones.
	Territory.ANCIENT_FOREST: [&"mushroom_bog_glowshroom"],
	Territory.DESERT: [&"mushroom_concrete_morel"],
	Territory.TUNDRA: [&"mushroom_frostcap"],
	Territory.MEADOW: [&"mushroom_scrapcap"],
}

## Active map's mushroom spawn tables (Territory -> Array[StringName] of asset ids). Returns the
## active map's per-map override when one is registered and non-empty, otherwise the built-in
## default table above — mirroring vegetation_tables()'s per-map lookup.
static func mushroom_spawn_tables() -> Dictionary:
	var def: MapDefinition = _active_definition()
	if def and not def.mushroom_spawn_tables.is_empty():
		return def.mushroom_spawn_tables
	return MUSHROOM_SPAWN_TABLES

# ── Creature spawn tables ───────────────────────────────────────────────────────
# Which ambient wildlife (SceneAssetRegistry creature ids) may spawn in each territory. Consumed by
# WorldBuilder (festival map, per-cell) and ChunkManager (infinite map, per-biome) to scatter a few
# wandering, animated animals that each pick a species from the owning territory's list here. Horses
# spawn separately (all biomes, 50/50 white/brown — see those spawners), so they are NOT listed
# here. A territory absent from this table grows no wildlife. Asset ids must exist in
# SceneAssetRegistry.ASSETS (category CATEGORY_CREATURE).
const CREATURE_SPAWN_TABLES: Dictionary = {
	Territory.TRASHFIGHTER_HIGHLANDS: [&"creature_deer", &"creature_fox", &"creature_stag", &"creature_wolf"],
	Territory.MEADOW: [&"creature_deer", &"creature_fox", &"creature_stag", &"creature_wolf"],
}

## The wildlife creature spawn tables (Territory -> Array[StringName] of creature asset ids). A thin
## accessor mirroring mushroom_spawn_tables() so the spawners read creature tables the same way.
static func creature_spawn_tables() -> Dictionary:
	return CREATURE_SPAWN_TABLES


## The vegetation table (Array[StringName] of asset ids) for the territory owning `pos`.
## Empty when out of bounds or the owning territory has no vegetation.
static func vegetation_for_position(pos: Vector3) -> Array:
	var cell_id: int = get_cell_from_position(pos)
	if cell_id == -1:
		return []
	var territory: int = cells()[cell_id].territory
	return vegetation_tables().get(territory, [])

## The default (zone-inherited) vegetation coverage at world position (x, z): 1.0 where the
## owning territory has a non-empty vegetation table, 0.0 otherwise. This seeds the terrain's
## vegetation mask so the natural biomes are vegetated out of the box while the built-up zones
## start bare; the vegetation painter then refines this baseline.
static func default_vegetation_at(x: float, z: float) -> float:
	var cell_id: int = get_cell_from_position(Vector3(x, 0.0, z))
	if cell_id == -1:
		return 0.0
	var territory: int = cells()[cell_id].territory
	var table: Array = vegetation_tables().get(territory, [])
	return 1.0 if not table.is_empty() else 0.0

# ── Per-map layout accessors ──────────────────────────────────────────────────
# The cell grid, connectivity, blocked shortcuts, and spawn cell vary per map. These
# return the active map's MapDefinition data when one is registered with MapContext, and
# otherwise fall back to the built-in default layout above (the festival grounds) — so a
# scene with no MapDefinition behaves exactly as it did before this seam existed. The
# global vocabulary (enums, name/colour tables) and grid scale stay constant across maps.

## The live MapContext, or null when no overworld map is loaded.
##
## Resolved by PATH at run time rather than named. ZoneData is what its own header claims — pure
## static data — but it is reached from FF27SaveManager, an autoload parsed at boot in every build.
## Naming MapContext here pulled it, and the whole WorldBuilder prop/NPC/terrain chain behind it,
## into that boot compile — fatal in the Icons TCG standalone, whose engine template is built with
## disable_3d=yes (see BuildProfile.has_3d). Same seam as OceanState._map_context().
static var _map_context_script: GDScript = null

static func _map_context() -> Object:
	# A disable_3d build can never parse this script — it names Node3D-derived classes — so the load
	# is guaranteed to fail. Failing is already handled (null below), but Godot logs the whole parse
	# failure to the console on the way, which on the web build meant 25 red errors in every player's
	# devtools. Ask only when the answer can be yes. See BuildProfile.has_3d().
	if not BuildProfile.has_3d():
		return null
	if _map_context_script == null:
		_map_context_script = load("res://ff27/scripts/map_context.gd") as GDScript
	if _map_context_script == null:
		return null
	return _map_context_script.instance


## The active map's definition, or null when none is registered (or it carries no layout).
static func _active_definition() -> MapDefinition:
	var ctx: Object = _map_context()
	if ctx:
		var def: MapDefinition = ctx.active_map_def
		if def and def.has_layout():
			return def
	return null

## Active map's cell table (cell_id -> cell dictionary).
static func cells() -> Dictionary:
	var def: MapDefinition = _active_definition()
	return def.cells if def else CELLS

## Active map's adjacency table (cell_id -> Array[int]).
static func connections() -> Dictionary:
	var def: MapDefinition = _active_definition()
	return def.connections if def else CONNECTIONS

## Active map's progression-gated shortcuts (cell_id -> {to, unlock_when_visited}).
static func blocked_shortcuts() -> Dictionary:
	var def: MapDefinition = _active_definition()
	return def.blocked_shortcuts if def else BLOCKED_SHORTCUTS

## Active map's spawn cell.
static func spawn_cell() -> int:
	var def: MapDefinition = _active_definition()
	return def.spawn_cell if def else SPAWN_CELL

## Builds a MapDefinition reproducing the built-in default (festival) layout — a starting
## point for authoring a new map in code, and the canonical reference layout.
static func build_default_definition() -> MapDefinition:
	var def := MapDefinition.new()
	def.map_id = &"festival"
	def.display_name = "Festival Grounds"
	def.cells = CELLS.duplicate(true)
	def.connections = CONNECTIONS.duplicate(true)
	def.blocked_shortcuts = BLOCKED_SHORTCUTS.duplicate(true)
	def.spawn_cell = SPAWN_CELL
	return def

## Returns the world-space center position for a given cell.
## Row 1 (south) → Z near -100; Row 3 (north) → Z near -20.
## grid_col 1 → X=100, col 2 → X=60, col 3 → X=20.
static func get_cell_center(cell_id: int) -> Vector3:
	var cell: Dictionary = cells()[cell_id]
	# Horizontal coordinates are scaled by WORLD_SCALE; elevation (Y) is scaled by
	# HEIGHT_SCALE so the height difference between zones grows with the expanded
	# footprint (the lowest cell stays at y=0).
	var x: float = ((3 - cell.grid_col) * BASE_CELL_SPAN + BASE_CELL_OFFSET) * WORLD_SCALE
	# Row 1 (south) is at Z=-100*scale, row 3 (north) is at Z=-20*scale.
	var z: float = (-(3 - cell.grid_row) * BASE_CELL_SPAN - BASE_CELL_OFFSET) * WORLD_SCALE
	return Vector3(x, cell.elevation * HEIGHT_SCALE, z)

## Returns the cell_id (1–9) for a given world position. Returns -1 if out of bounds.
## col is derived from X (80-120=col1, 40-80=col2, 0-40=col3).
## row is derived from Z (0 to -40=row3, -40 to -80=row2, -80 to -120=row1).
static func get_cell_from_position(pos: Vector3) -> int:
	# World bounds and cell span scale with WORLD_SCALE to stay in sync with
	# get_cell_center() above.
	var world_size: float = BASE_WORLD_SIZE * WORLD_SCALE
	var cell_span: float = BASE_CELL_SPAN * WORLD_SCALE
	if pos.x < 0.0 or pos.x > world_size or pos.z > 0.0 or pos.z < -world_size:
		return -1
	var col: int = clampi(3 - int(pos.x / cell_span), 1, 3)
	# -pos.z goes from 0 (north) to world_size (south).
	# int(-pos.z / cell_span) gives 0 for north zone, 1 for mid, 2 for south.
	# row = 3 - that value (row 3 = north, row 1 = south).
	var row: int = clampi(3 - int(-pos.z / cell_span), 1, 3)
	return (row - 1) * 3 + col

## The territory owning world position `pos`, for everything territory-FLAVOURED (fog,
## vegetation scatter, zone HUD): the terrain's painted territory mask wins where set
## (the Zone painter's fine-tuned borders), else the position's cell decides. -1 when
## out of bounds. Cell IDENTITY (gates, connections, progression, visits) deliberately
## ignores the mask and stays grid-based — repainting borders can't break progression.
static func territory_at(pos: Vector3) -> int:
	var ctx: Object = _map_context()
	if ctx and ctx.terrain:
		var painted: int = ctx.terrain.sample_territory(pos.x, pos.z)
		if painted >= 0:
			return painted
	var cell_id: int = get_cell_from_position(pos)
	if cell_id == -1:
		return -1
	return cells()[cell_id].territory

## Returns the highest cell elevation in world-space (after HEIGHT_SCALE is
## applied). Consumers that need to cover the full vertical extent of the
## terrain — e.g. boundary walls — derive their height from this.
static func get_max_elevation() -> float:
	var max_e: float = 0.0
	var all_cells: Dictionary = cells()
	for cell_id: int in all_cells.keys():
		max_e = maxf(max_e, all_cells[cell_id].elevation)
	return max_e * HEIGHT_SCALE
