## VegetationSuccession — generates the world's vegetation the way a real field greens
## over: a sparse wave of pioneer plants takes root first, then ~100 days of growth are
## fast-forwarded. Each simulated plant grows toward full size and keeps seeding level-1
## offspring of its own species within its cluster radius; those offspring grow up and
## seed in turn. The result is what nature actually produces — dense pockets of fully
## grown vegetation around the original pioneers, thinning into younger, sparser
## tendrils at the edges — instead of an even, ageless sprinkle.
##
## The simulation is pure data (parallel packed arrays; no nodes until WorldBuilder
## spawns the returned rows) and fully deterministic for a given seed + painted masks +
## zone profiles, so a regeneration or the next launch reproduces the exact same world.
##
## What gates a spawn (pioneer or offspring):
##   • the painted vegetation mask (probability, so painted edges thin out naturally),
##   • path corridors (the is_blocked callable),
##   • the territory's zone profile — the species must appear in the owning territory's
##     layer table, so painted zone borders stop a species' spread, and
##   • LAYER COMPETITION: each 16×16-unit bucket holds a capped number of plants per
##     layer, shared by every species in that layer. Once bushes saturate an area,
##     berry bushes can't move in (and vice versa) — first come, locally served.
##
## A plant's `cluster` value (0–1, from its zone-profile entry) sets how far its seeds
## land: 1.0 = tight thickets (berry bushes, mushroom rings), 0.0 = far-flung loners
## (big trees). The Dev Menu's Zone tab exposes it as the "Space out ↔ Cluster" slider.
##
## The vines layer (ZoneProfiles.LAYER_VINES) is skipped here — vines grow ON other
## plants, not from the ground; VineSystem handles them after the scatter is spawned.
class_name VegetationSuccession
extends RefCounted

## Simulated time: SIM_DAYS days at EVENTS_PER_DAY growth events each (matching
## VegetationGrowth's twice-per-cycle runtime cadence), batched into MACRO_STEPS
## macro-steps so the whole fast-forward costs ~20 passes instead of 200.
const SIM_DAYS: int = 100
const EVENTS_PER_DAY: int = 2
const MACRO_STEPS: int = 20
## SIM_DAYS × EVENTS_PER_DAY ÷ MACRO_STEPS — keep the four constants consistent.
const EVENTS_PER_STEP: int = 10

## Per growth event a plant has a coin-flip chance to gain one unit; per macro-step that
## is ~Binomial(EVENTS_PER_STEP, ½), approximated as a uniform 3–7 unit gain. Shared
## with the runtime ticker (VegetationGrowth reads GROWTH_CHANCE) so the fast-forward
## and live play grow at the same nominal rate.
const GROWTH_CHANCE: float = 0.5
const GROWTH_PER_STEP_MIN: int = 3
const GROWTH_PER_STEP_MAX: int = 7

## Chance per growth event that a plant seeds one level-1 offspring, per growth unit —
## bigger plants seed more. (A full-grown plant: 5 × 0.04 = 20% per event.)
const SPREAD_CHANCE_PER_UNIT: float = 0.04

## Pioneer candidate grid: sparse by design — the pioneers are the handful of first
## arrivals whose offspring build the clusters, not the final population.
const PIONEER_SPACING: float = 60.0   # world units between candidates
const PIONEER_JITTER: float = 0.45    # fraction of spacing each candidate is nudged

## Seed-spread reach, lerped by the species' cluster value: cluster 1.0 drops seeds
## within CLUSTER_RADIUS_MIN units of the parent, cluster 0.0 flings them out to
## CLUSTER_RADIUS_MAX. (Same numbers the runtime seed spread uses.)
const CLUSTER_RADIUS_MIN: float = 4.0
const CLUSTER_RADIUS_MAX: float = 40.0

## Below this painted-mask value a candidate is skipped outright (matches the old
## scatter's VEG_MASK_MIN semantics).
const MASK_MIN: float = 0.05

## Layer-competition occupancy: per BUCKET_SIZE×BUCKET_SIZE world-unit bucket, at most
## LAYER_BUCKET_CAPS[layer] plants of that layer may stand (all of the layer's species
## compete for those slots). Trees cap low (big, spaced out); grass caps high. The last
## entry is the minerals layer (rocks + ore / gem rocks) — sparse, like trees.
const BUCKET_SIZE: float = 16.0
const LAYER_BUCKET_CAPS: Array[int] = [3, 3, 9, 9, 9, 0, 12, 6, 3, 5]

## How far above the water line (toward the shore) an aquatic plant may still root, so reeds clip
## onto the bank rather than stopping dead at the waterline.
const AQUATIC_SHORE_CLIP: float = 0.5

## Hard ceiling on the simulated plant count — the scattered-vegetation share of the
## instances/map budget (mushroom placements, NPCs and vine strands sit on top). Raised
## 50% (3600 → 5400) with the vegetation-density initiative; this exceeds the old
## ≤ ~4,000 guidance, so any PR touching these numbers MUST record fresh Pause →
## Performance "Measure Scene Costs" draw-call / triangle / GPU-ms numbers.
const GLOBAL_CAP: int = 5400

## Per Terrain-Density tier (Conservative / Balanced / High) multiplier applied to GLOBAL_CAP, so the
## scattered-plant ceiling scales with the video setting — a lighter world on low-end GPUs, the full
## GLOBAL_CAP at High. High (index 2) = 1.0 keeps today's behaviour byte-identical.
const DENSITY_CAP_MULT: Array[float] = [0.444, 0.667, 1.0]

## GLOBAL_CAP scaled by the active Terrain Density tier (≈2400 / 3600 / 5400 for Conservative / Balanced /
## High). Read at the cap-enforcement points so a settings change takes effect on the next world
## (re)generation; an already-generated world keeps its plant count until it regenerates.
static func effective_global_cap() -> int:
	var tier: int = VideoSettings.terrain_density()
	var mult: float = DENSITY_CAP_MULT[clampi(tier, 0, DENSITY_CAP_MULT.size() - 1)]
	return int(round(float(GLOBAL_CAP) * mult))

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _terrain: TerrainGenerator = null
var _is_blocked: Callable
var _world: float = 0.0
## Effective plant ceiling for THIS run — GLOBAL_CAP scaled by the Terrain Density tier, sampled once
## at generate() so the whole succession honours one stable cap (and doesn't re-read the setting per seed).
var _global_cap: int = GLOBAL_CAP

## Parallel plant arrays — index identifies the plant; offspring append at the tail so
## iteration by stable index keeps the RNG stream deterministic.
var _positions: PackedVector3Array = PackedVector3Array()
var _units: PackedInt32Array = PackedInt32Array()
var _layers: PackedInt32Array = PackedInt32Array()
var _clusters: PackedFloat32Array = PackedFloat32Array()
var _species: Array = []  # StringName per plant
## Occupancy per (layer, bucket): key int -> count. The layer-competition ledger.
var _buckets: Dictionary = {}


## Runs the whole succession and returns one row per surviving plant:
##   {asset_id: StringName, layer: int, pos: Vector3, units: int}
## in creation order (pioneers first, then offspring generations). `is_blocked` is the
## path-corridor rejection test (WorldBuilder._is_on_path_corridor).
func generate(terrain: TerrainGenerator, seed_value: int, is_blocked: Callable) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if terrain == null:
		return rows
	_terrain = terrain
	_is_blocked = is_blocked
	_world = TerrainGenerator.WORLD_SIZE
	_rng.seed = seed_value
	_positions = PackedVector3Array()
	_units = PackedInt32Array()
	_layers = PackedInt32Array()
	_clusters = PackedFloat32Array()
	_species = []
	_buckets = {}
	_global_cap = effective_global_cap()

	_sow_pioneers()
	for _step in range(MACRO_STEPS):
		_macro_step()

	for i in range(_positions.size()):
		rows.append({
			"asset_id": _species[i],
			"layer": _layers[i],
			"pos": _positions[i],
			"units": _units[i],
		})
	return rows


## Phase 1 — the pioneers: a sparse jittered grid of candidates per layer, each gated by
## the painted mask, the path corridors, and its species' zone-profile density.
func _sow_pioneers() -> void:
	var steps: int = int(_world / PIONEER_SPACING)
	for layer in range(ZoneProfiles.LAYER_COUNT):
		if layer == ZoneProfiles.LAYER_VINES:
			continue
		for ix in range(steps):
			for iz in range(steps):
				var jx: float = _rng.randf_range(-1.0, 1.0) * PIONEER_SPACING * PIONEER_JITTER
				var jz: float = _rng.randf_range(-1.0, 1.0) * PIONEER_SPACING * PIONEER_JITTER
				var cx: float = (float(ix) + 0.5) * PIONEER_SPACING + jx
				var cz: float = -((float(iz) + 0.5) * PIONEER_SPACING + jz)
				if cx < 0.0 or cx > _world or cz > 0.0 or cz < -_world:
					continue
				var mask: float = _terrain.sample_vegetation(cx, cz)
				if mask <= MASK_MIN:
					continue
				var pos: Vector3 = Vector3(cx, 0.0, cz)
				if _is_blocked.call(pos):
					continue
				var territory: int = ZoneData.territory_at(pos)
				if territory < 0:
					continue
				# Water gate: land plants never spawn underwater; aquatic plants only in shallow
				# water (or just onto the shore). Skips before the species/density rolls.
				if not _water_ok(layer, territory, pos):
					continue
				var entry: Dictionary = _pick_species(ZoneProfiles.layer_entries(territory, layer))
				if entry.is_empty():
					continue
				# The mask acts as a spawn probability scaled by the species' density,
				# so painted edges and sparse species both thin out naturally.
				if _rng.randf() > mask * float(entry.get("density", 0.5)):
					continue
				if not _try_occupy(layer, pos):
					continue
				# Aquatic plants spawn full-grown so they always clear the water; old-growth biomes
				# (BiomeData.tree_mature_chance — the Ancient Forest) sow some tall trees full too.
				var units: int = 1
				if layer == ZoneProfiles.LAYER_AQUATIC:
					units = SceneAssetRegistry.GROWTH_UNITS_MAX
				elif layer == ZoneProfiles.LAYER_TALL_TREES \
						and _rng.randf() < BiomeData.tree_mature_chance(territory):
					units = SceneAssetRegistry.GROWTH_UNITS_MAX
				_append_plant(pos, units, layer, float(entry.get("cluster", 0.5)), StringName(entry.get("asset_id", &"")))


## Phase 2 — one macro-step of fast-forwarded time: every plant existing at the start of
## the step grows toward full size and rolls its seed-spread, appending any offspring at
## the array tail (they join the simulation from the next step).
func _macro_step() -> void:
	var count_at_step_start: int = _positions.size()
	for i in range(count_at_step_start):
		if _units[i] < SceneAssetRegistry.GROWTH_UNITS_MAX:
			_units[i] = mini(SceneAssetRegistry.GROWTH_UNITS_MAX,
				_units[i] + _rng.randi_range(GROWTH_PER_STEP_MIN, GROWTH_PER_STEP_MAX))
		# Expected offspring this step scales with the plant's size; the fractional part
		# resolves probabilistically so small chances still pay off over many steps.
		var expected: float = float(EVENTS_PER_STEP) * SPREAD_CHANCE_PER_UNIT * float(_units[i])
		var spawn_count: int = int(expected)
		if _rng.randf() < expected - float(spawn_count):
			spawn_count += 1
		for _n in range(spawn_count):
			if _positions.size() >= _global_cap:
				return
			_try_spawn_offspring(i)


## One seed: lands at a random angle within the parent's cluster radius and must pass
## every spawn gate (bounds, mask, paths, territory profile, layer competition).
func _try_spawn_offspring(parent: int) -> void:
	var reach: float = lerpf(CLUSTER_RADIUS_MAX, CLUSTER_RADIUS_MIN, _clusters[parent])
	var angle: float = _rng.randf() * TAU
	var dist: float = _rng.randf_range(CLUSTER_RADIUS_MIN * 0.5, reach)
	var parent_pos: Vector3 = _positions[parent]
	var pos: Vector3 = Vector3(parent_pos.x + cos(angle) * dist, 0.0, parent_pos.z + sin(angle) * dist)
	if pos.x < 0.0 or pos.x > _world or pos.z > 0.0 or pos.z < -_world:
		return
	var mask: float = _terrain.sample_vegetation(pos.x, pos.z)
	if mask <= MASK_MIN or _rng.randf() > mask:
		return
	if _is_blocked.call(pos):
		return
	var territory: int = ZoneData.territory_at(pos)
	if territory < 0:
		return
	var layer: int = _layers[parent]
	if not _water_ok(layer, territory, pos):
		return  # underwater (land) or out of the shallow band (aquatic)
	var sid: StringName = _species[parent]
	var entry: Dictionary = _entry_for(territory, layer, sid)
	if entry.is_empty():
		return  # the species doesn't belong across this border — the spread stops here
	if not _try_occupy(layer, pos):
		return  # the layer is locally saturated — competition blocks the seed
	# Aquatic offspring spawn full-grown like their pioneers so they always clear the water.
	var units: int = SceneAssetRegistry.GROWTH_UNITS_MAX if layer == ZoneProfiles.LAYER_AQUATIC else 1
	_append_plant(pos, units, layer, float(entry.get("cluster", _clusters[parent])), sid)


## Water gate shared by pioneers and offspring. Land layers are rejected where the (rendered)
## water surface covers the ground; the aquatic layer is accepted only in shallow water — rooted
## in the bed and poking above — extended a little onto the shore (AQUATIC_SHORE_CLIP) so reeds
## clip in at the bank. Finite-map only (WaterSurface resolves the festival water line).
func _water_ok(layer: int, territory: int, pos: Vector3) -> bool:
	# Rocks may sit on a riverbed/seabed — only living vegetation is kept out of the water.
	if layer == ZoneProfiles.LAYER_MINERALS:
		return true
	# Still water line (not the wave-displaced surface) — plant rooting depth must not wobble with the swell.
	var wl: float = WaterSurface.base_level_at(pos.x, pos.z)
	var has: bool = WaterSurface.has_water(wl)
	if layer == ZoneProfiles.LAYER_AQUATIC:
		if not has:
			return false
		var depth: float = wl - _terrain.get_height_at(pos.x, pos.z)
		return depth > -AQUATIC_SHORE_CLIP and depth <= BiomeData.aquatic_max_depth(territory)
	return not (has and _terrain.get_height_at(pos.x, pos.z) < wl)


## Picks one species entry from a layer table by normalised weight. Empty when the
## table is empty (nothing of this layer grows in the territory).
func _pick_species(entries: Array) -> Dictionary:
	if entries.is_empty():
		return {}
	var total: float = 0.0
	for entry: Dictionary in entries:
		total += maxf(0.0, float(entry.get("weight", 1.0)))
	if total <= 0.0:
		return {}
	var r: float = _rng.randf() * total
	for entry: Dictionary in entries:
		r -= maxf(0.0, float(entry.get("weight", 1.0)))
		if r <= 0.0:
			return entry
	return entries[entries.size() - 1]


## The entry for `asset_id` in `territory`'s `layer` table, or {} when the species is
## not part of that territory's layer.
func _entry_for(territory: int, layer: int, asset_id: StringName) -> Dictionary:
	for entry: Dictionary in ZoneProfiles.layer_entries(territory, layer):
		if StringName(entry.get("asset_id", &"")) == asset_id:
			return entry
	return {}


## Claims one occupancy slot for `layer` in the bucket under `pos`. False when the
## layer's local cap is already reached (the competition rule).
func _try_occupy(layer: int, pos: Vector3) -> bool:
	var cap: int = LAYER_BUCKET_CAPS[layer] if layer < LAYER_BUCKET_CAPS.size() else 0
	if cap <= 0:
		return false
	var key: int = _bucket_key(layer, pos)
	var count: int = int(_buckets.get(key, 0))
	if count >= cap:
		return false
	_buckets[key] = count + 1
	return true


## Stable int key for (layer, bucket-under-pos). z is negative in world space; both
## indices are offset to stay non-negative before packing.
func _bucket_key(layer: int, pos: Vector3) -> int:
	var bx: int = int(pos.x / BUCKET_SIZE)
	var bz: int = int(-pos.z / BUCKET_SIZE)
	return (layer * 1000 + bz) * 1000 + bx


func _append_plant(pos: Vector3, units: int, layer: int, cluster: float, sid: StringName) -> void:
	_positions.append(pos)
	_units.append(units)
	_layers.append(layer)
	_clusters.append(cluster)
	_species.append(sid)
