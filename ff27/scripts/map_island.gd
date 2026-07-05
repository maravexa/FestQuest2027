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
## False until the ocean has baked its first depth field; flipping it lifts the loading veil onto tinted
## water (the one-time landmarks then pop in over the next frames with the island already visible — see
## _build_content_deferred). Polled by MapRouter via OverworldMap.is_content_ready.
var _content_ready: bool = false

## The circling tutorial shark swarm (see _spawn_sharks). Tracked so a ~minute timer can top the ring back
## up as sharks are slain, keeping the "fence" populated. `_shark_base_ring` / `_shark_spin` are captured at
## first spawn so replacements join the same ring, circling the same way.
var _sharks: Array[SharkCreature] = []
var _shark_base_ring: float = 0.0
var _shark_spin: float = 1.0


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
	# Crimson Cove (and its Tutorial isle) read wrong draped in vines — skip the creeping-vine pass on
	# those templates so the beach + palms stay clean.
	var template: StringName = ProceduralMapRegistry.parse_island_template(map_id)
	chunk_mgr.vines_enabled = template not in [&"crimson", &"tutorial"]
	# On the Tutorial isle the streamed grass/ferns are decorative ground cover, not [E]-pickable resources.
	chunk_mgr.flowers_decorative = template == &"tutorial"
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
	cfg.color_shallow = Color(0.20, 0.64, 0.68, 0.55)
	cfg.color_mid = Color(0.08, 0.36, 0.54, 0.88)
	cfg.color_deep = Color(0.02, 0.09, 0.24, 1.0)
	cfg.color_foam = Color(0.88, 0.97, 1.0, 0.9)
	# Y2K toon seafoam: a bright cyan-white cel-shaded surf ring at the shoreline, a few hard steps wide.
	cfg.color_seafoam = Color(0.85, 1.0, 0.98, 0.95)
	cfg.seafoam_band = 2.2
	cfg.seafoam_steps = 3
	cfg.seafoam_churn = 0.7
	# Depth ramp tuned to the (ISLAND_VSCALE=0.75) seabed so the deep ocean still reaches full deep tint
	# + full swell amplitude.
	cfg.shallow_depth = 3.0
	cfg.deep_depth = 42.0
	# Murk saturates well before "deep tint" so the shallows read clear but the mid/deep water goes
	# dark and murky — you can no longer see the seabed far out.
	cfg.murk_depth = 14.0
	# A wider foam ring + churn so the animated seafoam reliably hides the odd water/shore gap.
	cfg.foam_band = 2.6
	cfg.foam_scale = 0.28
	cfg.foam_scroll_speed = 0.6
	# Big, slow, long deep-ocean swells (calm near shore): amplitude + wavelength grow and the clock
	# slows with depth, so the deeps roll rather than chop (no boat jitter). See WaterWaves / ocean.gdshader.
	cfg.wave_amplitude = 1.1
	cfg.wave_length = 60.0
	cfg.wave_speed = 0.85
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


## Brings the island up across frames. The loading veil is gated ONLY on the ocean's first depth bake
## (now an off-thread JobSystem pass — see OceanRenderer.height_sampler), so the veil lifts onto tinted
## water as soon as that completes. The one-time landmarks (islet portals, fort + dock port, dock-side
## amenities, the moored fleet) are then placed over the following frames with the island already on
## screen, instead of building synchronously inside the veil — one boat per frame, since each Boat
## instantiates a rigged hull. Each step bails if the map was swapped out mid-build.
func _build_content_deferred() -> void:
	# The ocean surface: one camera-following plane drawn by OceanRenderer (replaces the per-chunk ocean
	# water mesh). Hand it the provider's PURE static height field as the depth sampler, so its first depth
	# bake runs off the main thread on JobSystem (the streamed spawn-ring terrain isn't sampled — the pure
	# field is — so it bakes without waiting on chunks). Set BEFORE add_child so _ready() takes that path.
	_ocean = OceanRenderer.new()
	_ocean.name = "Ocean"
	_ocean.config = _water_config
	# A PURE (x, z) -> ground sampler over the provider's static, seed-cached field, read lock-free on the
	# bake worker. Capture the seed into a LOCAL (not self._seed_value) so the lambda holds no reference to
	# this node — safe to call from the worker even if the map is mid-teardown.
	var island_seed: int = _seed_value
	_ocean.height_sampler = func(x: float, z: float) -> float:
		return IslandOceanProvider.surface_height(island_seed, x, z)
	add_child(_ocean)

	# Hold the veil only until the ocean's first depth field is baked, so it lifts onto tinted water rather
	# than the placeholder all-deep field. Everything below builds with the island already visible.
	while is_instance_valid(_ocean) and not _ocean.has_baked():
		await get_tree().process_frame
		if not is_inside_tree():
			return
	_content_ready = true

	# The tutorial island is a stranded-survivor sandbox: NONE of the fort / dock / boats / vendors / islet
	# portals below are built. Instead it gets sharks, the central fern+palm cluster, the trapdoor dungeon
	# entrance, and scattered mineable pebbles + cuttable ferns/grass.
	if _is_tutorial():
		_build_tutorial_content()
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

	# The fort and the dock port (piers only — the moored boats follow, spread over frames).
	IslandStructures.build(self, _seed_value)
	await get_tree().process_frame
	if not is_inside_tree():
		return

	# Dock-side amenities: a gold cache to open and Captain Julia, the shipwright.
	_build_dock_features()
	await get_tree().process_frame
	if not is_inside_tree():
		return

	# Moor the initial fleet + the archetype showcase, one boat per frame (each builds a rigged hull, so
	# placing them all on one frame would hitch the now-visible island).
	for step: Callable in IslandStructures.initial_mooring_steps(self, _seed_value):
		step.call()
		await get_tree().process_frame
		if not is_inside_tree():
			return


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

	# Julia + the weapons vendor sit ON the pier DECK (the shore terrain by the cove dock is too steep to
	# reach them otherwise). The deck is a flat walkable plane at deck_y; place them along its first third,
	# off to either side of the walkway, facing back toward the landing.
	var fr: Dictionary = IslandStructures._anchor_frame(anchor)
	var ds: Vector2 = fr["start"]
	var ddir: Vector2 = fr["dir"]
	var dperp: Vector2 = fr["perp"]
	var deck_y: float = fr["deck_y"]
	var face_in: float = atan2(-ddir.x, -ddir.y)   # look back down the pier toward shore
	var S: float = IslandStructures.S

	var julia: Node3D = preload("res://ff27/scenes/npc/captain_julia.tscn").instantiate() as Node3D
	add_child(julia)
	var jp: Vector2 = ds + ddir * (10.0 * S) + dperp * (-5.0 * S)
	julia.position = Vector3(jp.x, deck_y, jp.y)
	julia.rotation.y = face_in

	var vendor: WeaponsVendorStation = preload("res://ff27/scenes/terminals/weapons_vendor.tscn").instantiate() as WeaponsVendorStation
	vendor.ranged_vendor = false
	add_child(vendor)
	var vp: Vector2 = ds + ddir * (18.0 * S) + dperp * (5.0 * S)
	vendor.position = Vector3(vp.x, deck_y, vp.y)
	vendor.rotation.y = face_in

	# A second stall beside the melee blacksmith: the ranged gunsmith (bows + firearms) so the ranged
	# weapons can be bought + test-fired too. Set ranged_vendor BEFORE add_child so _ready picks the prompt.
	var rvendor: WeaponsVendorStation = preload("res://ff27/scenes/terminals/weapons_vendor.tscn").instantiate() as WeaponsVendorStation
	rvendor.ranged_vendor = true
	add_child(rvendor)
	var rvp: Vector2 = ds + ddir * (24.0 * S) + dperp * (5.0 * S)
	rvendor.position = Vector3(rvp.x, deck_y, rvp.y)
	rvendor.rotation.y = face_in


## Adds `node` under this map and seats it on the generated island surface at its XZ.
func _seat_on_surface(node: Node3D, at: Vector3) -> void:
	add_child(node)
	node.position = Vector3(at.x, IslandOceanProvider.surface_height(_seed_value, at.x, at.z), at.z)


# ── Crimson Cove Tutorial content ────────────────────────────────────────────────────────────────
## A high dungeon index for the tutorial's single trapdoor dungeon, clear of any islet dungeon indices.
const TUTORIAL_DUNGEON_INDEX: int = 90
const SEA: float = 0.0   # IslandOceanProvider.SEA_LEVEL


## True when this island id carries the tutorial template (Crimson Cove Tutorial).
func _is_tutorial() -> bool:
	return ProceduralMapRegistry.parse_island_template(map_id) == &"tutorial"


## Builds the stranded-survivor sandbox: a central dense fern + palm cluster hiding a trapdoor to a
## procedural dungeon, mineable pebbles + cuttable ferns/grass scattered over the grassy/hills band, and
## sharks patrolling the deep water so the boatless player can't simply swim away.
func _build_tutorial_content() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _seed_value * 977 + 13
	var dry_r: float = _dry_radius()
	# The first chest/barrel the castaway opens always hands out an Iron Cutlass (bp_sword_basic).
	LootContainer.arm_guaranteed_weapon(&"bp_sword_basic")
	var center: Vector3 = _find_dry_spot(dry_r * 0.35, rng)
	_build_fern_cluster(center, rng)
	_scatter_tutorial_props(rng, dry_r)
	_scatter_beach_loot(rng, dry_r)
	_spawn_sharks(rng, dry_r)


## The approximate radius (from the island origin) out to which the land is dry — probed along +X until
## the surface drops to the waterline. Bounds the scatter + the shark ring.
func _dry_radius() -> float:
	var last_dry: float = 12.0
	var r: float = 12.0
	while r < 800.0:
		if IslandOceanProvider.surface_height(_seed_value, r, 0.0) > SEA + 1.0:
			last_dry = r
		else:
			break
		r += 8.0
	return last_dry


## A dry, grassy interior spot near radius `approx_r` (above the waterline, below the bare steep summit),
## for the central cluster. Falls back to the island origin.
func _find_dry_spot(approx_r: float, rng: RandomNumberGenerator) -> Vector3:
	for _i in range(48):
		var a: float = rng.randf() * TAU
		var rr: float = approx_r * rng.randf_range(0.35, 1.0)
		var x: float = cos(a) * rr
		var z: float = sin(a) * rr
		var h: float = IslandOceanProvider.surface_height(_seed_value, x, z)
		if h > SEA + 3.0 and h < SEA + 70.0:
			return Vector3(x, h, z)
	return Vector3(0.0, IslandOceanProvider.surface_height(_seed_value, 0.0, 0.0), 0.0)


## The central dense fern cluster (overlapping ferns + a few palms) with the trapdoor at its heart and a
## return marker for the dungeon.
func _build_fern_cluster(center: Vector3, rng: RandomNumberGenerator) -> void:
	for i in range(3):
		var pa: float = TAU * float(i) / 3.0 + rng.randf()
		var po: Vector3 = Vector3(cos(pa), 0.0, sin(pa)) * rng.randf_range(2.6, 4.4)
		_spawn_tutorial_prop(&"palm_tree", center + po, rng.randf_range(0.8, 1.1))
	for _i in range(12):
		var fa: float = rng.randf() * TAU
		var fr: float = rng.randf_range(0.0, 3.0)
		var fo: Vector3 = Vector3(cos(fa), 0.0, sin(fa)) * fr
		_spawn_tutorial_prop(&"herb_marshroot", center + fo, rng.randf_range(0.9, 1.5))

	var trap: Trapdoor = Trapdoor.new()
	trap.target_dungeon_id = ProceduralMapRegistry.make_island_dungeon_id(_seed_value, TUTORIAL_DUNGEON_INDEX, &"tutorial")
	add_child(trap)
	var cy: float = IslandOceanProvider.surface_height(_seed_value, center.x, center.z)
	trap.global_position = Vector3(center.x, cy, center.z)

	var marker: Marker3D = Marker3D.new()
	marker.name = "FromDungeon%d" % TUTORIAL_DUNGEON_INDEX
	var pts: Node = get_node_or_null("SpawnPoints")
	if pts != null:
		pts.add_child(marker)
		marker.position = Vector3(center.x, cy + GROUND_CLEARANCE, center.z)


## Scatters mineable pebbles + clumped ferns / grass / bushes over the dry grassy band. The ferns and
## grass are pure scenery (decorative HarvestableFlowers — no [E] pick / no cut); the bushes chop for
## wood. Rather than an even sprinkle of loners they spawn in dense clumps of 2–8 (see _scatter_cluster),
## so the little island reads as lush, naturally-clustered ground cover rather than sparse specks.
func _scatter_tutorial_props(rng: RandomNumberGenerator, dry_r: float) -> void:
	var pebbles: Array[StringName] = [&"deco_pebble_round", &"deco_pebble_round_2", &"deco_pebble_square"]
	for _i in range(14):
		_scatter_one(pebbles[rng.randi() % pebbles.size()], rng, dry_r, 0.8, 1.4)
	var bushes: Array[StringName] = [&"bush_plain", &"bush_plain_verdant", &"bush_plain_shade", &"bush_plain_amber"]
	for _i in range(12):
		_scatter_cluster(&"herb_marshroot", rng, dry_r, 0.9, 1.5)                      # fern clumps
	for _i in range(16):
		_scatter_cluster(&"grass_tuft_meadow", rng, dry_r, 0.9, 1.6)                    # grass clumps
	for _i in range(7):
		_scatter_cluster(bushes[rng.randi() % bushes.size()], rng, dry_r, 0.8, 1.5)     # bush clumps


## The base world-space radius a scatter CLUMP packs its members into; each clump then randomises this
## tighter/looser, so the groups themselves vary in size.
const CLUSTER_SPREAD: float = 3.2


## Scatters ONE dense clump of `id`: 2–8 members packed (area-uniform) within a per-clump-varied spread
## of a dry grassy seed point, each at its own random scale — the "dense groups of 2–8 with varying
## sizes" look. Skips the clump if no dry seed point is found. Members that land on water are dropped.
func _scatter_cluster(id: StringName, rng: RandomNumberGenerator, dry_r: float, smin: float, smax: float) -> void:
	var seed_pt: Vector3 = _find_scatter_spot(rng, dry_r)
	if seed_pt == Vector3.INF:
		return
	var members: int = rng.randi_range(2, 8)                       # group size varies 2–8
	var spread: float = CLUSTER_SPREAD * rng.randf_range(0.6, 1.4)  # a tighter/looser clump each time
	for _m in range(members):
		var a: float = rng.randf() * TAU
		var d: float = spread * sqrt(rng.randf())                  # area-uniform packing within the clump
		var x: float = seed_pt.x + cos(a) * d
		var z: float = seed_pt.z + sin(a) * d
		var h: float = IslandOceanProvider.surface_height(_seed_value, x, z)
		if h > SEA + 1.5 and h < SEA + 80.0:
			_spawn_tutorial_prop(id, Vector3(x, h, z), rng.randf_range(smin, smax))


## Places one `id` at an area-uniform dry grassy point inside `dry_r` (a few attempts to dodge water).
func _scatter_one(id: StringName, rng: RandomNumberGenerator, dry_r: float, smin: float, smax: float) -> void:
	var spot: Vector3 = _find_scatter_spot(rng, dry_r)
	if spot != Vector3.INF:
		_spawn_tutorial_prop(id, spot, rng.randf_range(smin, smax))


## A dry, grassy interior point (area-uniform inside `dry_r`), or Vector3.INF after a few failed tries.
func _find_scatter_spot(rng: RandomNumberGenerator, dry_r: float) -> Vector3:
	for _attempt in range(8):
		var a: float = rng.randf() * TAU
		var rr: float = dry_r * sqrt(rng.randf())
		var x: float = cos(a) * rr
		var z: float = sin(a) * rr
		var h: float = IslandOceanProvider.surface_height(_seed_value, x, z)
		if h > SEA + 1.5 and h < SEA + 80.0:
			return Vector3(x, h, z)
	return Vector3.INF


## How far palms are sunk BELOW their ground seat so the trunk base always buries into the terrain — on
## hilly ground the base would otherwise lift off and show a floating stump.
const PALM_SINK: float = 1.2


## Dresses + seats a registry prop, stamping the harvest kind + damageable layer so palms fell and pebbles
## mine like scattered scenery. Ferns/grass (HarvestableFlower) are made DECORATIVE here (no [E] pick, no
## cut) so a field of them isn't a wheat/marshroot resource node — they're just ground cover.
func _spawn_tutorial_prop(id: StringName, at: Vector3, scale_mult: float) -> void:
	var inst: Node3D = SceneAssetRegistry.instantiate_dressed(id, scale_mult)
	if inst == null:
		return
	var entry: Dictionary = SceneAssetRegistry.get_entry(id)
	var harvest: StringName = StringName(entry.get("harvest", &""))
	if harvest != &"" and inst is CollisionObject3D:
		inst.set_meta(SceneAssetRegistry.HARVEST_KIND_META, harvest)
		(inst as CollisionObject3D).set_collision_layer_value(WorldHarvest.DAMAGEABLE_LAYER, true)
	# Ferns + grass become pure scenery (set before add_child so their _ready reads it).
	if inst is HarvestableFlower:
		(inst as HarvestableFlower).decorative = true
	add_child(inst)
	# Sink palms slightly so the trunk base clips into the ground even on the island's hills.
	var sink: float = PALM_SINK if id == &"palm_tree" else 0.0
	inst.global_position = Vector3(at.x, IslandOceanProvider.surface_height(_seed_value, at.x, at.z) - sink, at.z)
	# Mass-spawned ground cover — distance-cull it so far plants drop into the fog (scene-budget rule).
	WorldBuilder.apply_distance_culling(inst, VideoSettings.cull_range(), WorldBuilder.VEG_VISIBILITY_MARGIN)


## The circling swarm's size, and how often the ring is topped back up as sharks are slain.
const SHARK_COUNT: int = 7
const SHARK_RESPAWN_INTERVAL: float = 60.0


## Spawns the SWARM of sharks circling the island out past the shallows — the player's "fence". They orbit
## the island idly (all the same way, at seed-jittered radii so the ring reads as a loose shoal) and only
## break off to beeline the player once they SWIM out into deep water (see SharkCreature). Each shark now
## has a health bar and can be killed; a ~minute timer replaces the slain ones so the ring stays populated.
func _spawn_sharks(rng: RandomNumberGenerator, dry_r: float) -> void:
	# A third fewer than before (was 11) — the Crimson Cove tutorial swarm was too dense around the isle.
	_shark_base_ring = dry_r + 45.0
	_shark_spin = 1.0 if rng.randf() < 0.5 else -1.0   # the whole swarm circles the same way
	for i in range(SHARK_COUNT):
		var a: float = TAU * float(i) / float(SHARK_COUNT) + rng.randf_range(-0.15, 0.15)
		var ring: float = _shark_base_ring + rng.randf_range(-10.0, 14.0)
		_spawn_one_shark(a, ring)
	# Top the ring back up ~every minute so slain sharks are replaced. The timer pauses with the tree, so it
	# only counts down during active FF27 play (menus / CyberGIRL don't burn it down).
	var timer: Timer = Timer.new()
	timer.name = "SharkRespawnTimer"
	timer.wait_time = SHARK_RESPAWN_INTERVAL
	timer.autostart = true
	timer.timeout.connect(_replenish_sharks)
	add_child(timer)


## Spawns one circling shark at `angle` on a ring of radius `ring`, seated in the deep-water band, and
## tracks it in `_sharks`. Shared by the initial swarm and the periodic top-up.
func _spawn_one_shark(angle: float, ring: float) -> void:
	var x: float = cos(angle) * ring
	var z: float = sin(angle) * ring
	var surf: float = WaterSurface.base_level_at(x, z)
	var y: float = (surf - 2.5) if WaterSurface.has_water(surf) else (SEA - 2.5)
	var shark: SharkCreature = SharkCreature.new()
	add_child(shark)
	shark.global_position = Vector3(x, y, z)
	shark.patrol_center = Vector3(0.0, y, 0.0)
	shark.orbit_radius = ring
	shark.orbit_angle = angle
	shark.orbit_dir = _shark_spin
	_sharks.append(shark)


## Periodic top-up: prune sharks that have been killed + freed, then spawn fresh ones (at random new ring
## slots) up to SHARK_COUNT so the encircling fence is replenished over time.
func _replenish_sharks() -> void:
	var alive: Array[SharkCreature] = []
	for s: SharkCreature in _sharks:
		if is_instance_valid(s):
			alive.append(s)
	_sharks = alive
	var missing: int = SHARK_COUNT - _sharks.size()
	if missing <= 0:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	for i in range(missing):
		var a: float = rng.randf() * TAU
		var ring: float = _shark_base_ring + rng.randf_range(-10.0, 14.0)
		_spawn_one_shark(a, ring)


# ── Beach loot: chests + barrels scattered on the shore ──────────────────────────────────────────
## The loot table for a beach container: the item id + its quantity range. Credits are rolled separately.
## The guaranteed Iron Cutlass in the first-opened container is handled by LootContainer.
const _BEACH_LOOT_TABLE: Array[Dictionary] = [
	{"id": "wood", "min": 2, "max": 6},
	{"id": "stone", "min": 2, "max": 5},
	{"id": "coconut", "min": 1, "max": 3},
	# Musket balls — the firearm ammunition washed up on the tutorial beach (chests + barrels). Equip a
	# stack into the ammo pouch to feed a pistol/musket; the plentiful rusty rounds plus a few steel ones
	# let the castaway try out ranged combat here. See ItemDatabase AMMO items + EquipmentData.Slot.AMMO.
	{"id": "musket_ball_rusty", "min": 4, "max": 10},
	{"id": "musket_ball_steel", "min": 1, "max": 4},
]


## Scatters chests + barrels across the beach band (low, gentle ground just above the waterline), each
## with a small random loot roll. Placed on the SAME dry surface as the other props so they sit on the sand.
func _scatter_beach_loot(rng: RandomNumberGenerator, dry_r: float) -> void:
	# Doubled from 9 → 18 containers so the (now 20%-larger) tutorial beach is more richly lootable.
	for _i in range(18):
		var spot: Vector3 = _find_beach_spot(rng, dry_r)
		if spot == Vector3.INF:
			continue
		var kind: StringName = LootContainer.KIND_BARREL if rng.randf() < 0.5 else LootContainer.KIND_CHEST
		var box: LootContainer = LootContainer.new()
		box.kind = kind
		box.loot_items = _roll_beach_loot(rng)
		box.credits = rng.randi_range(15, 60) if rng.randf() < 0.65 else 0
		add_child(box)
		box.global_position = spot
		box.rotation.y = rng.randf() * TAU


## A dry, LOW beach point (surface just above the waterline) near the shore, or Vector3.INF if none found
## in a few tries. Kept low (below the grass line) so the containers wash up on the sand, not up the hills.
func _find_beach_spot(rng: RandomNumberGenerator, dry_r: float) -> Vector3:
	for _attempt in range(16):
		var a: float = rng.randf() * TAU
		var rr: float = dry_r * rng.randf_range(0.82, 1.0)   # out near the shore
		var x: float = cos(a) * rr
		var z: float = sin(a) * rr
		var h: float = IslandOceanProvider.surface_height(_seed_value, x, z)
		if h > SEA + 0.6 and h < SEA + 6.0:   # low sand band, above the water but below the grass
			return Vector3(x, h, z)
	return Vector3.INF


## Rolls 1–3 item stacks from the beach loot table (each a distinct entry).
func _roll_beach_loot(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pool: Array[Dictionary] = _BEACH_LOOT_TABLE.duplicate()
	pool.shuffle()
	var count: int = rng.randi_range(1, 3)
	for i in range(mini(count, pool.size())):
		var entry: Dictionary = pool[i]
		out.append({"item_id": entry["id"], "quantity": rng.randi_range(entry["min"], entry["max"])})
	# A chance for a rum bottle at a RANDOM fill (0 = empty) — flamespitter fuel washed up in the barrels.
	# Its item id encodes the fill; the flamespitter draws its rum units from it (see RangedConstants).
	if rng.randf() < 0.4:
		var units: int = rng.randi_range(0, RangedConstants.RUM_UNITS_FULL)
		out.append({"item_id": String(RangedConstants.rum_item_for_units(units)), "quantity": 1})
	return out
