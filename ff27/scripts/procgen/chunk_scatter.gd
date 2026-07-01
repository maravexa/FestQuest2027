## ChunkScatter — the deterministic per-chunk stand-in for the finite map's global
## succession simulation (VegetationSuccession), which cannot chunk: its offspring
## cross chunk borders and its RNG stream spans the whole map. Instead each chunk
## scatters independently from a hash of (seed, chunk coords), emulating what ~100
## fast-forwarded days of succession PRODUCE — mature-biased growth levels and patchy,
## clustered stands — rather than simulating them.
##
## Per layer, a jittered candidate grid is gated by:
##   • the road mask (nothing — vegetation OR ores/gems — spawns on paths),
##   • the biome owning the candidate (ZoneProfiles.layer_entries spawn tables, the
##     same tables the finite map uses — including each biome's minerals layer),
##   • a per-species low-frequency "patch" noise standing in for succession's seed
##     clustering (the species' cluster value tightens the patches), and
##   • the species' density as a spawn probability.
## Growth units draw mature-biased (the world has been growing a while); the Ancient
## Forest's tree_mature_chance forces its share of level-10 tall trees. Urban biomes
## (City) additionally scatter sparse street props.
##
## Rows are pure data; ChunkManager spawns them. A per-chunk cap keeps the live total
## across all loaded chunks inside the scattered-instance budget.
class_name ChunkScatter

## Hard per-chunk row cap: ≈ 25 loaded chunks × this ≤ the scatter budget. Raised from 140
## to make room for the ~5× denser minerals layer (see LAYER_SPACINGS) — since minerals
## scatter LAST, a tighter cap would have simply trimmed the extra rocks back off. Every
## scattered instance is distance-culled at VEG range, so the per-frame draw cost is bounded
## by the cull radius, not this total. (Re-run Pause → Performance → Measure Scene Costs.)
const CHUNK_CAP: int = 220
## Per Terrain-Density tier (Conservative / Balanced / High) multiplier applied to CHUNK_CAP, so the live
## scattered-instance total across loaded chunks scales with the video setting. High (index 2) = 1.0 keeps
## today's behaviour byte-identical; Low / Balanced thin the per-chunk stands for weaker GPUs.
const DENSITY_CAP_MULT: Array[float] = [0.5, 0.75, 1.0]
## Candidate-grid spacing (world units) per scatter layer, index = ZoneProfiles.LAYER_*.
## Vines are 0 (grown between hosts afterwards, not ground-scattered). The minerals layer
## (index 8) drops from 26 → 12 so its candidate grid is ~4.7× denser — "5× as many rocks".
## The aquatic layer (index 9) scatters reeds/cattails on shallow water beds.
const LAYER_SPACINGS: Array[float] = [24.0, 28.0, 14.0, 18.0, 18.0, 0.0, 12.0, 36.0, 12.0, 14.0]
## Island palms are the dominant canopy and were too sparse: the tall-tree grid tightens to ~3× the candidate
## count on ISLAND maps only (24 → 14; ≈ (24/14)² ≈ 2.9×). The infinite map's forests keep the 24.0 spacing.
const ISLAND_TALL_TREE_SPACING: float = 14.0
## How far above the water line (toward the shore) an aquatic plant may still root.
const AQUATIC_SHORE_CLIP: float = 0.5
## Candidates jitter by this fraction of their grid spacing.
const JITTER: float = 0.45
## Road coverage above this rejects a candidate (matches the succession MASK_MIN idea).
const PATH_MASK_MAX: float = 0.05
## Patch noise: a candidate inside a patch (noise above threshold) spawns at the
## species' full density; outside it only a thin loner chance survives.
const PATCH_THRESHOLD: float = 0.55
const LONER_CHANCE_SCALE: float = 0.15
## Patch size by cluster value: cluster 1.0 = tight thickets, 0.0 = broad drifts.
const PATCH_SIZE_NEAR: float = 18.0
const PATCH_SIZE_FAR: float = 60.0

## Urban street props for urban biomes (City): sparse, fixed-size, non-harvestable.
const URBAN_PROPS: Array[StringName] = [&"lantern_post", &"barrel", &"bench", &"market_stall"]
const URBAN_SPACING: float = 30.0
const URBAN_CHANCE: float = 0.22
## Layer tag for urban prop rows (no growth, no harvest — plain decor).
const LAYER_URBAN_PROP: int = -1

## Per-species patch-noise cache (seed × species → FastNoiseLite).
static var _patch_noise: Dictionary = {}
## Guards the lazy patch-noise cache. generate() now runs on multiple STREAMING workers (JobSystem),
## so the get-or-create of a cached FastNoiseLite must be single-flighted. The actual noise sampling
## (get_noise_2d) stays outside the lock — it only READS the immutable noise config, which is safe
## to do concurrently — so the lock is held only for the fast dictionary lookup/insert.
static var _patch_mutex: Mutex = Mutex.new()


## CHUNK_CAP scaled by the active Terrain Density tier (≈110 / 165 / 220 for Conservative / Balanced /
## High). Read once per chunk in generate(), so a settings change takes effect as new chunks stream in;
## chunks already streamed keep their instance count until they cycle out and regenerate.
static func effective_chunk_cap() -> int:
	var tier: int = VideoSettings.terrain_density()
	var mult: float = DENSITY_CAP_MULT[clampi(tier, 0, DENSITY_CAP_MULT.size() - 1)]
	return int(round(float(CHUNK_CAP) * mult))


## Generates the scatter rows for chunk (cx, cz) of `chunk_size` world units:
##   {asset_id: StringName, layer: int, pos: Vector3 (y = 0), units: int}
## Deterministic for (seed_value, cx, cz); rows never depend on neighbouring chunks.
static func generate(seed_value: int, cx: int, cz: int, chunk_size: float) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (seed_value * 73856093) ^ (cx * 19349663) ^ (cz * 83492791)
	var origin_x: float = float(cx) * chunk_size
	var origin_z: float = float(cz) * chunk_size
	# Effective per-chunk cap for this quality tier — sampled once so the whole chunk uses one stable cap.
	var cap: int = effective_chunk_cap()

	for layer in range(ZoneProfiles.LAYER_COUNT):
		if layer == ZoneProfiles.LAYER_VINES:
			continue
		var spacing: float = LAYER_SPACINGS[layer] if layer < LAYER_SPACINGS.size() else 0.0
		# ~3× denser palms on island maps (the dominant island canopy); the infinite map's forests are unchanged.
		if layer == ZoneProfiles.LAYER_TALL_TREES and BiomeMap.is_island_mode():
			spacing = ISLAND_TALL_TREE_SPACING
		if spacing <= 0.0:
			continue
		var steps: int = int(chunk_size / spacing)
		for ix in range(steps):
			for iz in range(steps):
				if rows.size() >= cap:
					return rows
				var x: float = origin_x + (float(ix) + 0.5) * spacing + rng.randf_range(-1.0, 1.0) * spacing * JITTER
				var z: float = origin_z + (float(iz) + 0.5) * spacing + rng.randf_range(-1.0, 1.0) * spacing * JITTER
				# Nothing spawns on the roads — vegetation and minerals alike.
				if RoadNetwork.path_mask_at(seed_value, x, z) > PATH_MASK_MAX:
					continue
				var biome: int = BiomeMap.biome_at(seed_value, x, z)
				# Water gate: land layers never spawn underwater; the aquatic layer only in the
				# shallow band (rooted in the bed, poking above). Pure + worker-safe.
				if not _water_ok(seed_value, layer, biome, x, z):
					continue
				var entry: Dictionary = _pick_species(rng, ZoneProfiles.layer_entries(biome, layer))
				if entry.is_empty():
					continue
				var sid: StringName = StringName(entry.get("asset_id", &""))
				var density: float = float(entry.get("density", 0.5))
				var cluster: float = float(entry.get("cluster", 0.5))
				# Patchiness stands in for succession clustering: dense inside a
				# species' patches, the odd loner outside them.
				var inside_patch: bool = _patch_value(seed_value, sid, cluster, x, z) > PATCH_THRESHOLD
				var chance: float = density if inside_patch else density * LONER_CHANCE_SCALE
				if rng.randf() > chance:
					continue
				rows.append({
					"asset_id": sid,
					"layer": layer,
					"pos": Vector3(x, 0.0, z),
					"units": _roll_units(rng, layer, biome),
				})

	_append_urban_props(rows, rng, seed_value, origin_x, origin_z, chunk_size, cap)
	return rows


## Mature-biased growth roll (the best of two draws ≈ what the fast-forward produces),
## with the biome's tree_mature_chance forcing fully grown tall trees (Ancient Forest).
static func _roll_units(rng: RandomNumberGenerator, layer: int, biome: int) -> int:
	# Aquatic plants spawn full-grown so a rooted reed always clears the shallow water.
	if layer == ZoneProfiles.LAYER_AQUATIC:
		return SceneAssetRegistry.GROWTH_UNITS_MAX
	if layer == ZoneProfiles.LAYER_TALL_TREES \
			and rng.randf() < BiomeData.tree_mature_chance(biome):
		return SceneAssetRegistry.GROWTH_UNITS_MAX
	# Island palms (tall trees on the island map): a BELL distribution centred on the mid levels — the mean
	# of three uniform draws (central-limit) clusters around level 5–6, with only a small chance of a
	# level-1 sapling or a level-10 giant (all three draws must land high/low). Replaces the old best-of-
	# three MAX roll that skewed almost everything to full height, which read as a forest of max-level palms.
	if layer == ZoneProfiles.LAYER_TALL_TREES and BiomeMap.is_island_mode():
		var pa: int = rng.randi_range(SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
		var pb: int = rng.randi_range(SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
		var pc: int = rng.randi_range(SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
		return clampi(int(round(float(pa + pb + pc) / 3.0)),
				SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
	# Best-of-THREE draws (was two): pushes the distribution higher so more trees reach full / near-full
	# height — more towering max-level trees standing among the mixed younger ones — while a low triple
	# still lands the occasional sapling, so the per-stand size spread (the "variety") widens, not flattens.
	var a: int = rng.randi_range(SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
	var b: int = rng.randi_range(SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
	var c: int = rng.randi_range(SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
	return maxi(a, maxi(b, c))


## Water gate (pure, worker-safe). Rocks may sit on a riverbed/seabed; other land layers are kept
## out of the water; the aquatic layer is allowed only in the shallow band (extended a little onto
## the shore). Reads the blended BiomeMap.water_level_at — the surface the water meshes use.
static func _water_ok(seed_value: int, layer: int, biome: int, x: float, z: float) -> bool:
	if layer == ZoneProfiles.LAYER_MINERALS:
		return true
	var wl: float = BiomeMap.water_level_at(seed_value, x, z)
	var has: bool = WaterSurface.has_water(wl)
	if layer == ZoneProfiles.LAYER_AQUATIC:
		if not has:
			return false
		var depth: float = wl - BiomeMap.surface_height_at(seed_value, x, z)
		return depth > -AQUATIC_SHORE_CLIP and depth <= BiomeData.aquatic_max_depth(biome)
	return not (has and BiomeMap.surface_height_at(seed_value, x, z) < wl)


## Weighted species pick from a layer table ({} when the table is empty) — the same
## normalised-weight selection the succession sim uses.
static func _pick_species(rng: RandomNumberGenerator, entries: Array) -> Dictionary:
	if entries.is_empty():
		return {}
	var total: float = 0.0
	for entry: Dictionary in entries:
		total += maxf(0.0, float(entry.get("weight", 1.0)))
	if total <= 0.0:
		return {}
	var r: float = rng.randf() * total
	for entry: Dictionary in entries:
		r -= maxf(0.0, float(entry.get("weight", 1.0)))
		if r <= 0.0:
			return entry
	return entries[entries.size() - 1]


## The species' patch-noise value (0–1) at (x, z). One cached noise per species; the
## species' cluster value sets the patch size (frequency), so berry thickets clump
## tight while lone trees drift over broad patches.
static func _patch_value(seed_value: int, sid: StringName, cluster: float, x: float, z: float) -> float:
	var key: String = "%d_%s" % [seed_value, String(sid)]
	_patch_mutex.lock()
	var noise: FastNoiseLite = _patch_noise.get(key)
	if noise == null:
		noise = FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		noise.seed = seed_value ^ String(sid).hash()
		noise.frequency = 1.0 / lerpf(PATCH_SIZE_FAR, PATCH_SIZE_NEAR, clampf(cluster, 0.0, 1.0))
		_patch_noise[key] = noise
	_patch_mutex.unlock()
	return noise.get_noise_2d(x, z) * 0.5 + 0.5


## Sparse street props for urban biomes (the City's "sparse urban patches"): a coarse
## jittered grid, skipping roads, only where the candidate lands in an urban biome.
static func _append_urban_props(rows: Array[Dictionary], rng: RandomNumberGenerator,
		seed_value: int, origin_x: float, origin_z: float, chunk_size: float, cap: int) -> void:
	var steps: int = int(chunk_size / URBAN_SPACING)
	for ix in range(steps):
		for iz in range(steps):
			if rows.size() >= cap:
				return
			var x: float = origin_x + (float(ix) + 0.5) * URBAN_SPACING + rng.randf_range(-1.0, 1.0) * URBAN_SPACING * JITTER
			var z: float = origin_z + (float(iz) + 0.5) * URBAN_SPACING + rng.randf_range(-1.0, 1.0) * URBAN_SPACING * JITTER
			var roll: float = rng.randf()
			var pick: int = rng.randi() % URBAN_PROPS.size()
			if roll > URBAN_CHANCE:
				continue
			if RoadNetwork.path_mask_at(seed_value, x, z) > PATH_MASK_MAX:
				continue
			var biome: int = BiomeMap.biome_at(seed_value, x, z)
			if not bool(BiomeData.params(biome).get("urban", false)):
				continue
			rows.append({
				"asset_id": URBAN_PROPS[pick],
				"layer": LAYER_URBAN_PROP,
				"pos": Vector3(x, 0.0, z),
				"units": 2,
			})
