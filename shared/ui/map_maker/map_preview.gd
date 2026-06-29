## MapPreview — renders a top-down bird's-eye Image of a procedural map straight from the pure field
## providers, WITHOUT booting the game. Both map kinds flow through the same BiomeMap sampling API
## (which delegates to IslandOceanProvider in island mode), so one rasterizer previews islands and
## infinite biome worlds alike: per pixel it reads the blended ground colour, the surface height
## (for a cheap hillshade), and the water line (for a depth-tinted sea), then composites the layers
## the caller enabled. The Map Maker re-renders on every edit; the providers are pure on seed so the
## picture is exactly what the streamed world will build.
##
## NOTE: rendering INSTALLS the previewed config into the global providers (BiomeMap island mode +
## IslandOceanProvider config, or BiomeMap's active infinite config). That is harmless from the title
## screen (no live map samples them) and the next real map load re-installs its own config anyway.
class_name MapPreview

# Compositable layers (bit flags). Default = all on.
const LAYER_BIOME: int = 1        # tint by the blended biome ground colour (off → bare hillshade grey)
const LAYER_HEIGHT: int = 2       # directional hillshade from the surface slope
const LAYER_WATER: int = 4        # depth-tinted water below the surface water line
const LAYER_STRUCTURES: int = 8   # landmark markers (docks / fort / hills / spawn / islet portals)
const LAYER_SCATTER: int = 16     # a faint stipple where vegetation would scatter (land biomes)
const LAYER_ALL: int = LAYER_BIOME | LAYER_HEIGHT | LAYER_WATER | LAYER_STRUCTURES | LAYER_SCATTER

## World half-extent the island preview frames (origin-centred): the island (R_COAST≈500) plus a ring
## of surrounding ocean so a couple of scattered ocean-islands and the islet portals show.
const ISLAND_VIEW_RADIUS: float = 900.0
## The infinite map has no centre, so frame a representative window around the origin.
const INFINITE_VIEW_RADIUS: float = 1400.0

const _LIGHT: Vector3 = Vector3(-0.5, 0.82, -0.28)   # sun from the NW, above (hillshade direction)


## Renders an ISLAND config to a square Image of `size` px. `layers` is a LAYER_* bit mask.
static func render_island(config: IslandGenConfig, size: int, layers: int = LAYER_ALL) -> Image:
	BiomeMap.set_island_mode(true)
	IslandOceanProvider.set_config(config)
	# Crimson Cove is a tall oval — widen the (square) window so its full N–S lobes fit instead of
	# clipping the hills/fort; the round Circle island keeps the tighter frame.
	# The provider's R_*/extent constants are DESIGN units; the world island is island_scale() of that
	# (read AFTER set_config above, so the Size preset is reflected).
	var s: float = IslandOceanProvider.island_scale()
	var view_r: float = ISLAND_VIEW_RADIUS * s
	if config.template_token() == &"crimson":
		# Frame the full oval out to the stretched islet ring (R_COAST + the islet band), so the long
		# N–S lobes and their dungeon-portal islets aren't clipped.
		view_r = (IslandOceanProvider.R_COAST + 260.0) * IslandOceanProvider.CC_STRETCH * s
	var img: Image = _render_field(config.seed_value, view_r, size, layers)
	if layers & LAYER_STRUCTURES:
		_draw_island_markers(img, config.seed_value, view_r)
	return img


## Renders an INFINITE biome config to a square Image of `size` px.
static func render_infinite(config: MapGenConfig, size: int, layers: int = LAYER_ALL) -> Image:
	BiomeMap.set_active_config(config)   # also clears island mode
	# No central landmarks on the infinite map; structures layer is a no-op there.
	return _render_field(config.seed_value, INFINITE_VIEW_RADIUS, size, layers & ~LAYER_STRUCTURES)


## The shared per-pixel field pass: samples colour / height / water over an origin-centred world window
## and composites the enabled layers. North (+z) is up; East (+x) is right.
static func _render_field(seed_value: int, view_radius: float, size: int, layers: int) -> Image:
	var img: Image = Image.create(size, size, false, Image.FORMAT_RGBA8)
	var step: float = (2.0 * view_radius) / float(size)
	var grad_d: float = maxf(step, 4.0)   # world distance for the hillshade finite difference
	for py: int in range(size):
		var z: float = view_radius - (float(py) + 0.5) * step
		for px: int in range(size):
			var x: float = -view_radius + (float(px) + 0.5) * step
			img.set_pixel(px, py, _pixel(seed_value, x, z, grad_d, layers))
	return img


## The composited colour at one world point.
static func _pixel(seed_value: int, x: float, z: float, grad_d: float, layers: int) -> Color:
	var h: float = BiomeMap.height_at(seed_value, x, z)

	# Base albedo: the biome ground colour, or a neutral grey when the biome layer is off.
	var col: Color
	if layers & LAYER_BIOME:
		col = BiomeMap.ground_color_at(seed_value, x, z)
	else:
		col = Color(0.55, 0.55, 0.55)

	# Hillshade from the local slope (cheap forward differences).
	if layers & LAYER_HEIGHT:
		var sx: float = (BiomeMap.height_at(seed_value, x + grad_d, z) - h) / grad_d
		var sz: float = (BiomeMap.height_at(seed_value, x, z + grad_d) - h) / grad_d
		var normal: Vector3 = Vector3(-sx, 6.0, -sz).normalized()
		var lit: float = clampf(normal.dot(_LIGHT), 0.0, 1.0)
		col = col * (0.68 + 0.55 * lit)

	# Water: tint everything below the surface water line by depth (deeper → more opaque, darker tint).
	if layers & LAYER_WATER:
		var wl: float = BiomeMap.water_level_at(seed_value, x, z)
		if wl > -1.0e8 and h < wl:
			var wcol: Color = BiomeData.water_color(BiomeMap.biome_at(seed_value, x, z))
			var depth_t: float = clampf((wl - h) / 40.0, 0.0, 1.0)
			var a: float = clampf(wcol.a * (0.45 + 0.55 * depth_t), 0.0, 1.0)
			col = col.lerp(Color(wcol.r, wcol.g, wcol.b), a)
			col = col.darkened(0.18 * depth_t)
		elif layers & LAYER_SCATTER and h > wl + 0.5:
			col = _scatter_stipple(seed_value, x, z, col)
	elif layers & LAYER_SCATTER:
		col = _scatter_stipple(seed_value, x, z, col)

	col.a = 1.0
	return col


## A faint vegetation stipple on land: on a coarse deterministic lattice, nudge the pixel toward a
## darker green where a land biome would actually scatter plants. Purely indicative, not the real scatter.
static func _scatter_stipple(seed_value: int, x: float, z: float, base: Color) -> Color:
	var territory: int = BiomeMap.biome_at(seed_value, x, z)
	if not _is_vegetated(territory):
		return base
	# A sparse pseudo-random lattice (one in ~6 cells) so the dots read as scatter, not a fill.
	var gx: int = int(floor(x / 14.0))
	var gz: int = int(floor(z / 14.0))
	var hsh: int = (gx * 73856093) ^ (gz * 19349663) ^ (seed_value * 83492791)
	if (hsh & 7) != 0:
		return base
	return base.lerp(Color(0.12, 0.3, 0.1), 0.45)


const _VEGETATED: Array[int] = [
	ZoneData.Territory.HILLS, ZoneData.Territory.GRASS, ZoneData.Territory.MEADOW,
	ZoneData.Territory.ANCIENT_FOREST, ZoneData.Territory.TRASHFIGHTER_HIGHLANDS,
	ZoneData.Territory.ISLAND, ZoneData.Territory.FORT,
]

static func _is_vegetated(territory: int) -> bool:
	return territory in _VEGETATED


## Stamps the island's landmark markers onto the rendered image (dock piers, fort, hills, the player
## spawn, and each islet dungeon portal), so the layout reads at a glance.
static func _draw_island_markers(img: Image, seed_value: int, view_radius: float) -> void:
	var size: int = img.get_width()
	var step: float = (2.0 * view_radius) / float(size)
	# {world Vector3, color, radius-in-px}.
	var marks: Array = []
	for anchor: Dictionary in IslandOceanProvider.dock_anchors(seed_value):
		marks.append([anchor["pos"], Color(0.95, 0.85, 0.3), 4])           # docks — gold
	marks.append([IslandOceanProvider.fort_point(seed_value), Color(0.85, 0.3, 0.3), 5])    # fort — red
	marks.append([IslandOceanProvider.hills_point(seed_value), Color(0.4, 0.8, 0.35), 5])   # hills — green
	marks.append([IslandOceanProvider.spawn_point(seed_value), Color(0.25, 0.7, 1.0), 5])   # spawn — cyan
	for islet: Vector3 in IslandOceanProvider.islet_points(seed_value):
		marks.append([islet, Color(0.7, 0.4, 1.0), 4])                     # islet portals — purple

	for m: Array in marks:
		var wp: Vector3 = m[0]
		var px: int = int(round((wp.x + view_radius) / step - 0.5))
		var py: int = int(round((view_radius - wp.z) / step - 0.5))
		_stamp_disc(img, px, py, int(m[2]), m[1])


## Draws a filled disc (with a thin dark outline) clipped to the image bounds.
static func _stamp_disc(img: Image, cx: int, cy: int, radius: int, color: Color) -> void:
	var size: int = img.get_width()
	for dy: int in range(-radius - 1, radius + 2):
		for dx: int in range(-radius - 1, radius + 2):
			var px: int = cx + dx
			var py: int = cy + dy
			if px < 0 or py < 0 or px >= size or py >= size:
				continue
			var d2: float = float(dx * dx + dy * dy)
			if d2 <= float(radius * radius):
				img.set_pixel(px, py, color)
			elif d2 <= float((radius + 1) * (radius + 1)):
				img.set_pixel(px, py, Color(0.05, 0.05, 0.08))   # outline ring
