## MapGenerator — deterministic procedural map authoring.
##
## Produces exactly the two data structures the hand-authoring workflow edits: a MapDefinition
## (the 3×3 zone layout the ground plane inherits its base colours / elevations from) and a
## BuildLayout (terrain deformation, ground paint, vegetation mask, path mask, placements).
## Because the output is the same data build mode edits and "Save to Core" persists, a
## generated map is immediately hand-finishable in build mode — the generator automates the
## first pass of the authoring flow, it never invents a parallel format.
##
## The generated steps mirror the manual flow:
##   (b) deform the ground plane        → terrain_offsets   (noise FBM)
##   (c) base zone colours / elevations → MapDefinition     (rng territories per cell)
##   (d) paint the second colour layer  → terrain_paint_colors (altitude / slope / path bake)
##   (e) define vegetation zones        → vegetation_mask   (noise, damped by slope / snow)
##   (f) define path zones              → path_mask         (corridors connecting the POIs)
##   (g) place dressing assets          → placements        (around spawn + portals)
##
## Everything is static and derived purely from an integer seed (plus a dungeon index for the
## mini-maps), so the same seed always reproduces the same map — across sessions and across
## save/load. The seed travels inside the map id; see ProceduralMapRegistry.
class_name MapGenerator


## Vertical reach of the shape noise in world units. Stays well inside
## TerrainGenerator.SCULPT_OFFSET_LIMIT (300) so hand sculpting keeps headroom on top.
const SHAPE_AMPLITUDE: float = 90.0
## Half-width of a generated path corridor in world units (vertex spacing is 25).
const PATH_HALF_WIDTH: float = 45.0
## Path auto-leveling: where a path runs, the deform offset is eased toward the smooth zone-elevation
## base (and the neighbour average) so the road sits on flat, navigable ground. PATH_LEVEL_STRENGTH
## is how strongly full road coverage pulls the amplitude down — raised to 0.92 (keeps only ~8% of
## the unevenness at the road core) so a main path is a near-flat bench the player can't snag on; the
## feathered edges keep more of the grade (the per-vertex road coverage `m` tapers the pull), so the
## road still eases into its banks. PATH_SMOOTH is how far it eases toward the neighbour average first.
const PATH_LEVEL_STRENGTH: float = 0.92
const PATH_SMOOTH: float = 0.85
## Ground colours blended over the zone base during the paint bake.
const SNOW_COLOR: Color = Color(0.86, 0.89, 0.94)
const SAND_COLOR: Color = Color(0.82, 0.72, 0.52)
const ROCK_COLOR: Color = Color(0.45, 0.43, 0.4)
const PATH_COLOR: Color = Color(0.55, 0.45, 0.3)
## Slope (rise/run of the deformed surface) where rock shading starts / saturates.
const ROCK_SLOPE_MIN: float = 0.5
const ROCK_SLOPE_MAX: float = 1.1

## Portal scattering bounds (world units).
const PORTAL_EDGE_MARGIN: float = 150.0
const PORTAL_MIN_SPACING: float = 250.0
const PORTAL_MIN_FROM_SPAWN: float = 300.0

## RNG salts — every subsystem draws from its own stream so generation stays deterministic
## regardless of which queries run (or in what order).
const _SALT_LAYOUT: int = 1
const _SALT_PORTALS: int = 3
const _SALT_PLACEMENTS: int = 4
const _SALT_PATH_EXTRAS: int = 5
const _SALT_DUNGEON_LAYOUT: int = 11
const _SALT_DUNGEON_DRESSING: int = 12

## Overworld territory pool (natural biomes weighted heavier than the built-up ones) and the
## per-territory base colour / authored-elevation band (pre-HEIGHT_SCALE, matching ZoneData).
const _TERRITORY_POOL: Array = [
	ZoneData.Territory.PINEFROST_MOUNTAIN,
	ZoneData.Territory.PINEFROST_MOUNTAIN,
	ZoneData.Territory.TRASHFIGHTER_HIGHLANDS,
	ZoneData.Territory.TRASHFIGHTER_HIGHLANDS,
	ZoneData.Territory.MURKWATER_MARSH,
	ZoneData.Territory.MURKWATER_MARSH,
	ZoneData.Territory.THE_CAPITOL,
	ZoneData.Territory.PARKING_LOT,
]
const _TERRITORY_COLORS: Dictionary = {
	ZoneData.Territory.PINEFROST_MOUNTAIN: Color(0.1, 0.2, 0.6),
	ZoneData.Territory.THE_CAPITOL: Color(0.6, 0.15, 0.15),
	ZoneData.Territory.PARKING_LOT: Color(0.35, 0.35, 0.32),
	ZoneData.Territory.TRASHFIGHTER_HIGHLANDS: Color(0.15, 0.45, 0.1),
	ZoneData.Territory.MURKWATER_MARSH: Color(0.3, 0.15, 0.5),
}
const _TERRITORY_ELEVATIONS: Dictionary = {
	ZoneData.Territory.MURKWATER_MARSH: Vector2(0.0, 4.0),
	ZoneData.Territory.PARKING_LOT: Vector2(2.0, 8.0),
	ZoneData.Territory.THE_CAPITOL: Vector2(6.0, 12.0),
	ZoneData.Territory.TRASHFIGHTER_HIGHLANDS: Vector2(10.0, 16.0),
	ZoneData.Territory.PINEFROST_MOUNTAIN: Vector2(14.0, 20.0),
}

## Dungeon carving parameters, in vertex-grid units at DUNGEON_RES (48 quads, one vertex every
## WORLD_SIZE/48 = 25 world units). Dungeon geometry is authored in raw vertex counts (room and
## corridor widths, margins), so — unlike the overworld, which scales with the Terrain Density
## tier — dungeons are baked at this FIXED resolution to keep their world-space dimensions constant.
## TerrainGenerator resamples the baked layout onto whatever density the live terrain runs at, so a
## dungeon looks identically sized at every tier (just smoother at higher density). Dungeons are
## MINI maps: the carved rooms-and-corridors footprint is packed into a small central window
## covering ~5% of the map's area, so a dungeon reads as a compact pocket rather than a second
## overworld.
const DUNGEON_RES: int = 48
const DUNGEON_WALL_HEIGHT: float = 60.0
const _DUNGEON_MARGIN: int = 6        # verts kept solid around the carved area
const _DUNGEON_CORRIDOR_W: int = 2    # corridor width in verts (2 → a 25u flat strip)
## Linear fraction of the vertex grid the carved dungeon may occupy. ≈ sqrt(5%), so the
## dungeon window covers about a twentieth of the map's area.
const _DUNGEON_SPAN_FRACTION: float = 0.22
const _DUNGEON_FLOOR_COLOR: Color = Color(0.25, 0.24, 0.28)
const _DUNGEON_WALL_COLOR: Color = Color(0.12, 0.12, 0.16)
const _DUNGEON_TERRITORIES: Array = [
	ZoneData.Territory.MURKWATER_MARSH,
	ZoneData.Territory.PINEFROST_MOUNTAIN,
]


# ── Overworld generation ─────────────────────────────────────────────────────────

## The 3×3 zone layout for an overworld seed. Exactly the shape ZoneData's built-in layout
## uses (TerrainGenerator and the zone systems are hard-wired to a 9-cell grid), with rng
## territories, elevations and base colours per cell. map_id is left blank for the caller
## (ProceduralMapRegistry) to stamp.
static func build_overworld_definition(seed_value: int) -> MapDefinition:
	var rng: RandomNumberGenerator = _rng(seed_value, _SALT_LAYOUT)
	var def: MapDefinition = MapDefinition.new()
	def.display_name = "Uncharted Lands #%d" % seed_value
	var cells: Dictionary = {}
	for row in range(1, 4):
		for col in range(1, 4):
			var cell_id: int = (row - 1) * 3 + col
			var territory: int = _TERRITORY_POOL[rng.randi() % _TERRITORY_POOL.size()]
			var band: Vector2 = _TERRITORY_ELEVATIONS[territory]
			cells[cell_id] = {
				"territory": territory,
				"elevation": rng.randf_range(band.x, band.y),
				"grid_row": row,
				"grid_col": col,
				"guild_hq": null,
				"display_name": String(ZoneData.TERRITORY_NAMES[territory]),
				"color": _TERRITORY_COLORS[territory],
			}
	def.cells = cells
	def.connections = _full_grid_connections()
	def.blocked_shortcuts = {}
	def.spawn_cell = _lowest_cell(cells)
	return def


## The generated BuildLayout for an overworld seed: every array the build editor edits,
## pre-filled so the map loads ready to play and ready to hand-finish.
static func build_overworld_layout(seed_value: int, def: MapDefinition) -> BuildLayout:
	var layout: BuildLayout = BuildLayout.new()
	var res: int = TerrainGenerator.current_resolution()
	var n: int = res + 1
	var step: float = TerrainGenerator.WORLD_SIZE / float(res)

	var elev_grid: Array = _elevation_grid(def)
	var color_grid: Array = _color_grid_of(def)
	var shape: FastNoiseLite = _shape_noise(seed_value)
	var veg_noise: FastNoiseLite = _make_noise(seed_value + 101, 0.004, 3)
	var tint_noise: FastNoiseLite = _make_noise(seed_value + 202, 0.0012, 2)

	# (b) Deform the plane: FBM noise on top of the zone-elevation bilinear base.
	var offsets: PackedFloat32Array = PackedFloat32Array()
	offsets.resize(n * n)
	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(n * n)
	var min_h: float = INF
	var max_h: float = -INF
	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var x: float = float(xi) * step
			var z: float = -float(zi) * step
			var off: float = shape.get_noise_2d(x, z) * SHAPE_AMPLITUDE
			offsets[i] = off
			var h: float = _bilinear_value(elev_grid, x, z) + off
			heights[i] = h
			min_h = minf(min_h, h)
			max_h = maxf(max_h, h)
	layout.terrain_resolution = res

	# (f) Path zones: corridors connecting the points of interest (spawn → each portal, plus a couple
	# of wandering legs), stamped with a smooth falloff. Computed before the terrain leveling, paint
	# and vegetation so all three can react to where the paths run.
	var spawn: Vector3 = spawn_point(seed_value, def)
	var portals: Array[Vector3] = portal_points(seed_value, def)
	var segments: Array = _path_segments(seed_value, def, spawn, portals)
	var path_mask: PackedFloat32Array = PackedFloat32Array()
	path_mask.resize(n * n)
	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var pos: Vector3 = Vector3(float(xi) * step, 0.0, -float(zi) * step)
			var dist: float = _min_segment_dist(pos, segments)
			var t: float = clampf(1.0 - dist / PATH_HALF_WIDTH, 0.0, 1.0)
			path_mask[i] = t * t * (3.0 - 2.0 * t)
	layout.path_mask = path_mask
	layout.path_resolution = res

	# (b2) Auto-level the terrain under the paths: ease the deform offset toward the 4-neighbour
	# average (smoothing out small bumps) and down toward the smooth zone-elevation base (the macro
	# grade), scaled by road coverage — so a path sits on gentler, smoother ground while keeping a
	# fraction (1 - PATH_LEVEL_STRENGTH ≈ 28%) of the surrounding unevenness so it still feels
	# organic. Baked into terrain_offsets, so the rendered mesh, its collision, and overworld_height_at
	# all inherit the leveled surface with no extra wiring. min/max are refreshed for the paint bands.
	var orig_off: PackedFloat32Array = offsets.duplicate()
	min_h = INF
	max_h = -INF
	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var base: float = heights[i] - orig_off[i]
			var off2: float = orig_off[i]
			var m: float = path_mask[i]
			if m > 0.0:
				var sum: float = 0.0
				var cnt: int = 0
				if xi > 0:
					sum += orig_off[i - 1]
					cnt += 1
				if xi < n - 1:
					sum += orig_off[i + 1]
					cnt += 1
				if zi > 0:
					sum += orig_off[i - n]
					cnt += 1
				if zi < n - 1:
					sum += orig_off[i + n]
					cnt += 1
				var avg: float = sum / float(cnt) if cnt > 0 else orig_off[i]
				off2 = _level_offset(orig_off[i], avg, m)
			offsets[i] = off2
			var h2: float = base + off2
			heights[i] = h2
			min_h = minf(min_h, h2)
			max_h = maxf(max_h, h2)
	layout.terrain_offsets = offsets

	var slopes: PackedFloat32Array = _slopes_of(heights, n, step)

	# (d) Paint layer: zone base colour + hue jitter, rock on steep slopes, snow above the
	# snow line, sand in the lowest band, and dirt where the paths run.
	var snow_line: float = lerpf(min_h, max_h, 0.78)
	var sand_line: float = lerpf(min_h, max_h, 0.12)
	var colors: PackedColorArray = PackedColorArray()
	colors.resize(n * n)
	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var x: float = float(xi) * step
			var z: float = -float(zi) * step
			var c: Color = _bilinear_color(color_grid, x, z)
			var tint: float = tint_noise.get_noise_2d(x, z) * 0.06
			c = Color(clampf(c.r + tint, 0.0, 1.0), clampf(c.g + tint, 0.0, 1.0), clampf(c.b + tint, 0.0, 1.0))
			var slope: float = slopes[i]
			if slope > ROCK_SLOPE_MIN:
				var rockiness: float = clampf((slope - ROCK_SLOPE_MIN) / (ROCK_SLOPE_MAX - ROCK_SLOPE_MIN), 0.0, 1.0)
				c = c.lerp(ROCK_COLOR, rockiness * 0.7)
			var h: float = heights[i]
			if h > snow_line:
				c = c.lerp(SNOW_COLOR, clampf((h - snow_line) / maxf(max_h - snow_line, 0.001), 0.0, 1.0) * 0.85)
			elif h < sand_line:
				c = c.lerp(SAND_COLOR, clampf((sand_line - h) / maxf(sand_line - min_h, 0.001), 0.0, 1.0) * 0.7)
			c = c.lerp(PATH_COLOR, path_mask[i] * 0.85)
			colors[i] = c
	layout.terrain_paint_colors = colors
	layout.terrain_paint_resolution = res

	# (e) Vegetation zones: noise-thresholded coverage, thinned on cliffs and above the snow
	# line, cleared along paths. WorldBuilder scatters species from each zone's table.
	var veg: PackedFloat32Array = PackedFloat32Array()
	veg.resize(n * n)
	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var x: float = float(xi) * step
			var z: float = -float(zi) * step
			var v: float = clampf((veg_noise.get_noise_2d(x, z) * 0.5 + 0.5 - 0.38) / 0.27, 0.0, 1.0)
			if slopes[i] > 0.6:
				v *= clampf(1.0 - (slopes[i] - 0.6), 0.0, 1.0)
			if heights[i] > snow_line:
				v *= 0.25
			v *= 1.0 - path_mask[i]
			veg[i] = v
	layout.vegetation_mask = veg
	layout.vegetation_resolution = res

	# (g) Dressing placements around the points of interest. Heights are left at 0 — the
	# build controller anchors generated placements onto the deformed terrain on restore.
	layout.placements = _overworld_placements(seed_value, spawn, portals)
	return layout


## Eases a deform offset toward a smoothed grade where a path runs over it (road coverage m, 0–1):
## first toward the local neighbour average (smoothing out bumps), then down toward the smooth zone
## base, keeping a fraction (1 - PATH_LEVEL_STRENGTH) of the unevenness. Shared by the layout grid
## bake and the no-terrain surface_height sampler so they agree on the leveled road.
static func _level_offset(off: float, neighbor_avg: float, m: float) -> float:
	if m <= 0.0:
		return off
	var smoothed: float = lerpf(off, neighbor_avg, PATH_SMOOTH)
	var target: float = smoothed * (1.0 - PATH_LEVEL_STRENGTH)
	return lerpf(off, target, clampf(m, 0.0, 1.0))


## The deformed surface height (zone bilinear base + shape noise, auto-leveled under paths) at world
## (x, z) for an overworld seed — the same value the generated terrain renders, computed without a
## terrain node so map scripts can seat spawn points and portals (which sit on path endpoints) on the
## leveled road instead of floating above it.
static func surface_height(seed_value: int, def: MapDefinition, x: float, z: float) -> float:
	var noise: FastNoiseLite = _shape_noise(seed_value)
	var base: float = _bilinear_value(_elevation_grid(def), x, z)
	var off: float = noise.get_noise_2d(x, z) * SHAPE_AMPLITUDE
	var m: float = _overworld_path_mask(seed_value, def, x, z)
	if m <= 0.0:
		return base + off
	# Mirror the grid bake's 4-neighbour smoothing at the same vertex spacing so this continuous
	# sampler matches the rendered, leveled terrain to within sub-vertex interpolation.
	var step: float = TerrainGenerator.WORLD_SIZE / float(TerrainGenerator.current_resolution())
	var avg: float = 0.25 * SHAPE_AMPLITUDE * (
		noise.get_noise_2d(x + step, z) + noise.get_noise_2d(x - step, z)
		+ noise.get_noise_2d(x, z + step) + noise.get_noise_2d(x, z - step))
	return base + _level_offset(off, avg, m)


## Road coverage 0–1 at world (x, z) for an overworld seed — the same path corridors the layout
## stamps (spawn → each portal + a couple of wandering legs), evaluated continuously. Pure on XZ, so
## it never needs (and never seats) a height, keeping surface_height non-recursive.
static func _overworld_path_mask(seed_value: int, def: MapDefinition, x: float, z: float) -> float:
	var dist: float = _min_segment_dist(Vector3(x, 0.0, z), _overworld_segments(seed_value, def))
	var t: float = clampf(1.0 - dist / PATH_HALF_WIDTH, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## The overworld path segments built from XZ-only spawn/portal positions (no height), so the path
## mask can be evaluated before any surface is seated. Matches the segments the layout bake uses
## (which ignore the spawn/portal Y in distance math).
static func _overworld_segments(seed_value: int, def: MapDefinition) -> Array:
	var spawn_xz: Vector2 = _cell_center_xz(def.cells[def.spawn_cell])
	var spawn: Vector3 = Vector3(spawn_xz.x, 0.0, spawn_xz.y)
	return _path_segments(seed_value, def, spawn, _portal_points_xz(seed_value, def))


## The player spawn point for an overworld seed: the spawn cell's centre, seated on the
## generated surface.
static func spawn_point(seed_value: int, def: MapDefinition) -> Vector3:
	var cell: Dictionary = def.cells[def.spawn_cell]
	var xz: Vector2 = _cell_center_xz(cell)
	return Vector3(xz.x, surface_height(seed_value, def, xz.x, xz.y), xz.y)


## 2–4 dungeon-portal spots for an overworld seed: spread out, away from the map edges and
## the spawn, each seated on the generated (road-leveled) surface. Index order is the dungeon index.
static func portal_points(seed_value: int, def: MapDefinition) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for p: Vector3 in _portal_points_xz(seed_value, def):
		points.append(Vector3(p.x, surface_height(seed_value, def, p.x, p.z), p.z))
	return points


## The portal positions' XZ only (Y = 0), generated before any height is seated. surface_height /
## the path mask use these, so it must NOT seat Y (that would recurse through surface_height). The
## rng sequence is identical to portal_points', so the path corridors line up with the real portals.
static func _portal_points_xz(seed_value: int, def: MapDefinition) -> Array[Vector3]:
	var rng: RandomNumberGenerator = _rng(seed_value, _SALT_PORTALS)
	var count: int = 2 + rng.randi() % 3
	var world: float = TerrainGenerator.WORLD_SIZE
	var spawn_xz: Vector2 = _cell_center_xz(def.cells[def.spawn_cell])
	var points: Array[Vector3] = []
	var attempts: int = 0
	while points.size() < count and attempts < 80:
		attempts += 1
		var x: float = rng.randf_range(PORTAL_EDGE_MARGIN, world - PORTAL_EDGE_MARGIN)
		var z: float = -rng.randf_range(PORTAL_EDGE_MARGIN, world - PORTAL_EDGE_MARGIN)
		if Vector2(x, z).distance_to(spawn_xz) < PORTAL_MIN_FROM_SPAWN:
			continue
		var too_close: bool = false
		for p: Vector3 in points:
			if Vector2(x, z).distance_to(Vector2(p.x, p.z)) < PORTAL_MIN_SPACING:
				too_close = true
				break
		if too_close:
			continue
		points.append(Vector3(x, 0.0, z))
	return points


# ── Blank canvas ─────────────────────────────────────────────────────────────────

## A flat, empty starting canvas ("New blank map" in the build-mode map picker): a single
## grassland territory at elevation 0 with full adjacency. The companion blank layout
## zeroes the vegetation / path masks so nothing scatters until the builder paints it.
static func build_blank_definition(seed_value: int) -> MapDefinition:
	var def: MapDefinition = MapDefinition.new()
	def.display_name = "Blank Canvas #%d" % seed_value
	var cells: Dictionary = {}
	for row in range(1, 4):
		for col in range(1, 4):
			cells[(row - 1) * 3 + col] = {
				"territory": ZoneData.Territory.TRASHFIGHTER_HIGHLANDS,
				"elevation": 0.0,
				"grid_row": row,
				"grid_col": col,
				"guild_hq": null,
				"display_name": "Blank Canvas",
				"color": Color(0.3, 0.5, 0.22),
			}
	def.cells = cells
	def.connections = _full_grid_connections()
	def.blocked_shortcuts = {}
	def.spawn_cell = 5
	return def


## The blank canvas layout: untouched plane, no placements. The masks are zeroed
## explicitly — the zone-inherited default would otherwise scatter vegetation across
## the whole plane.
static func build_blank_layout() -> BuildLayout:
	var layout: BuildLayout = BuildLayout.new()
	var res: int = TerrainGenerator.current_resolution()
	var n: int = res + 1
	var zeros: PackedFloat32Array = PackedFloat32Array()
	zeros.resize(n * n)
	layout.vegetation_mask = zeros
	layout.vegetation_resolution = res
	layout.path_mask = zeros.duplicate()
	layout.path_resolution = res
	return layout


# ── Dungeon generation ───────────────────────────────────────────────────────────

## The (flat, single-territory) zone layout for a dungeon. Elevation 0 everywhere — the
## dungeon's shape lives entirely in the layout's terrain offsets (canyon walls).
static func build_dungeon_definition(seed_value: int, index: int) -> MapDefinition:
	var rng: RandomNumberGenerator = _dungeon_rng(seed_value, index, _SALT_DUNGEON_LAYOUT)
	var territory: int = _DUNGEON_TERRITORIES[rng.randi() % _DUNGEON_TERRITORIES.size()]
	var color: Color = _TERRITORY_COLORS[territory].darkened(0.55)
	var def: MapDefinition = MapDefinition.new()
	def.display_name = "Dungeon %d of #%d" % [index + 1, seed_value]
	var cells: Dictionary = {}
	for row in range(1, 4):
		for col in range(1, 4):
			cells[(row - 1) * 3 + col] = {
				"territory": territory,
				"elevation": 0.0,
				"grid_row": row,
				"grid_col": col,
				"guild_hq": null,
				"display_name": String(ZoneData.TERRITORY_NAMES[territory]),
				"color": color,
			}
	def.cells = cells
	def.connections = _full_grid_connections()
	def.blocked_shortcuts = {}
	def.spawn_cell = 5
	return def


## The generated BuildLayout for a dungeon: rooms + corridors carved out of a raised plane.
## Floor vertices stay at 0; everything else rises DUNGEON_WALL_HEIGHT, forming canyon walls
## too steep to climb. All of it is ordinary build-layout data, so dungeons are hand-editable
## in build mode and persist per dungeon id like any map.
static func build_dungeon_layout(seed_value: int, index: int) -> BuildLayout:
	var layout: BuildLayout = BuildLayout.new()
	var res: int = DUNGEON_RES
	var n: int = res + 1
	var step: float = TerrainGenerator.WORLD_SIZE / float(res)

	var rooms: Array[Rect2i] = _dungeon_rooms(seed_value, index)
	var floor_flags: PackedByteArray = PackedByteArray()
	floor_flags.resize(n * n)
	var corridor_flags: PackedByteArray = PackedByteArray()
	corridor_flags.resize(n * n)
	for room: Rect2i in rooms:
		_mark_rect(floor_flags, n, room)
	for r in range(rooms.size() - 1):
		_mark_corridor(floor_flags, corridor_flags, n, rooms[r].get_center(), rooms[r + 1].get_center())

	var tint_noise: FastNoiseLite = _make_noise(seed_value * 31 + index + 909, 0.01, 2)
	var veg_noise: FastNoiseLite = _make_noise(seed_value * 31 + index + 707, 0.012, 2)

	var offsets: PackedFloat32Array = PackedFloat32Array()
	offsets.resize(n * n)
	var colors: PackedColorArray = PackedColorArray()
	colors.resize(n * n)
	var veg: PackedFloat32Array = PackedFloat32Array()
	veg.resize(n * n)
	var path_mask: PackedFloat32Array = PackedFloat32Array()
	path_mask.resize(n * n)
	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var is_floor: bool = floor_flags[i] != 0
			offsets[i] = 0.0 if is_floor else DUNGEON_WALL_HEIGHT
			var c: Color = _DUNGEON_FLOOR_COLOR if is_floor else _DUNGEON_WALL_COLOR
			var tint: float = tint_noise.get_noise_2d(float(xi) * step, -float(zi) * step) * 0.05
			colors[i] = Color(clampf(c.r + tint, 0.0, 1.0), clampf(c.g + tint, 0.0, 1.0), clampf(c.b + tint, 0.0, 1.0))
			if is_floor and veg_noise.get_noise_2d(float(xi) * step, -float(zi) * step) > 0.55:
				veg[i] = 0.8
			if corridor_flags[i] != 0:
				path_mask[i] = 0.6
	layout.terrain_offsets = offsets
	layout.terrain_resolution = res
	layout.terrain_paint_colors = colors
	layout.terrain_paint_resolution = res
	layout.vegetation_mask = veg
	layout.vegetation_resolution = res
	layout.path_mask = path_mask
	layout.path_resolution = res

	layout.placements = _dungeon_placements(seed_value, index, rooms, step)
	return layout


## The player spawn for a dungeon: the centre of the first carved room (floor sits at y = 0).
static func dungeon_spawn_point(seed_value: int, index: int) -> Vector3:
	var rooms: Array[Rect2i] = _dungeon_rooms(seed_value, index)
	var c: Vector2i = rooms[0].get_center()
	return _vert_to_world(c, TerrainGenerator.WORLD_SIZE / float(DUNGEON_RES))


## Where the dungeon's return portal stands: inside the spawn room, a couple of vertices east
## of the spawn so arriving players never materialise inside the trigger.
static func dungeon_return_portal_point(seed_value: int, index: int) -> Vector3:
	var rooms: Array[Rect2i] = _dungeon_rooms(seed_value, index)
	var room: Rect2i = rooms[0]
	var c: Vector2i = room.get_center()
	var px: int = mini(c.x + 2, room.position.x + room.size.x - 1)
	return _vert_to_world(Vector2i(px, c.y), TerrainGenerator.WORLD_SIZE / float(DUNGEON_RES))


# ── Internal: shared helpers ─────────────────────────────────────────────────────

## A deterministic RNG stream for (seed, salt).
static func _rng(seed_value: int, salt: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + salt
	return rng


## A deterministic RNG stream for a dungeon (seed, index, salt).
static func _dungeon_rng(seed_value: int, index: int, salt: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + (index + 1) * 8191 + salt
	return rng


## The FBM noise shaping an overworld seed's terrain. 3 octaves (was 4): the finest octave's
## wavelength was close to the 25u vertex spacing and aliased into single-vertex spikes — dropping
## it rolls the proc-map terrain into smoother, more navigable slopes (mirrors the infinite map's
## de-spike pass).
static func _shape_noise(seed_value: int) -> FastNoiseLite:
	return _make_noise(seed_value, 0.0025, 3)


static func _make_noise(noise_seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.frequency = frequency
	noise.seed = noise_seed
	return noise


## Full 3×3 grid adjacency (every cell connects to its orthogonal neighbours).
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


static func _lowest_cell(cells: Dictionary) -> int:
	var lowest_id: int = 1
	var lowest_e: float = INF
	for cell_id: int in cells:
		var e: float = float(cells[cell_id].elevation)
		if e < lowest_e:
			lowest_e = e
			lowest_id = cell_id
	return lowest_id


## World-space XZ centre of a cell, mirroring ZoneData.get_cell_center without reading the
## ACTIVE map's cells (generation runs before the map is registered).
static func _cell_center_xz(cell: Dictionary) -> Vector2:
	var x: float = ((3.0 - float(cell.grid_col)) * ZoneData.BASE_CELL_SPAN + ZoneData.BASE_CELL_OFFSET) * ZoneData.WORLD_SCALE
	var z: float = (-(3.0 - float(cell.grid_row)) * ZoneData.BASE_CELL_SPAN - ZoneData.BASE_CELL_OFFSET) * ZoneData.WORLD_SCALE
	return Vector2(x, z)


## 3×3 world-elevation grid [t][s] from a definition (t 0 = north row 3, s 0 = west col 3),
## mirroring TerrainGenerator._build_zone_grids.
static func _elevation_grid(def: MapDefinition) -> Array:
	var grid: Array = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	for cell_id: int in def.cells:
		var cell: Dictionary = def.cells[cell_id]
		grid[3 - int(cell.grid_row)][3 - int(cell.grid_col)] = float(cell.elevation) * ZoneData.HEIGHT_SCALE
	return grid


## 3×3 base-colour grid [t][s] from a definition.
static func _color_grid_of(def: MapDefinition) -> Array:
	var grid: Array = [[Color(), Color(), Color()], [Color(), Color(), Color()], [Color(), Color(), Color()]]
	for cell_id: int in def.cells:
		var cell: Dictionary = def.cells[cell_id]
		grid[3 - int(cell.grid_row)][3 - int(cell.grid_col)] = cell.color
	return grid


## Continuous (s, t) grid coords for world (x, z): cell centres sit at s/t 0, 1, 2.
static func _grid_st(x: float, z: float) -> Vector2:
	var first: float = ZoneData.BASE_CELL_OFFSET * ZoneData.WORLD_SCALE
	var spacing: float = ZoneData.BASE_CELL_SPAN * ZoneData.WORLD_SCALE
	var s: float = clampf((x - first) / spacing, 0.0, 2.0)
	var t: float = clampf((-z - first) / spacing, 0.0, 2.0)
	return Vector2(s, t)


## Bilinear sample of a 3×3 float grid at world (x, z), matching TerrainGenerator's blend.
static func _bilinear_value(grid: Array, x: float, z: float) -> float:
	var st: Vector2 = _grid_st(x, z)
	var si: int = clampi(int(st.x), 0, 1)
	var ti: int = clampi(int(st.y), 0, 1)
	var sf: float = st.x - float(si)
	var tf: float = st.y - float(ti)
	return lerpf(
		lerpf(grid[ti][si], grid[ti][si + 1], sf),
		lerpf(grid[ti + 1][si], grid[ti + 1][si + 1], sf), tf)


## Bilinear sample of a 3×3 colour grid at world (x, z).
static func _bilinear_color(grid: Array, x: float, z: float) -> Color:
	var st: Vector2 = _grid_st(x, z)
	var si: int = clampi(int(st.x), 0, 1)
	var ti: int = clampi(int(st.y), 0, 1)
	var sf: float = st.x - float(si)
	var tf: float = st.y - float(ti)
	var c0: Color = (grid[ti][si] as Color).lerp(grid[ti][si + 1], sf)
	var c1: Color = (grid[ti + 1][si] as Color).lerp(grid[ti + 1][si + 1], sf)
	return c0.lerp(c1, tf)


## Per-vertex slope (rise/run) of a height field, from forward differences.
static func _slopes_of(heights: PackedFloat32Array, n: int, step: float) -> PackedFloat32Array:
	var slopes: PackedFloat32Array = PackedFloat32Array()
	slopes.resize(heights.size())
	for zi in range(n):
		for xi in range(n):
			var i: int = zi * n + xi
			var dx: float = 0.0
			var dz: float = 0.0
			if xi < n - 1:
				dx = absf(heights[i + 1] - heights[i])
			if zi < n - 1:
				dz = absf(heights[i + n] - heights[i])
			slopes[i] = maxf(dx, dz) / step
	return slopes


## XZ distance from `pos` to the nearest of `segments` ([a: Vector3, b: Vector3] pairs).
static func _min_segment_dist(pos: Vector3, segments: Array) -> float:
	var best: float = INF
	for seg: Array in segments:
		best = minf(best, _point_to_segment_dist_xz(pos, seg[0], seg[1]))
	return best


static func _point_to_segment_dist_xz(point: Vector3, seg_a: Vector3, seg_b: Vector3) -> float:
	var px: float = point.x - seg_a.x
	var pz: float = point.z - seg_a.z
	var dx: float = seg_b.x - seg_a.x
	var dz: float = seg_b.z - seg_a.z
	var len_sq: float = dx * dx + dz * dz
	if len_sq < 0.001:
		return sqrt(px * px + pz * pz)
	var t: float = clampf((px * dx + pz * dz) / len_sq, 0.0, 1.0)
	var proj_x: float = dx * t - px
	var proj_z: float = dz * t - pz
	return sqrt(proj_x * proj_x + proj_z * proj_z)


# ── Internal: overworld pieces ───────────────────────────────────────────────────

## The corridor polylines feeding the path mask: spawn → each portal, plus 1–2 wandering
## legs from the spawn to random cell centres so paths exist beyond the POI spokes.
static func _path_segments(seed_value: int, def: MapDefinition, spawn: Vector3, portals: Array[Vector3]) -> Array:
	var segments: Array = []
	for p: Vector3 in portals:
		segments.append([spawn, p])
	var rng: RandomNumberGenerator = _rng(seed_value, _SALT_PATH_EXTRAS)
	var extra_count: int = 1 + rng.randi() % 2
	var cell_ids: Array = def.cells.keys()
	cell_ids.sort()
	var from: Vector3 = spawn
	for _i in range(extra_count):
		var cell: Dictionary = def.cells[cell_ids[rng.randi() % cell_ids.size()]]
		var xz: Vector2 = _cell_center_xz(cell)
		var to: Vector3 = Vector3(xz.x, 0.0, xz.y)
		segments.append([from, to])
		from = to
	return segments


## Dressing placements around the spawn and each portal: a signpost and lanterns mark the
## spawn; lanterns, rocks and the odd barrel mark portal clearings. Y stays 0 — generated
## placements are anchored onto the deformed terrain when the layout is applied.
static func _overworld_placements(seed_value: int, spawn: Vector3, portals: Array[Vector3]) -> Array[BuildPlacement]:
	var rng: RandomNumberGenerator = _rng(seed_value, _SALT_PLACEMENTS)
	var out: Array[BuildPlacement] = []
	out.append(_placement(&"sign_post", _offset_xz(spawn, rng, 25.0, 40.0), rng.randf() * TAU, 1.0))
	out.append(_placement(&"lantern_post", _offset_xz(spawn, rng, 30.0, 50.0), rng.randf() * TAU, 1.0))
	out.append(_placement(&"lantern_post", _offset_xz(spawn, rng, 30.0, 50.0), rng.randf() * TAU, 1.0))
	for p: Vector3 in portals:
		out.append(_placement(&"lantern_post", _offset_xz(p, rng, 25.0, 40.0), rng.randf() * TAU, 1.0))
		out.append(_placement(&"rock", _offset_xz(p, rng, 40.0, 70.0), rng.randf() * TAU, rng.randf_range(0.8, 1.4)))
		out.append(_placement(&"rock", _offset_xz(p, rng, 40.0, 70.0), rng.randf() * TAU, rng.randf_range(0.8, 1.4)))
		if rng.randf() < 0.5:
			out.append(_placement(&"barrel", _offset_xz(p, rng, 30.0, 55.0), rng.randf() * TAU, 1.0))
	return out


static func _placement(asset_id: StringName, position: Vector3, yaw: float, scale_mult: float) -> BuildPlacement:
	var p: BuildPlacement = BuildPlacement.new()
	p.asset_id = asset_id
	p.position = position
	p.rotation = Vector3(0.0, yaw, 0.0)
	p.scale_mult = scale_mult
	return p


## A point a ring-distance away from `center` on the XZ plane (y zeroed).
static func _offset_xz(center: Vector3, rng: RandomNumberGenerator, min_dist: float, max_dist: float) -> Vector3:
	var angle: float = rng.randf() * TAU
	var dist: float = rng.randf_range(min_dist, max_dist)
	return Vector3(center.x + cos(angle) * dist, 0.0, center.z + sin(angle) * dist)


# ── Internal: dungeon pieces ─────────────────────────────────────────────────────

## The carved rooms for a dungeon, as vertex-grid rects packed into the small central
## dungeon window (_DUNGEON_SPAN_FRACTION of the grid per axis). Rooms may overlap
## (overlaps merge into larger caverns). Index 0 is the spawn room. Rooms are at least
## 3 verts wide so each keeps a real flat interior at this scale and the return portal
## (spawn-room centre + 2 verts, clamped) never collapses onto the spawn vertex.
static func _dungeon_rooms(seed_value: int, index: int) -> Array[Rect2i]:
	var rng: RandomNumberGenerator = _dungeon_rng(seed_value, index, _SALT_DUNGEON_LAYOUT)
	var res: int = DUNGEON_RES
	var window: int = maxi(int(round(float(res) * _DUNGEON_SPAN_FRACTION)), 8)
	var start: int = maxi((res - window) / 2, _DUNGEON_MARGIN)
	var count: int = 3 + rng.randi() % 3
	var rooms: Array[Rect2i] = []
	for _i in range(count):
		var w: int = 3 + rng.randi() % 2
		var h: int = 3 + rng.randi() % 2
		var x: int = start + rng.randi() % maxi(window - w, 1)
		var y: int = start + rng.randi() % maxi(window - h, 1)
		rooms.append(Rect2i(x, y, w, h))
	return rooms


## Marks a room rect as floor.
static func _mark_rect(floor_flags: PackedByteArray, n: int, rect: Rect2i) -> void:
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			if x >= 0 and x < n and y >= 0 and y < n:
				floor_flags[y * n + x] = 1


## Carves an L-shaped corridor between two room centres (horizontal leg first), marking the
## vertices as both floor and corridor.
static func _mark_corridor(floor_flags: PackedByteArray, corridor_flags: PackedByteArray, n: int, from: Vector2i, to: Vector2i) -> void:
	var half: int = _DUNGEON_CORRIDOR_W / 2
	var x0: int = mini(from.x, to.x)
	var x1: int = maxi(from.x, to.x)
	for x in range(x0, x1 + 1):
		for off in range(-half, _DUNGEON_CORRIDOR_W - half):
			_mark_floor_corridor(floor_flags, corridor_flags, n, x, from.y + off)
	var y0: int = mini(from.y, to.y)
	var y1: int = maxi(from.y, to.y)
	for y in range(y0, y1 + 1):
		for off in range(-half, _DUNGEON_CORRIDOR_W - half):
			_mark_floor_corridor(floor_flags, corridor_flags, n, to.x + off, y)


static func _mark_floor_corridor(floor_flags: PackedByteArray, corridor_flags: PackedByteArray, n: int, x: int, y: int) -> void:
	if x < 0 or x >= n or y < 0 or y >= n:
		return
	floor_flags[y * n + x] = 1
	corridor_flags[y * n + x] = 1


## Dungeon dressing: a lantern per room, scattered rocks, and 1–2 treasure chests in rooms
## other than the spawn room.
static func _dungeon_placements(seed_value: int, index: int, rooms: Array[Rect2i], step: float) -> Array[BuildPlacement]:
	var rng: RandomNumberGenerator = _dungeon_rng(seed_value, index, _SALT_DUNGEON_DRESSING)
	var out: Array[BuildPlacement] = []
	for r in range(rooms.size()):
		var room: Rect2i = rooms[r]
		# Room 0's centre is the player spawn — nudge its lantern half a step off the spawn
		# (the mini rooms are small enough that a random spot could land directly on it).
		var lantern_pos: Vector3 = (_vert_to_world(room.get_center(), step) + Vector3(step * 0.5, 0.0, -step * 0.5)) if r == 0 \
				else _vert_to_world(room.get_center(), step)
		out.append(_placement(&"lantern_post", lantern_pos, rng.randf() * TAU, 1.0))
		# Rocks skip the spawn room so the tiny arrival floor stays clear.
		if r > 0:
			var rock_count: int = rng.randi() % 3
			for _i in range(rock_count):
				out.append(_placement(&"rock", _random_in_room(room, rng, step), rng.randf() * TAU, rng.randf_range(0.7, 1.3)))
	if rooms.size() > 1:
		var chest_count: int = 1 + rng.randi() % 2
		for _i in range(chest_count):
			var room_idx: int = 1 + rng.randi() % (rooms.size() - 1)
			out.append(_placement(&"chest", _random_in_room(rooms[room_idx], rng, step), rng.randf() * TAU, 1.0))
	return out


## A random world position inside a room's flat interior, inset half a step from the walls.
## Continuous rather than vertex-snapped: the mini rooms only span a few vertices, so
## snapping would funnel every placement onto the same one or two spots. A room's floor
## verts run [position, position + size - 1], so the flat surface spans (size - 1) steps
## and the inset interior (size - 2) of them.
static func _random_in_room(room: Rect2i, rng: RandomNumberGenerator, step: float) -> Vector3:
	var fx: float = (float(room.position.x) + 0.5 + rng.randf() * maxf(float(room.size.x) - 2.0, 0.0)) * step
	var fz: float = (float(room.position.y) + 0.5 + rng.randf() * maxf(float(room.size.y) - 2.0, 0.0)) * step
	return Vector3(fx, 0.0, -fz)


## World position of vertex-grid coords (x east, y south): x = ix*step, z = -iy*step, y = 0.
static func _vert_to_world(v: Vector2i, step: float) -> Vector3:
	return Vector3(float(v.x) * step, 0.0, -float(v.y) * step)
