## IslandMapGenerator — deterministic authoring for the "Island Map" test.
##
## Produces the same two data structures the hand-authoring workflow edits (a MapDefinition +
## a BuildLayout), exactly like MapGenerator does for the procedural overworld — so the island
## flows through the proven finite-map pipeline (MapRouter → ProceduralMap-style scene →
## BuildModeController._restore_layout applies the layout) with no parallel format.
##
## The world is one big island in the centre of a square sea, ringed by a sandy BEACH, with
## four inland quadrants:
##   • VOLCANO — a tall cone with a crater, in one quadrant,
##   • HILLS   — rolling green hills, in another,
##   • LAGOON  — a turquoise basin (water below sea level, ringed by beach), in the third,
##   • the FORT cluster — a stone fort inland, with the shoreline split into a smooth BEACH
##     half and a DOCKS half (the port), in the fourth.
## Tiny seeded islets dot the surrounding ocean; the island map scene drops a blue dungeon
## portal on each. The seed rotates which compass direction each quadrant faces and scatters
## the islets, so every seed is a fresh island while the structure stays fixed.
##
## Everything is static and derived purely from the integer seed, so the same seed reproduces
## the same island across sessions and save/load (the seed travels in the map id; see
## ProceduralMapRegistry). The biome layout is baked into the BuildLayout's per-vertex
## territory_mask — NOT the 3×3 cell grid — so fog, water and the palm/shrub scatter all follow
## the radial-ring-plus-quadrant shape rather than a bilinear blend.
class_name IslandMapGenerator


# ── Scale presets ─────────────────────────────────────────────────────────────────────────
## The island's size is a PRESET, so the same generator serves two very different maps:
##   • CAMPAIGN (active) — a compact 1× island you cross on foot, the size the FF27 campaign wants.
##   • XL — a 5×-larger world with a taller, more dramatic volcano, preserved for a future
##     procedurally-generated SURVIVAL island map (a vast island to explore and live off).
## The horizontal world size and the volcano's vertical drama scale together as the preset, so the
## island keeps its shape (never a thin spike) at any size; the gentle base relief — plateau, hills,
## lagoon, fort rise, shore, seabed, islets — stays at human scale (VSCALE 1.0) and reads well at
## either preset. To switch the whole island to XL, set the two ACTIVE constants to their _XL values.
const WORLD_MULT_CAMPAIGN: float = 1.0
const WORLD_MULT_XL: float = 5.0          # big survival island — preserved preset
const VOLC_VSCALE_CAMPAIGN: float = 1.0   # rim 200 — the original, climbable campaign volcano
const VOLC_VSCALE_XL: float = 2.5         # rim 500 — a dramatic survival-island cone

## ── Active preset: CAMPAIGN. Flip these two to the _XL values for the survival island map. ──
## Horizontal world multiplier. MapRouter sets TerrainGenerator.WORLD_SIZE = DEFAULT × this for
## island maps, and every horizontal radius/length below carries it (via HS), so the island scales
## with the world box and fills it the same way at any preset.
const ISLAND_WORLD_MULT: float = WORLD_MULT_CAMPAIGN
## Vertical scale for the volcano cone only (kept separate so the volcano can stay a landmark while
## the rest of the relief stays gentle). Scales with the preset alongside the footprint.
const VOLC_VSCALE: float = VOLC_VSCALE_CAMPAIGN

## Horizontal scale — alias of ISLAND_WORLD_MULT, multiplied into every horizontal radius/length.
const HS: float = ISLAND_WORLD_MULT
## Vertical scale for the island's gentle relief. 1.0 = authored human scale (the player reads as a
## person, not an ant), the same at both presets.
const VSCALE: float = 1.0

# ── Sea & radial geometry (world units; world is WORLD_SIZE square, origin NW corner) ──
const SEA_LEVEL: float = 0.0
## How far above the sea a vertex must sit to count as dry land (the wet-sand band below this
## is ocean territory, so the shoreline floods cleanly with no gap at the waterline).
const SHORE_MARGIN: float = 1.5 * VSCALE
## Vegetation only roots above this height (a little above the wet-sand band): nothing grows at
## or below the waterline, so the bilinear mask can't bleed a palm onto the submerged shelf and
## leave it "floating" in the sea. See _compose_veg. (With heights back at human scale and the
## slopes now gentle, the bilinear-sample vs flat-triangle gap that floated plants on the old steep
## cliffs all but vanishes, so plants pin cleanly to the surface.)
const VEG_DRY_MIN: float = SHORE_MARGIN + 0.5 * VSCALE
## The island interior's ground level; the quadrant biomes deform up/down from here.
const PLATEAU_H: float = 14.0 * VSCALE
## Height at the waterline edge of the beach ramp.
const SHORE_EDGE_H: float = 1.0 * VSCALE
const OCEAN_FLOOR: float = -55.0 * VSCALE
## Radius (from world centre) where the perimeter beach ring begins (inside = a quadrant biome).
const R_BEACH_INNER: float = 380.0 * HS
## Approximate waterline radius (the beach ramps down to the sea here).
const R_SHORE: float = 470.0 * HS
## Radius where the seabed reaches the ocean floor.
const R_DEEP: float = 560.0 * HS
## Quadrant biome shaping is full inside BIOME_FADE_IN and gone past BIOME_FADE_OUT, so the beach
## ring and shoreline stay smooth regardless of which quadrant they border. The band is WIDE (fade
## begins well inland) so the hills and volcano rise gradually out of the beach toward the centre
## rather than jumping up at the coast — the gentle, gradual slope from beach to the central biomes.
const BIOME_FADE_IN: float = 180.0 * HS
const BIOME_FADE_OUT: float = 380.0 * HS
## Distance from the world centre to each quadrant's shaping centroid.
const CENTROID_R: float = 210.0 * HS
## Amplitude of the low-frequency coastline warp (makes the shore irregular, not a circle).
const COAST_WARP: float = 38.0 * HS

# ── Per-quadrant shaping (radii/lengths carry HS; heights carry VSCALE / VOLC_VSCALE) ───
const VOLC_RADIUS: float = 220.0 * HS
const CRATER_R: float = 55.0 * HS
const VOLC_RIM_H: float = 200.0 * VOLC_VSCALE
const CRATER_DEPTH: float = 70.0 * VOLC_VSCALE
## Above this height a volcano vertex is bare rock (no palms/shrubs).
const VOLC_VEG_MAX_H: float = 120.0 * VOLC_VSCALE
const HILLS_RADIUS: float = 235.0 * HS
const HILLS_AMP: float = 55.0 * VSCALE
const LAGOON_RADIUS: float = 175.0 * HS
const LAGOON_DEPTH: float = 34.0 * VSCALE
const FORT_RADIUS: float = 120.0 * HS
const FORT_RISE: float = 10.0 * VSCALE
## Vegetation is cleared inside this radius of the fort centroid so palms don't grow through it.
## Scales with the island footprint (HS) to clear the fort structure — see IslandStructures.
const FORT_CLEAR_R: float = 46.0 * HS

# ── Painted dock roads ───────────────────────────────────────────────────────────────────
## A packed-earth road from the dock landing to the fort and to the hills, baked FLAT into the
## ground paint (and cleared of vegetation) — not raised slab steps. Mirrors how the procedural
## maps paint their path corridors, so the road reads as part of the terrain the player walks on.
const PATH_HALF_WIDTH: float = 28.0 * HS
const PATH_COLOR: Color = Color(0.55, 0.45, 0.3)   # packed-earth brown
const PATH_PAINT_STRENGTH: float = 0.85            # how strongly the road colour overrides the biome

# ── Scattered islets (the boat-only dungeon islands) ──────────────────────────────────
const ISLE_MIN: int = 4
const ISLE_VAR: int = 3            # count = ISLE_MIN .. ISLE_MIN + ISLE_VAR - 1
const ISLE_H: float = 5.0 * VSCALE
const ISLE_R_MIN: float = 38.0 * HS
const ISLE_R_MAX: float = 52.0 * HS
const ISLE_RING_MIN: float = 540.0 * HS
const ISLE_RING_MAX: float = 650.0 * HS
const ISLE_SPACING: float = 150.0 * HS  # min distance between islet centres
const ISLE_EDGE_MARGIN: float = 60.0 * HS

# ── Quadrant slots (the seed rotates which compass direction is slot 0) ────────────────
const VOLC_SECTOR: int = 0
const HILLS_SECTOR: int = 1
const LAGOON_SECTOR: int = 2
const FORT_SECTOR: int = 3
## Mid-angle (within the fort sector) of the docks half / the spawn, in radians (67.5° =
## the centre of the second, dock-port, half of the 90° fort sector).
const DOCKS_HALF_MID: float = 1.1780972450961724

const _SALT_ISLES: int = 31


# ── Public: the two authored data structures ──────────────────────────────────────────

## The 3×3 cell grid for an island seed. Every cell is flat (elevation 0) sandy BEACH — the
## real per-vertex biomes live in the layout's territory mask, so the cells only supply a sane
## fallback and the HUD's zone vocabulary. map_id is left blank for the caller to stamp.
static func build_island_definition(seed_value: int) -> MapDefinition:
	var def: MapDefinition = MapDefinition.new()
	def.display_name = "Island #%d" % seed_value
	var cells: Dictionary = {}
	for row in range(1, 4):
		for col in range(1, 4):
			cells[(row - 1) * 3 + col] = {
				"territory": ZoneData.Territory.BEACH,
				"elevation": 0.0,
				"grid_row": row,
				"grid_col": col,
				"guild_hq": null,
				"display_name": "Island",
				"color": Color(0.9, 0.82, 0.58),
			}
	def.cells = cells
	def.connections = _full_grid_connections()
	def.blocked_shortcuts = {}
	def.spawn_cell = 5
	return def


## The generated BuildLayout for an island seed: per-vertex terrain offsets (the radial island
## shape + quadrant relief + islets), ground paint (including the flat painted dock roads to the
## fort and hills), the palm/shrub vegetation mask, and the territory mask that paints the biomes.
## No placements — the fort and dock port are built by the island map scene (no fort/dock prop
## assets exist), and vegetation is strictly the palms + shrubs the island biome profiles scatter.
static func build_island_layout(seed_value: int, _def: MapDefinition) -> BuildLayout:
	var layout: BuildLayout = BuildLayout.new()
	var res: int = TerrainGenerator.current_resolution()
	var n: int = res + 1
	var step: float = TerrainGenerator.WORLD_SIZE / float(res)

	var coast: FastNoiseLite = _coast_noise(seed_value)
	var hill: FastNoiseLite = _hill_noise(seed_value)
	var veg: FastNoiseLite = _veg_noise(seed_value)
	var tint: FastNoiseLite = _tint_noise(seed_value)
	var isles: Array[Dictionary] = _islets(seed_value)
	var fort_c: Vector2 = _centroid(seed_value, FORT_SECTOR)
	var center: Vector2 = _center()
	# The two painted dock roads run from the dock landing to the fort (its centroid) and to the
	# hills (theirs). Computed once, in 2D, so the per-vertex loop just measures distance to them.
	var dock_p: Vector2 = center + _docks_dir(seed_value) * (R_SHORE - 12.0)
	var hills_p: Vector2 = _centroid(seed_value, HILLS_SECTOR)

	var offsets: PackedFloat32Array = PackedFloat32Array()
	offsets.resize(n * n)
	var colors: PackedColorArray = PackedColorArray()
	colors.resize(n * n)
	var veg_mask: PackedFloat32Array = PackedFloat32Array()
	veg_mask.resize(n * n)
	var terr: PackedInt32Array = PackedInt32Array()
	terr.resize(n * n)

	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var x: float = float(xi) * step
			var z: float = -float(zi) * step
			var p: Vector2 = Vector2(x, z)
			var d_eff: float = p.distance_to(center) - coast.get_noise_2d(x, z) * COAST_WARP
			var h: float = _compose_height(seed_value, p, coast, hill, isles)
			var t: int = _biome_at(seed_value, p, h, d_eff)
			offsets[i] = h
			terr[i] = t
			colors[i] = _compose_color(p, h, t, tint)
			veg_mask[i] = _compose_veg(p, h, t, fort_c, veg)
			# Paint the dock roads onto dry land: tint the ground packed-earth brown and clear
			# vegetation off the road so it stays a walkable, visible path (no raised slabs).
			if h >= SEA_LEVEL:
				var road: float = _path_cover(p, dock_p, fort_c, hills_p)
				if road > 0.0:
					colors[i] = colors[i].lerp(PATH_COLOR, road * PATH_PAINT_STRENGTH)
					veg_mask[i] = veg_mask[i] * (1.0 - road)

	layout.terrain_offsets = offsets
	layout.terrain_resolution = res
	layout.terrain_paint_colors = colors
	layout.terrain_paint_resolution = res
	layout.vegetation_mask = veg_mask
	layout.vegetation_resolution = res
	layout.territory_mask = terr
	layout.territory_resolution = res
	return layout


# ── Public: points the island map scene seats (spawn, portals, structures) ─────────────

## The deformed surface height (the same value the generated terrain renders) at world (x, z),
## computed without a terrain node so the map scene can seat the spawn, portals and structures
## on the island instead of floating above it. Mirrors MapGenerator.surface_height's role.
static func surface_height(seed_value: int, _def: MapDefinition, x: float, z: float) -> float:
	return _compose_height(seed_value, Vector2(x, z), _coast_noise(seed_value), _hill_noise(seed_value), _islets(seed_value))


## The player spawn: on the docks landing, seated on the surface.
static func island_spawn_point(seed_value: int, def: MapDefinition) -> Vector3:
	var a: float = _sector_base(seed_value) + float(FORT_SECTOR) * (PI / 2.0) + DOCKS_HALF_MID
	var radius: float = (R_BEACH_INNER + R_SHORE) * 0.5
	var c: Vector2 = _center() + Vector2(cos(a), sin(a)) * radius
	return Vector3(c.x, surface_height(seed_value, def, c.x, c.y), c.y)


## One dungeon-portal spot per scattered islet (seated on the islet), in islet order.
static func island_portal_points(seed_value: int, def: MapDefinition) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for isl: Dictionary in _islets(seed_value):
		var c: Vector2 = isl["center"]
		points.append(Vector3(c.x, surface_height(seed_value, def, c.x, c.y), c.y))
	return points


## The fort's centre (the keep), seated on its inland mound.
static func fort_point(seed_value: int, def: MapDefinition) -> Vector3:
	var c: Vector2 = _centroid(seed_value, FORT_SECTOR)
	return Vector3(c.x, surface_height(seed_value, def, c.x, c.y), c.y)


## The hills quadrant's centre, seated on the rolling green relief — the inland end of the dock's
## hills walkway (see IslandStructures).
static func hills_point(seed_value: int, def: MapDefinition) -> Vector3:
	var c: Vector2 = _centroid(seed_value, HILLS_SECTOR)
	return Vector3(c.x, surface_height(seed_value, def, c.x, c.y), c.y)


## The shore base of the dock port (just inside the waterline on the docks half), seated.
static func docks_point(seed_value: int, def: MapDefinition) -> Vector3:
	var dir: Vector2 = _docks_dir(seed_value)
	var c: Vector2 = _center() + dir * (R_SHORE - 12.0)
	return Vector3(c.x, surface_height(seed_value, def, c.x, c.y), c.y)


## Unit XZ direction from the island centre out through the dock port toward open water — the
## direction the pier extends.
static func docks_outward(seed_value: int) -> Vector3:
	var dir: Vector2 = _docks_dir(seed_value)
	return Vector3(dir.x, 0.0, dir.y)


# ── Internal: height composition ──────────────────────────────────────────────────────

## The full island height at p, from the shared noise objects + precomputed islet list.
static func _compose_height(seed_value: int, p: Vector2, coast: FastNoiseLite, hill: FastNoiseLite, isles: Array[Dictionary]) -> float:
	var d_eff: float = p.distance_to(_center()) - coast.get_noise_2d(p.x, p.y) * COAST_WARP
	var base: float = _radial_height(d_eff)
	var inland: float = 1.0 - smoothstep(BIOME_FADE_IN, BIOME_FADE_OUT, d_eff)
	base += _quadrant_relief(seed_value, p, hill) * inland
	return maxf(base, _islet_height(p, isles))


## The radial land→beach→sea profile (before quadrant relief and islets).
static func _radial_height(d_eff: float) -> float:
	if d_eff <= R_BEACH_INNER:
		return PLATEAU_H
	if d_eff <= R_SHORE:
		var t: float = (d_eff - R_BEACH_INNER) / (R_SHORE - R_BEACH_INNER)
		return lerpf(PLATEAU_H, SHORE_EDGE_H, smoothstep(0.0, 1.0, t))
	if d_eff <= R_DEEP:
		var t2: float = (d_eff - R_SHORE) / (R_DEEP - R_SHORE)
		return lerpf(SHORE_EDGE_H, OCEAN_FLOOR, smoothstep(0.0, 1.0, t2))
	return OCEAN_FLOOR


## The summed relief of the four quadrant features (each localised to its centroid, so they
## blend smoothly where they meet and leave the rest of the island at plateau height).
static func _quadrant_relief(seed_value: int, p: Vector2, hill: FastNoiseLite) -> float:
	return _volcano_relief(seed_value, p) + _hills_relief(seed_value, p, hill) \
			+ _lagoon_relief(seed_value, p) + _fort_relief(seed_value, p)


static func _volcano_relief(seed_value: int, p: Vector2) -> float:
	var dd: float = p.distance_to(_centroid(seed_value, VOLC_SECTOR))
	if dd >= VOLC_RADIUS:
		return 0.0
	if dd >= CRATER_R:
		# Outer flank: rise from 0 at the foot to the rim height at the crater lip.
		var t: float = (VOLC_RADIUS - dd) / (VOLC_RADIUS - CRATER_R)
		return VOLC_RIM_H * smoothstep(0.0, 1.0, t)
	# Crater bowl: dip from the rim down into the caldera.
	var u: float = dd / CRATER_R
	return (VOLC_RIM_H - CRATER_DEPTH) + CRATER_DEPTH * u * u


static func _hills_relief(seed_value: int, p: Vector2, hill: FastNoiseLite) -> float:
	var dd: float = p.distance_to(_centroid(seed_value, HILLS_SECTOR))
	var fall: float = smoothstep(0.0, 1.0, clampf(1.0 - dd / HILLS_RADIUS, 0.0, 1.0))
	var n: float = hill.get_noise_2d(p.x, p.y) * 0.5 + 0.5
	return n * HILLS_AMP * fall


static func _lagoon_relief(seed_value: int, p: Vector2) -> float:
	var dd: float = p.distance_to(_centroid(seed_value, LAGOON_SECTOR))
	var fall: float = smoothstep(0.0, 1.0, clampf(1.0 - dd / LAGOON_RADIUS, 0.0, 1.0))
	return -LAGOON_DEPTH * fall


static func _fort_relief(seed_value: int, p: Vector2) -> float:
	var dd: float = p.distance_to(_centroid(seed_value, FORT_SECTOR))
	var fall: float = smoothstep(0.0, 1.0, clampf(1.0 - dd / FORT_RADIUS, 0.0, 1.0))
	return FORT_RISE * fall


## The tallest islet bump under p (or a deep sentinel when p is over none), so _compose_height's
## max() lifts the islets above the ocean floor.
static func _islet_height(p: Vector2, isles: Array[Dictionary]) -> float:
	var best: float = -1.0e9
	for isl: Dictionary in isles:
		var dd: float = p.distance_to(isl["center"])
		var r: float = float(isl["radius"])
		if dd < r:
			best = maxf(best, SEA_LEVEL + ISLE_H * smoothstep(0.0, 1.0, 1.0 - dd / r))
	return best


# ── Internal: biome assignment ────────────────────────────────────────────────────────

## The ZoneData.Territory at p, from the radius (beach ring vs centre), the height (wet vs dry)
## and the quadrant sector. Drives fog, water and the palm/shrub scatter via the territory mask.
static func _biome_at(seed_value: int, p: Vector2, h: float, d_eff: float) -> int:
	# A dry rise far out in the ocean ring is a sandy islet.
	if d_eff > R_SHORE and h >= SEA_LEVEL + SHORE_MARGIN:
		return ZoneData.Territory.BEACH
	# Wet ground / waterline: the lagoon basin is its own water; everything else is open sea.
	if h < SEA_LEVEL + SHORE_MARGIN:
		if d_eff <= R_BEACH_INNER and p.distance_to(_centroid(seed_value, LAGOON_SECTOR)) <= LAGOON_RADIUS:
			return ZoneData.Territory.LAGOON
		return ZoneData.Territory.OCEAN
	# Dry land. The perimeter beach ring wraps the whole island; the fort sector's shore has a
	# DOCKS half (the port) and a BEACH half (the smooth shoreline).
	var sector: int = _sector_of(seed_value, _angle_at(p))
	if d_eff > R_BEACH_INNER:
		if sector == FORT_SECTOR and _in_docks_half(seed_value, _angle_at(p)):
			return ZoneData.Territory.DOCKS
		return ZoneData.Territory.BEACH
	# Inland centre → the quadrant's signature biome (the lagoon quadrant's dry land is its
	# sandy shore, since the lagoon water itself was handled above).
	match sector:
		VOLC_SECTOR:
			return ZoneData.Territory.VOLCANO
		HILLS_SECTOR:
			return ZoneData.Territory.HILLS
		LAGOON_SECTOR:
			return ZoneData.Territory.BEACH
		_:
			return ZoneData.Territory.FORT


# ── Internal: ground paint ────────────────────────────────────────────────────────────

static func _compose_color(p: Vector2, h: float, territory: int, tint: FastNoiseLite) -> Color:
	var base: Color = _biome_base_color(territory)
	# The hot zone: everything above the crater-floor level (rim minus crater depth) up to the rim —
	# the summit cone and the caldera — reddens toward the lava colour, full red over the top stretch.
	var glow_start: float = VOLC_RIM_H - CRATER_DEPTH
	if territory == ZoneData.Territory.VOLCANO and h > glow_start:
		base = base.lerp(Color(0.72, 0.2, 0.08), clampf((h - glow_start) / (60.0 * VOLC_VSCALE), 0.0, 1.0) * 0.7)
	elif territory == ZoneData.Territory.BEACH and h < 4.0:
		# Darker wet sand toward the waterline.
		base = base.lerp(Color(0.7, 0.66, 0.5), clampf((4.0 - h) / 4.0, 0.0, 1.0) * 0.5)
	var t: float = tint.get_noise_2d(p.x, p.y) * 0.05
	return Color(clampf(base.r + t, 0.0, 1.0), clampf(base.g + t, 0.0, 1.0), clampf(base.b + t, 0.0, 1.0))


static func _biome_base_color(territory: int) -> Color:
	match territory:
		ZoneData.Territory.OCEAN:
			return Color(0.18, 0.28, 0.32)   # dark seabed under the blue sea
		ZoneData.Territory.LAGOON:
			return Color(0.36, 0.78, 0.72)   # bright sand under turquoise water
		ZoneData.Territory.DOCKS:
			return Color(0.6, 0.52, 0.4)     # wet sand / boards
		ZoneData.Territory.HILLS:
			return Color(0.34, 0.56, 0.24)   # green
		ZoneData.Territory.VOLCANO:
			return Color(0.26, 0.16, 0.14)   # dark basalt
		ZoneData.Territory.FORT:
			return Color(0.5, 0.52, 0.36)    # dry grass over stone
		_:
			return Color(0.9, 0.83, 0.62)    # BEACH sand (and the default)


# ── Internal: vegetation mask (palms + shrubs only) ───────────────────────────────────

static func _compose_veg(p: Vector2, h: float, territory: int, fort_c: Vector2, veg: FastNoiseLite) -> float:
	# Solid-ground gate: nothing roots at or below the waterline. The per-vertex territory mask
	# already keeps OCEAN/LAGOON clear, but the bilinear vegetation mask bleeds across the shore
	# vertices, so without this a palm could spawn on the wet shelf just below the surface and
	# read as "floating in the ocean". Keeping vegetation a little above the wet-sand band pins
	# every plant to dry land.
	if h < SEA_LEVEL + VEG_DRY_MIN:
		return 0.0
	var base: float = 0.0
	match territory:
		ZoneData.Territory.HILLS:
			base = 1.0
		ZoneData.Territory.BEACH:
			base = 0.55
		ZoneData.Territory.FORT:
			base = 0.55
		ZoneData.Territory.DOCKS:
			base = 0.2
		ZoneData.Territory.VOLCANO:
			base = clampf((VOLC_VEG_MAX_H - h) / VOLC_VEG_MAX_H, 0.0, 1.0) * 0.8
		_:
			return 0.0   # OCEAN / LAGOON — open water, nothing grows
	if base <= 0.0:
		return 0.0
	# Clear the fort footprint so palms don't sprout through the keep.
	if p.distance_to(fort_c) < FORT_CLEAR_R:
		return 0.0
	# Break the coverage into natural clumps and clearings.
	var clump: float = clampf((veg.get_noise_2d(p.x, p.y) * 0.5 + 0.5 - 0.25) / 0.5, 0.0, 1.0)
	return base * clump


# ── Internal: scattered islets ────────────────────────────────────────────────────────

## The seeded islet ring: ISLE_MIN..(ISLE_MIN+ISLE_VAR-1) tiny islands scattered in the ocean
## around the main island, spaced apart and kept inside the world bounds. Deterministic per seed.
static func _islets(seed_value: int) -> Array[Dictionary]:
	var rng: RandomNumberGenerator = _rng(seed_value, _SALT_ISLES)
	var count: int = ISLE_MIN + rng.randi() % ISLE_VAR
	var center: Vector2 = _center()
	var world: float = TerrainGenerator.WORLD_SIZE
	var out: Array[Dictionary] = []
	var attempts: int = 0
	while out.size() < count and attempts < 80:
		attempts += 1
		var ang: float = rng.randf() * TAU
		var rad: float = rng.randf_range(ISLE_RING_MIN, ISLE_RING_MAX)
		var c: Vector2 = center + Vector2(cos(ang), sin(ang)) * rad
		if c.x < ISLE_EDGE_MARGIN or c.x > world - ISLE_EDGE_MARGIN \
				or c.y > -ISLE_EDGE_MARGIN or c.y < -(world - ISLE_EDGE_MARGIN):
			continue
		var clash: bool = false
		for o: Dictionary in out:
			if c.distance_to(o["center"]) < ISLE_SPACING:
				clash = true
				break
		if clash:
			continue
		out.append({"center": c, "radius": rng.randf_range(ISLE_R_MIN, ISLE_R_MAX)})
	return out


# ── Internal: quadrant geometry ───────────────────────────────────────────────────────

## World-space centre of the island (and the sea around it).
static func _center() -> Vector2:
	var half: float = TerrainGenerator.WORLD_SIZE * 0.5
	return Vector2(half, -half)


## The angle of p about the island centre.
static func _angle_at(p: Vector2) -> float:
	var c: Vector2 = _center()
	return atan2(p.y - c.y, p.x - c.x)


## The seed's quadrant rotation: which compass direction the first sector faces.
static func _sector_base(seed_value: int) -> float:
	return float(((seed_value % 4) + 4) % 4) * (PI / 2.0)


## The angle of p measured from the seed's sector-0 edge, in [0, TAU).
static func _sector_local(seed_value: int, ang: float) -> float:
	return wrapf(ang - _sector_base(seed_value), 0.0, TAU)


## Which quadrant (0–3) p falls in.
static func _sector_of(seed_value: int, ang: float) -> int:
	return int(_sector_local(seed_value, ang) / (PI / 2.0)) % 4


## The shaping centroid of a quadrant (the centre of its 90° wedge, CENTROID_R from the middle).
static func _centroid(seed_value: int, sector: int) -> Vector2:
	var a: float = _sector_base(seed_value) + (float(sector) + 0.5) * (PI / 2.0)
	return _center() + Vector2(cos(a), sin(a)) * CENTROID_R


## True for the second half of the fort sector — the dock-port half of its shoreline.
static func _in_docks_half(seed_value: int, ang: float) -> bool:
	var within: float = _sector_local(seed_value, ang) - float(FORT_SECTOR) * (PI / 2.0)
	return within >= (PI / 4.0)


## Unit XZ direction from the island centre out through the dock port.
static func _docks_dir(seed_value: int) -> Vector2:
	var a: float = _sector_base(seed_value) + float(FORT_SECTOR) * (PI / 2.0) + DOCKS_HALF_MID
	return Vector2(cos(a), sin(a))


# ── Internal: painted dock roads ──────────────────────────────────────────────────────

## Road coverage (0..1) at p from the nearer of the two dock roads — dock(`a`)→fort(`b`) and
## dock(`a`)→hills(`c`) — with a smooth falloff to the road edge (PATH_HALF_WIDTH).
static func _path_cover(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> float:
	var d: float = minf(_seg_dist(p, a, b), _seg_dist(p, a, c))
	var tt: float = clampf(1.0 - d / PATH_HALF_WIDTH, 0.0, 1.0)
	return tt * tt * (3.0 - 2.0 * tt)


## Shortest distance from p to the line segment a→b (XZ plane).
static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 0.0001:
		return p.distance_to(a)
	var u: float = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * u)


# ── Internal: shared helpers ──────────────────────────────────────────────────────────

static func _full_grid_connections() -> Dictionary:
	var connections: Dictionary = {}
	for row in range(1, 4):
		for col in range(1, 4):
			var cell_id: int = (row - 1) * 3 + col
			var neighbours: Array = []
			if col > 1:
				neighbours.append(cell_id - 1)
			if col < 3:
				neighbours.append(cell_id + 1)
			if row > 1:
				neighbours.append(cell_id - 3)
			if row < 3:
				neighbours.append(cell_id + 3)
			connections[cell_id] = neighbours
	return connections


static func _rng(seed_value: int, salt: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + salt
	return rng


static func _make_noise(noise_seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.frequency = frequency
	noise.seed = noise_seed
	return noise


static func _coast_noise(seed_value: int) -> FastNoiseLite:
	return _make_noise(seed_value + 11, 0.004, 2)


static func _hill_noise(seed_value: int) -> FastNoiseLite:
	return _make_noise(seed_value + 23, 0.011, 3)


static func _veg_noise(seed_value: int) -> FastNoiseLite:
	return _make_noise(seed_value + 37, 0.02, 2)


static func _tint_noise(seed_value: int) -> FastNoiseLite:
	return _make_noise(seed_value + 53, 0.05, 2)
