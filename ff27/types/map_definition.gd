## MapDefinition — per-map overworld layout data.
##
## Carries the cell grid, connectivity, blocked shortcuts, and spawn cell that vary from one
## overworld map to another. The active map's definition is registered with MapContext; the
## ZoneData façade reads through it (falling back to its built-in default layout when a map
## supplies none), so terrain, world building, zone tracking, and the HUD all reflect the
## active map without any of them knowing which map is loaded.
##
## Global vocabulary — the Territory / Guild enums and the territory / guild name and colour
## tables — plus the world-grid scale stay in ZoneData and are shared across every map; only
## the layout that differs per map lives here. Build a starting point with
## ZoneData.build_default_definition(), or author a .tres by hand.
class_name MapDefinition
extends Resource

@export_group("Identity")
@export var map_id: StringName = &""
@export var display_name: String = ""

@export_group("Layout")
## cell_id (int) -> { territory, elevation, grid_row, grid_col, guild_hq, display_name, color }.
## Same shape as ZoneData's built-in cell table; see ZoneData for the field meanings.
@export var cells: Dictionary = {}
## cell_id (int) -> Array[int] of reachable neighbours (excluding progression shortcuts).
@export var connections: Dictionary = {}
## cell_id (int) -> { "to": int, "unlock_when_visited": int } progression shortcuts.
@export var blocked_shortcuts: Dictionary = {}
## Cell the player starts in on this map.
@export var spawn_cell: int = 1

@export_group("Vegetation")
## Optional per-map override of ZoneData.VEGETATION_TABLES: Territory (int) -> Array[StringName]
## of spawnable asset ids. Defines WHAT vegetation grows in each territory (the painted mask
## defines WHERE). Left empty, the map inherits ZoneData's default tables.
@export var vegetation_tables: Dictionary = {}
## Optional per-map override of ZoneData.MUSHROOM_SPAWN_TABLES: Territory (int) -> Array[StringName]
## of mushroom asset ids. Defines which signature mushroom is dropped (one per cell) into each
## territory's zones. Left empty, the map inherits ZoneData's default mushroom tables.
@export var mushroom_spawn_tables: Dictionary = {}

@export_group("NPCs")
## Optional per-map override of NPCData's spawn tables: cell_id (int) -> Array of NPC definition
## dictionaries (same shape as NPCData.NPCS entries). Defines WHICH villagers populate each zone;
## NPCSpawner decides WHERE inside the zone each one stands. Left empty, the map inherits NPCData's
## default grouping (NPCS grouped by cell).
@export var npc_spawn_tables: Dictionary = {}


## True when this definition actually carries a layout. An empty resource falls back to the
## ZoneData default rather than producing an empty world.
func has_layout() -> bool:
	return not cells.is_empty()
