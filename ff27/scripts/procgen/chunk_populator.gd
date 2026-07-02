## ChunkPopulator — the MAIN-THREAD ambient-population fan-out for a streamed terrain chunk.
##
## Extracted verbatim from ChunkManager: the scene-instancing passes that run on the main thread
## during _finalize_chunk (they add child nodes under the chunk Node3D, so they can NOT run on a
## worker like ChunkComputeJob does). This object holds ONLY immutable-during-streaming config — the
## map seed and a shared scene-loader Callable (ChunkManager._load_scene, so the scene cache stays
## shared) — plus the pure RoadNetwork / BiomeMap / BiomeData / ZoneProfiles / WaterSurface reads and
## the SceneAssetRegistry / catalogue instancing.
##
## ChunkManager constructs one of these once (after the seed is set) and calls the per-pass entry
## points from _finalize_chunk in the SAME order as before:
##   - land chunks (infinite map):  build_portals → build_structures → build_creatures
##   - ocean chunks (island map):   build_aquatic_creatures
##
## Determinism is byte-identical to the old in-manager path: the per-chunk RNG seeding, the region-
## neighbourhood scans, the in-bounds ownership tests and the spawn order are unchanged — only the
## instance-member reads (seed_value, _load_scene) were renamed to this object's captured config.
class_name ChunkPopulator
extends RefCounted

const PORTAL_SCENE: PackedScene = preload("res://ff27/scenes/portal.tscn")
const NPC_SCENE: PackedScene = preload("res://ff27/scenes/npc/npc.tscn")

const GROUND_CLEARANCE: float = 2.5

## Biome structures (landmark buildings) — scaled up to read as a landmark and culled at a longer
## range than scatter so they stay visible across the open terrain.
const STRUCTURE_SCALE: float = 4.0
const STRUCTURE_SINK: float = 0.3            # seat the base slightly into the ground
const STRUCTURE_CULL_MULT: float = 2.2       # landmarks stay visible further out than scatter

const CREATURE_MARGIN: float = 16.0           # keep creatures clear of the chunk edge
const MAX_NPCS_PER_CHUNK: int = 2
const HORSE_CHANCE: float = 0.3               # at most one horse per chunk, this often
## Wildlife (deer/fox/stag/wolf) only spawns where the chunk's biome carries a creature spawn table
## (Highlands / Meadow). Bounded per chunk and distance-culled, like the other ambient creatures.
const MAX_WILDLIFE_PER_CHUNK: int = 2
const WILDLIFE_CHANCE: float = 0.5
const CREATURE_ATTEMPTS: int = 8
## A candidate spot is "flat enough to traverse" when the ground over this sample step rises/falls
## by less than FLAT_MAX_RISE — so creatures spawn on walkable plains, not cliffs.
const FLAT_SAMPLE_STEP: float = 3.0
const FLAT_MAX_RISE: float = 0.5
## Aquatic life (island ocean only): a few swimming creatures per ocean chunk, in deep-enough water.
const MAX_AQUATIC_PER_CHUNK: int = 3
const AQUATIC_ATTEMPTS: int = 6
const AQUATIC_MARGIN: float = 16.0
const AQUATIC_MIN_DEPTH: float = 4.0   # need at least this much water column to spawn a swimmer

## The small fish that shoal into schools rather than swimming solo.
const _SCHOOLING_FISH: Array[StringName] = [&"creature_fish", &"creature_fish_b"]
## A fish school is this many fish, packed within SCHOOL_RADIUS of the spot so they read as one shoal.
const SCHOOL_MIN: int = 4
const SCHOOL_MAX: int = 7
const SCHOOL_RADIUS: float = 4.0

## Captured config (immutable during streaming).
var _seed: int = 0
## Shared scene loader (ChunkManager._load_scene) — keeps the scene cache single-sourced with the
## manager's scatter path so a given prop/creature scene is only ever loaded once.
var _load_scene: Callable = Callable()


func _init(seed_value: int, load_scene: Callable) -> void:
	_seed = seed_value
	_load_scene = load_scene


# ── Dungeon portals ──────────────────────────────────────────────────────────────

## Drops any region portals whose position lands inside this chunk. Regions are far
## larger than chunks, so checking the chunk's region and its neighbours covers every
## portal that could fall here; the inside-bounds test keeps each portal owned by
## exactly one chunk.
func build_portals(chunk: Node3D, coords: Vector2i) -> void:
	var origin_x: float = float(coords.x) * ChunkManager.CHUNK_SIZE
	var origin_z: float = float(coords.y) * ChunkManager.CHUNK_SIZE
	var center_region: Vector2i = RoadNetwork.region_of(origin_x + ChunkManager.CHUNK_SIZE * 0.5, origin_z + ChunkManager.CHUNK_SIZE * 0.5)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var rx: int = center_region.x + dx
			var rz: int = center_region.y + dz
			var pos: Vector2 = RoadNetwork.portal_in_region(_seed, rx, rz)
			if pos == Vector2.INF:
				continue
			if pos.x < origin_x or pos.x >= origin_x + ChunkManager.CHUNK_SIZE \
					or pos.y < origin_z or pos.y >= origin_z + ChunkManager.CHUNK_SIZE:
				continue
			var portal: Portal = PORTAL_SCENE.instantiate() as Portal
			if portal == null:
				continue
			portal.target_map_id = ProceduralMapRegistry.make_infinite_dungeon_id(
				_seed, RoadNetwork.portal_dungeon_index(rx, rz))
			portal.target_spawn = &"DefaultSpawn"
			chunk.add_child(portal)
			portal.position = Vector3(pos.x,
				BiomeMap.surface_height_at(_seed, pos.x, pos.y) + GROUND_CLEARANCE, pos.y)


# ── Biome structures (landmark buildings, linked by the road web) ──────────────────

## Drops a biome's landmark structure at any road waypoint that rolls one and lands inside this
## chunk. Mirrors build_portals' region-neighbourhood scan + inside-bounds ownership test so each
## structure belongs to exactly one chunk. The structure type is drawn (weighted) from the
## structures table of the biome AT the waypoint, so it always suits its surroundings; the road
## network already connects waypoint to waypoint, so the roads run between the structures.
func build_structures(chunk: Node3D, coords: Vector2i) -> void:
	var origin_x: float = float(coords.x) * ChunkManager.CHUNK_SIZE
	var origin_z: float = float(coords.y) * ChunkManager.CHUNK_SIZE
	var center_region: Vector2i = RoadNetwork.region_of(origin_x + ChunkManager.CHUNK_SIZE * 0.5, origin_z + ChunkManager.CHUNK_SIZE * 0.5)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var rx: int = center_region.x + dx
			var rz: int = center_region.y + dz
			var pos: Vector2 = RoadNetwork.structure_in_region(_seed, rx, rz)
			if pos == Vector2.INF:
				continue
			if pos.x < origin_x or pos.x >= origin_x + ChunkManager.CHUNK_SIZE \
					or pos.y < origin_z or pos.y >= origin_z + ChunkManager.CHUNK_SIZE:
				continue
			var biome: int = BiomeMap.biome_at(_seed, pos.x, pos.y)
			var table: Array = ZoneProfiles.structures(biome)
			if table.is_empty():
				continue
			var h: float = BiomeMap.surface_height_at(_seed, pos.x, pos.y)
			# Never drop a building into a biome's surface water.
			if BiomeData.has_water(biome) and h < BiomeData.water_level(biome) * BiomeMap.active_base_scale():
				continue
			var structure_id: StringName = ZoneProfiles.pick_structure(table, RoadNetwork.structure_pick01(_seed, rx, rz))
			# Player-built structure: spawn the merged single-mesh build (no extra STRUCTURE_SCALE — it is
			# authored at real scale; its own seat_sink / cull_mult apply). Else fall through to a preset scene.
			var building: BuildingDefinition = BuildingRegistry.get_building(structure_id)
			if building != null:
				var binst: Node3D = BuildingMeshMerger.instance(building)
				if binst == null:
					continue
				binst.position = Vector3(pos.x, h - building.seat_sink, pos.y)
				binst.rotation.y = RoadNetwork.structure_angle(_seed, rx, rz)
				binst.add_to_group(ProfilerGroups.BUILDINGS)
				WorldBuilder.apply_distance_culling(binst, VideoSettings.cull_range() * building.cull_mult, WorldBuilder.VEG_VISIBILITY_MARGIN)
				VideoSettings.apply_object_shadows_to(binst)
				chunk.add_child(binst)
				continue
			var scene_path: String = ZoneProfiles.structure_scene(structure_id)
			if scene_path == "":
				continue
			var scene: PackedScene = _load_scene.call(scene_path)
			if scene == null:
				continue
			var inst: Node3D = scene.instantiate() as Node3D
			if inst == null:
				continue
			inst.position = Vector3(pos.x, h - STRUCTURE_SINK, pos.y)
			inst.rotation.y = RoadNetwork.structure_angle(_seed, rx, rz)
			inst.scale = Vector3.ONE * STRUCTURE_SCALE
			inst.add_to_group(ProfilerGroups.BUILDINGS)
			WorldBuilder.apply_distance_culling(inst, VideoSettings.cull_range() * STRUCTURE_CULL_MULT, WorldBuilder.VEG_VISIBILITY_MARGIN)
			VideoSettings.apply_object_shadows_to(inst)
			chunk.add_child(inst)


# ── Ambient creatures (wandering NPCs, horses + biome wildlife) ────────────────────

## Scatters a few wandering creatures into the chunk on flat, traversable, dry ground (off roads),
## so the endless world is populated across every biome. Deterministic per chunk; bounded to a
## couple of NPCs, at most one horse, and a little biome-gated wildlife (deer/fox/stag/wolf in
## Highlands / Meadow). Creatures are children of the chunk, so they're freed when it unloads (a
## ridden horse reparents itself onto the shell first, so a ride out of the chunk is safe). Done
## inline (not amortised) since it's only a handful of instances per chunk.
func build_creatures(chunk: Node3D, coords: Vector2i) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (_seed * 2654435761) ^ (coords.x * 40503) ^ (coords.y * 1073676287)
	var origin_x: float = float(coords.x) * ChunkManager.CHUNK_SIZE
	var origin_z: float = float(coords.y) * ChunkManager.CHUNK_SIZE
	var table: Array = NPCData.path_table()
	var creature_tables: Dictionary = ZoneData.creature_spawn_tables()
	var npcs: int = 0
	var horse_placed: bool = false
	var wildlife: int = 0
	for _i in range(CREATURE_ATTEMPTS):
		if npcs >= MAX_NPCS_PER_CHUNK and horse_placed and wildlife >= MAX_WILDLIFE_PER_CHUNK:
			break
		var x: float = origin_x + rng.randf_range(CREATURE_MARGIN, ChunkManager.CHUNK_SIZE - CREATURE_MARGIN)
		var z: float = origin_z + rng.randf_range(CREATURE_MARGIN, ChunkManager.CHUNK_SIZE - CREATURE_MARGIN)
		if not _is_flat_traversable(x, z):
			continue
		var pos: Vector3 = Vector3(x, BiomeMap.height_at(_seed, x, z), z)
		# Wildlife belongs to specific biomes (Highlands / Meadow): roll it first where the biome
		# under the spot carries a creature table, so those biomes read as alive with animals.
		var biome_table: Array = creature_tables.get(BiomeMap.biome_at(_seed, x, z), [])
		if wildlife < MAX_WILDLIFE_PER_CHUNK and not biome_table.is_empty() and rng.randf() < WILDLIFE_CHANCE:
			_spawn_creature(chunk, pos, rng, biome_table[rng.randi() % biome_table.size()])
			wildlife += 1
		elif not horse_placed and rng.randf() < HORSE_CHANCE:
			_spawn_horse(chunk, pos, rng)
			horse_placed = true
		elif npcs < MAX_NPCS_PER_CHUNK and not table.is_empty():
			_spawn_chunk_npc(chunk, pos, table[rng.randi() % table.size()])
			npcs += 1


## True when (x, z) is off-road, above any biome water line, and flat enough in all four directions
## to be walkable ground (so creatures don't spawn on cliffs, roads, or in lakes).
func _is_flat_traversable(x: float, z: float) -> bool:
	if RoadNetwork.path_mask_at(_seed, x, z) > 0.05:
		return false
	var biome: int = BiomeMap.biome_at(_seed, x, z)
	var h: float = BiomeMap.height_at(_seed, x, z)
	if BiomeData.has_water(biome) and h < BiomeData.water_level(biome) * BiomeMap.active_base_scale():
		return false
	for off: Vector2 in [Vector2(FLAT_SAMPLE_STEP, 0.0), Vector2(-FLAT_SAMPLE_STEP, 0.0),
			Vector2(0.0, FLAT_SAMPLE_STEP), Vector2(0.0, -FLAT_SAMPLE_STEP)]:
		var hn: float = BiomeMap.height_at(_seed, x + off.x, z + off.y)
		if absf(hn - h) / FLAT_SAMPLE_STEP > FLAT_MAX_RISE:
			return false
	return true


func _spawn_horse(chunk: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> void:
	# 50/50 white / brown — the two new horse GLB models, dressed via the shared "model" seam.
	var horse_id: StringName = &"creature_horse_white" if rng.randf() < 0.5 else &"creature_horse_brown"
	var horse: Node3D = _instantiate_creature(horse_id)
	if horse == null:
		return
	horse.position = pos
	horse.rotation.y = rng.randf() * TAU
	chunk.add_child(horse)
	WorldBuilder.apply_distance_culling(horse, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(horse)


## Spawns one wandering, animated wildlife creature (deer/fox/stag/wolf) of the given catalogue id,
## dressed + animated like the dev-menu placements. Child of the chunk (freed on unload), like the
## NPCs and horses.
func _spawn_creature(chunk: Node3D, pos: Vector3, rng: RandomNumberGenerator, asset_id: StringName) -> void:
	var creature: Node3D = _instantiate_creature(asset_id)
	if creature == null:
		return
	creature.position = pos
	creature.rotation.y = rng.randf() * TAU
	chunk.add_child(creature)
	WorldBuilder.apply_distance_culling(creature, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(creature)


## Instantiates a creature/horse catalogue asset and dresses its GLB through the shared "model" seam
## (ModelMeshBuilder), so the streamed animal shows + animates the same art as the dev-menu
## placements. Returns null on a bad id / unloadable scene. The Creature / Horse script is kept, so
## _ready finds the dressed "Model" and animates it.
func _instantiate_creature(asset_id: StringName) -> Node3D:
	var entry: Dictionary = SceneAssetRegistry.get_entry(asset_id)
	if entry.is_empty() or not entry.has("scene"):
		return null
	var scene: PackedScene = _load_scene.call(String(entry.scene))
	if scene == null:
		return null
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return null
	inst.scale = Vector3.ONE * float(entry.get("scale", 1.0))
	ModelMeshBuilder.dress(inst, entry)
	return inst


## Seeds a few swimming marine creatures into an island OCEAN chunk: at deterministic spots with enough
## water column, picks a depth-appropriate species and drops it mid-water with a SwimMover. Mirrors
## build_creatures' bounded, deterministic, per-chunk pattern (so the sea is alive but cheap).
func build_aquatic_creatures(chunk: Node3D, coords: Vector2i) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (_seed * 2246822519) ^ (coords.x * 3266489917) ^ (coords.y * 668265263)
	var origin_x: float = float(coords.x) * ChunkManager.CHUNK_SIZE
	var origin_z: float = float(coords.y) * ChunkManager.CHUNK_SIZE
	var placed: int = 0
	for _i in range(AQUATIC_ATTEMPTS):
		if placed >= MAX_AQUATIC_PER_CHUNK:
			break
		var x: float = origin_x + rng.randf_range(AQUATIC_MARGIN, ChunkManager.CHUNK_SIZE - AQUATIC_MARGIN)
		var z: float = origin_z + rng.randf_range(AQUATIC_MARGIN, ChunkManager.CHUNK_SIZE - AQUATIC_MARGIN)
		var surf: float = WaterSurface.base_level_at(x, z)
		if not WaterSurface.has_water(surf):
			continue
		var seabed: float = BiomeMap.height_at(_seed, x, z)
		if surf - seabed < AQUATIC_MIN_DEPTH:
			continue
		var asset_id: StringName = _aquatic_pick(BiomeMap.biome_at(_seed, x, z), rng)
		if asset_id == &"":
			continue
		_spawn_aquatic(chunk, x, z, surf, seabed, rng, asset_id)
		placed += 1


## The aquatic species table for an ocean biome (fish/manta in the shallows + cove, dolphin/shark in the
## blue, whale/shark in the deep), or &"" for a non-ocean biome.
func _aquatic_pick(biome: int, rng: RandomNumberGenerator) -> StringName:
	var table: Array = []
	match biome:
		ZoneData.Territory.SHALLOW_OCEAN, ZoneData.Territory.LAGOON:
			table = [&"creature_fish", &"creature_fish_b", &"creature_manta"]
		ZoneData.Territory.OCEAN:
			table = [&"creature_dolphin", &"creature_fish", &"creature_shark", &"creature_manta"]
		ZoneData.Territory.DEEP_OCEAN:
			table = [&"creature_shark", &"creature_whale", &"creature_dolphin"]
		_:
			return &""
	return table[rng.randi() % table.size()]


## Drops one swimmer mid-water at (x, z) and attaches a SwimMover (bigger animals roam wider + faster).
## The little fish instead spawn as a tight SCHOOL (a small cluster milling together).
func _spawn_aquatic(chunk: Node3D, x: float, z: float, surf: float, seabed: float,
		rng: RandomNumberGenerator, asset_id: StringName) -> void:
	if asset_id in _SCHOOLING_FISH:
		_spawn_fish_school(chunk, x, z, surf, seabed, rng, asset_id)
		return
	var creature: Node3D = _instantiate_creature(asset_id)
	if creature == null:
		return
	var lo: float = seabed + 1.5
	var hi: float = surf - 1.5
	creature.position = Vector3(x, lerpf(lo, hi, rng.randf_range(0.3, 0.85)), z)
	creature.rotation.y = rng.randf() * TAU
	chunk.add_child(creature)
	WorldBuilder.apply_distance_culling(creature, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(creature)
	var big: bool = asset_id == &"creature_whale" or asset_id == &"creature_shark"
	SwimMover.attach(creature, 90.0 if big else 55.0, 1.6 if big else 1.0)


## Spawns a shoal of `asset_id` fish packed around (x, z): each fish sits within SCHOOL_RADIUS of the
## centre with a tight SwimMover home, so they mill together as one school instead of scattering.
func _spawn_fish_school(chunk: Node3D, x: float, z: float, surf: float, seabed: float,
		rng: RandomNumberGenerator, asset_id: StringName) -> void:
	var count: int = rng.randi_range(SCHOOL_MIN, SCHOOL_MAX)
	var lo: float = seabed + 1.5
	var hi: float = surf - 1.5
	var band_y: float = lerpf(lo, hi, rng.randf_range(0.3, 0.8))   # the school shares a depth band
	for _f in range(count):
		var fish: Node3D = _instantiate_creature(asset_id)
		if fish == null:
			continue
		var off: Vector2 = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * SCHOOL_RADIUS
		var fy: float = clampf(band_y + rng.randf_range(-1.0, 1.0), lo, hi)
		fish.position = Vector3(x + off.x, fy, z + off.y)
		fish.rotation.y = rng.randf() * TAU
		chunk.add_child(fish)
		WorldBuilder.apply_distance_culling(fish, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
		VideoSettings.apply_object_shadows_to(fish)
		SwimMover.attach(fish, 14.0, 1.0)   # tight home radius keeps the shoal together


## Spawns and configures one wandering villager from a path-table entry (id/name/guild/barks). Props
## are set before add_child so NPCInteractable._ready tints it to its guild; a WanderMover is added
## after it enters the tree so it strolls.
func _spawn_chunk_npc(chunk: Node3D, pos: Vector3, def: Dictionary) -> void:
	var npc: Node3D = NPC_SCENE.instantiate() as Node3D
	if npc == null:
		return
	npc.npc_id = String(def.get("id", ""))
	npc.npc_name = String(def.get("name", ""))
	npc.guild = def.get("guild", ZoneData.Guild.SHADOW_LEGION)
	npc.barks = PackedStringArray(def.get("barks", []))
	npc.position = pos
	npc.add_to_group(ProfilerGroups.NPCS)
	chunk.add_child(npc)
	WorldBuilder.apply_distance_culling(npc, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(npc)
	var mesh_root: Node3D = npc.get_node_or_null("MeshRoot") as Node3D
	WanderMover.attach(npc, mesh_root, 14.0, 1.1)
