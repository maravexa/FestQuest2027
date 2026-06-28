## IslandMap — the generated island: a finite island at the world origin ringed by an INFINITE,
## chunk-streamed ocean (shallow → blue → deep, with a real seafloor to dive). It runs on the SAME
## streaming pipeline as the endless biome map (ChunkTerrain + ChunkManager); the difference is that
## BiomeMap delegates its height/biome/water field to IslandOceanProvider while island mode is on, so
## the chunks paint the radial island + ocean instead of cellular biomes.
##
## Because the chunk mesh is built from the very height function objects are seated on, vegetation
## sits on the ground (no float) and never spawns over water — the two bugs the old finite,
## bilinear-on-flat-triangles island map had. The unique landmarks (fort, dock + moored fleet,
## Captain Julia, the gold chest, islet dungeon portals) are placed ONCE here as map-parented nodes
## seated on the provider's surface, so they persist regardless of chunk streaming.
class_name IslandMap
extends OverworldMap

const PORTAL_SCENE: PackedScene = preload("res://ff27/scenes/portal.tscn")
## Markers and portals sit a little above the surface so the player / membrane never start embedded.
const GROUND_CLEARANCE: float = 2.5
## How far each FromDungeon return marker stands from its islet portal.
const RETURN_MARKER_OFFSET: float = 10.0

## One tropical, sunny-blue fog for the WHOLE island (DayNightCycle.refresh_zone_fog reads this and
## applies it to every biome), blending the endless sea into the horizon.
const FOG_TINT: Color = Color(0.6, 1.0, 1.65)
const FOG_DENSITY_SCALE: float = 0.7

var _seed_value: int = 0
var _islet_points: Array[Vector3] = []
## The island's ocean: a wavy OCEAN-mode WaterConfig (built in _enter_tree, drawn by an OceanRenderer
## added by the deferred content build). Installed on OceanState so the swim/boat surface bobs.
var _water_config: WaterConfig = null
## The island's OceanRenderer; its first depth bake gates the loading veil (see is_content_ready).
var _ocean: OceanRenderer = null
## False until the deferred landmark build has finished AND the ocean has baked its first depth field.
## Polled by MapRouter (via OverworldMap.is_content_ready) so the veil holds until the island is shown.
var _content_ready: bool = false


## The island's uniform tropical fog (see FOG_TINT). DayNightCycle calls this.
func fog_override() -> Dictionary:
	return {"tint": FOG_TINT, "density": FOG_DENSITY_SCALE}


func _enter_tree() -> void:
	if map_id == &"" or not ProceduralMapRegistry.is_island_id(map_id):
		push_warning("IslandMap: no island map_id set — falling back to seed 0.")
		map_id = ProceduralMapRegistry.make_island_id(0)
	_seed_value = ProceduralMapRegistry.parse_seed(map_id)
	display_name = "Island #%d" % _seed_value
	# Switch BiomeMap to the radial island field BEFORE any chunk child reads the seed, so every
	# streamed chunk paints the island + ocean rather than the cellular biome map. The central-layout
	# TEMPLATE and the Map Maker's tuned knobs (peak / ocean / islands / portals) are encoded in the id.
	IslandOceanProvider.set_config(ProceduralMapRegistry.parse_island_config(map_id))
	BiomeMap.set_island_mode(true)
	# Install the island's wavy OCEAN so the swim/boat surface bobs with the swell from the first frame.
	# The visible plane is added in _ready (it needs the streamed terrain to bake its depth field). The
	# OceanRenderer replaces the old per-chunk ocean water mesh — see ChunkManager._compute_water_arrays.
	_water_config = _build_water_config()
	OceanState.set_active(_water_config)
	(get_node("ChunkTerrain") as ChunkTerrain).seed_value = _seed_value
	var chunk_mgr: ChunkManager = get_node("ChunkManager") as ChunkManager
	chunk_mgr.seed_value = _seed_value
	chunk_mgr.map_id = String(map_id)
	chunk_mgr.island_mode = true
	# The player spawns at the dock (offset from the island's origin volcano), so centre the synchronous
	# spawn chunk + preload ring there rather than at (0,0), guaranteeing ground underfoot on arrival.
	var sp: Vector3 = IslandOceanProvider.spawn_point(_seed_value)
	chunk_mgr.spawn_chunk = Vector2i(int(floor(sp.x / ChunkManager.CHUNK_SIZE)), int(floor(sp.z / ChunkManager.CHUNK_SIZE)))
	_islet_points = IslandOceanProvider.islet_points(_seed_value)
	_build_spawn_points()
	super._enter_tree()


func _exit_tree() -> void:
	# Leave island mode so a later map that reads BiomeMap (the endless biome map) isn't stuck on the
	# island field. Loading any infinite map also clears it (set_active_config), but restore it here
	# too in case the next destination is a non-chunk map.
	BiomeMap.set_island_mode(false)
	# Drop the ocean so the next (non-ocean) map's water queries return flat water and the wave clock stops.
	OceanState.clear()
	super._exit_tree()


## The island's ocean description: a wavy tropical OCEAN whose depth tint mirrors the provider's
## shallow → blue → deep rings, calm in the shallows and heavy out in the deep where rogue swells roll.
func _build_water_config() -> WaterConfig:
	var cfg: WaterConfig = WaterConfig.new()
	cfg.mode = WaterConfig.Mode.OCEAN
	cfg.sea_level = IslandOceanProvider.SEA_LEVEL
	cfg.color_shallow = Color(0.20, 0.64, 0.68, 0.58)
	cfg.color_mid = Color(0.10, 0.42, 0.60, 0.80)
	cfg.color_deep = Color(0.03, 0.14, 0.34, 0.93)
	cfg.color_foam = Color(0.88, 0.97, 1.0, 0.9)
	# Depth ramp tuned to the (ISLAND_VSCALE=0.75) seabed so the deep ocean still reaches full deep tint
	# + full swell amplitude.
	cfg.shallow_depth = 3.0
	cfg.deep_depth = 42.0
	cfg.foam_band = 1.2
	# Big, slow, long deep-ocean swells (calm near shore): amplitude + wavelength grow and the clock
	# slows with depth, so the deeps roll rather than chop (no boat jitter). See WaterWaves / ocean.gdshader.
	cfg.wave_amplitude = 1.3
	cfg.wave_length = 46.0
	cfg.wave_speed = 1.0
	cfg.deep_wave_length_mult = 2.4
	cfg.deep_wave_speed_mult = 0.6
	cfg.rogue_min_depth = 34.0
	return cfg


## Creates the SpawnPoints container in code: the default spawn on the dock, plus one return marker
## beside each islet portal. Heights come from the provider's surface (the chunk mesh matches it).
func _build_spawn_points() -> void:
	var points: Node3D = Node3D.new()
	points.name = "SpawnPoints"
	add_child(points)

	var spawn: Marker3D = Marker3D.new()
	spawn.name = "DefaultSpawn"
	spawn.position = IslandOceanProvider.spawn_point(_seed_value) + Vector3(0.0, GROUND_CLEARANCE, 0.0)
	points.add_child(spawn)
	default_spawn_path = NodePath("SpawnPoints/DefaultSpawn")

	for i in range(_islet_points.size()):
		var back: Marker3D = Marker3D.new()
		back.name = "FromDungeon%d" % i
		var beside: Vector3 = _islet_points[i] + Vector3(RETURN_MARKER_OFFSET, 0.0, 0.0)
		beside.y = IslandOceanProvider.surface_height(_seed_value, beside.x, beside.z) + GROUND_CLEARANCE
		points.add_child(back)
		back.position = beside


func _ready() -> void:
	# Moor newly-bought ships at the dock the moment they're purchased (at Captain Julia's shipyard),
	# so the player can walk out and board them without reloading the map. Cheap — connected up front.
	ShipyardManager.ship_purchased.connect(_on_ship_purchased)
	# Build the island's one-time landmarks ACROSS FRAMES (deferred, so add_child returns immediately
	# instead of running the whole build in one synchronous _ready burst that would freeze the loading
	# veil). The veil holds until is_content_ready() — this build done + the ocean's first depth bake.
	_build_content_deferred.call_deferred()


## True once the deferred landmark build has finished and the ocean has baked. Overrides OverworldMap.
func is_content_ready() -> bool:
	return _content_ready


## Builds the island's landmarks over several frames — the ocean plane, the islet dungeon portals, the
## fort + dock port, and the dock-side amenities — yielding a frame between groups so no single frame
## stalls the loading veil's spinner. Flips _content_ready once everything is placed AND the ocean has
## baked its first depth field, so MapRouter lifts the veil onto a complete, tinted island.
func _build_content_deferred() -> void:
	# The ocean surface: one camera-following plane drawn by OceanRenderer (replaces the per-chunk ocean
	# water mesh). Its depth field bakes incrementally over the next frames (see OceanRenderer); the
	# streamed spawn-ring terrain is sampled through the pure height field, so it bakes without waiting.
	_ocean = OceanRenderer.new()
	_ocean.name = "Ocean"
	_ocean.config = _water_config
	add_child(_ocean)
	await get_tree().process_frame
	# Bail if the map was swapped out mid-build (removed from the tree but not yet freed) — see WorldBuilder.
	if not is_inside_tree():
		return

	# A blue dungeon portal on each islet, routed to this seed's islet dungeons (which return to
	# FromDungeon<i> beside the portal — see DungeonMap).
	for i in range(_islet_points.size()):
		var portal: Portal = PORTAL_SCENE.instantiate() as Portal
		portal.target_map_id = ProceduralMapRegistry.make_island_dungeon_id(_seed_value, i)
		portal.target_spawn = &"DefaultSpawn"
		add_child(portal)
		portal.position = _islet_points[i] + Vector3(0.0, GROUND_CLEARANCE, 0.0)
	await get_tree().process_frame
	if not is_inside_tree():
		return

	# The fort and the dock port (with the player's already-owned fleet moored).
	IslandStructures.build(self, _seed_value)
	await get_tree().process_frame
	if not is_inside_tree():
		return

	# Dock-side amenities: a gold cache to open and Captain Julia, the shipwright.
	_build_dock_features()

	# Finally hold until the ocean's first depth field is baked, so the veil lifts onto tinted water
	# rather than the placeholder all-deep field.
	while is_instance_valid(_ocean) and not _ocean.has_baked():
		await get_tree().process_frame
	_content_ready = true


## A ship was just bought at the Shipyard — moor it in the next free pier slot (it's the newest, so
## the last index of the owned fleet).
func _on_ship_purchased(ship_id: StringName) -> void:
	IslandStructures.moor_ship_at_dock(self, _seed_value, ship_id, ShipyardManager.owned_ships().size() - 1)


## Places the gold chest and Captain Julia on dry land just inland of the dock landing, a few paces
## apart and off to the side, both seated on the generated surface.
func _build_dock_features() -> void:
	# Seat the amenities by the PRIMARY dock (Circle: the shore dock; Crimson: the North cove dock).
	var anchor: Dictionary = IslandOceanProvider.dock_anchors(_seed_value)[0]
	var dock: Vector3 = anchor["pos"]
	var outward: Vector3 = anchor["outward"]                                # unit XZ the pier extends over water
	var inland: Vector3 = -outward
	var side: Vector3 = Vector3(-outward.z, 0.0, outward.x)                 # along the shore
	var base: Vector3 = dock + inland * 16.0                                # step back onto dry land

	var chest: NormalChest = preload("res://ff27/scenes/terminals/normal_chest.tscn").instantiate() as NormalChest
	chest.save_id = "island_dock_gold_chest"
	chest.credits_reward = 55555
	_seat_on_surface(chest, base + side * -7.0)

	var julia: Node3D = preload("res://ff27/scenes/npc/captain_julia.tscn").instantiate() as Node3D
	_seat_on_surface(julia, base + side * 7.0)


## Adds `node` under this map and seats it on the generated island surface at its XZ.
func _seat_on_surface(node: Node3D, at: Vector3) -> void:
	add_child(node)
	node.position = Vector3(at.x, IslandOceanProvider.surface_height(_seed_value, at.x, at.z), at.z)
