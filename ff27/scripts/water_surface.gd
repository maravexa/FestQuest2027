## WaterSurface — the single source of truth for "is there water here, and at what
## height?" in the 3D overworld, shared by BOTH the visual water meshes and the player's
## swimming/wading logic so you swim exactly where the water is drawn.
##
## The surface height is a PURE function of world (x, z) and the active map's terrain:
##   • Infinite biome map (ChunkTerrain): the painted biome's BiomeData.water_level scaled
##     by the map's height preset (BiomeMap.active_base_scale) — identical to the per-chunk
##     water mesh ChunkManager builds.
##   • Finite festival map (TerrainGenerator): BiomeData.festival_water_level for the
##     biome at that position — the festival terrain lives in a different (HEIGHT_SCALE)
##     vertical space than the infinite map, so it carries its own calibrated water line.
##
##   • Georeferenced authored maps (Rochester) supply their own still waterline and bed;
##     the street/bridge deck is not the submerged ground.
##
## level_at() returns NO_WATER where the position has no surface water, so callers test
## `level >= valid` cheaply rather than special-casing each map.
##
## Two queries, one for each concern:
##   • base_level_at() — the STILL water line (and the "is there water / how deep" test). Use this for
##     depth / navigability / submersion classification, which must not flicker with the swell.
##   • level_at()      — the DISPLACED surface you actually rest ON (still line + OceanState's wave
##     offset in OCEAN mode). Use this to SEAT a body/boat so it bobs with the drawn waves.
## On a LAKE / non-ocean map the two are identical (the wave offset is 0).
class_name WaterSurface
extends RefCounted

## Sentinel "no surface water here" height (matches BiomeData.NO_WATER's magnitude).
const NO_WATER: float = -1.0e9


## True when `level` is a real water height (i.e. not the NO_WATER sentinel).
static func has_water(level: float) -> bool:
	return level > -1.0e8


## The DISPLACED water surface at (x, z): the still line plus the active ocean's wave offset, so a body
## seated here rides the swell exactly as drawn. NO_WATER where there is no surface water. The wave term
## is 0 for a lake / non-ocean map, so this matches base_level_at() there.
static func level_at(x: float, z: float) -> float:
	var base: float = base_level_at(x, z)
	if not has_water(base) or _has_authored_surface() or not OceanState.is_ocean():
		return base
	var terrain: TerrainGenerator = MapContext.instance.terrain if MapContext.instance else null
	if terrain == null:
		return base
	var depth: float = base - terrain.get_height_at(x, z)
	return base + OceanState.surface_offset_at(x, z, depth)


static func _has_authored_surface() -> bool:
	return MapContext.instance != null and is_instance_valid(MapContext.instance.active_map) and MapContext.instance.active_map.has_method(&"water_still_level_at")


## Authored bed elevation or the legacy biome terrain at this coordinate.
static func bed_level_at(x:float,z:float)->float:
	if _has_authored_surface() and MapContext.instance.active_map.has_method(&"water_bed_level_at"):
		return MapContext.instance.active_map.call(&"water_bed_level_at",x,z)
	var terrain:TerrainGenerator=MapContext.instance.terrain if MapContext.instance else null
	return terrain.get_height_at(x,z) if terrain else INF


## Still waterline for contact classification, without wave displacement, or NO_WATER.
static func base_level_at(x: float, z: float) -> float:
	if _has_authored_surface():
		return MapContext.instance.active_map.call(&"water_still_level_at",x,z)
	if MapContext.instance == null:
		return NO_WATER
	var terrain: TerrainGenerator = MapContext.instance.terrain
	if terrain == null:
		return NO_WATER
	# ZoneData.territory_at (not terrain.sample_territory) so the finite map falls back to the
	# cell grid for unpainted ground — matching exactly the biome the water meshes are built
	# from. On the infinite map it resolves through ChunkTerrain to the painted biome.
	var biome: int = ZoneData.territory_at(Vector3(x, 0.0, z))
	if biome < 0:
		return NO_WATER
	if terrain is ChunkTerrain:
		# Infinite biome map: the BLENDED water surface — the same pure function the chunk water
		# meshes are built from — so the swimmable surface matches the drawn, border-feathered
		# water instead of the old per-biome snap.
		var ct: ChunkTerrain = terrain as ChunkTerrain
		var wl: float = BiomeMap.water_level_at(ct.seed_value, x, z)
		if not has_water(wl):
			return NO_WATER
		# Match the mesh's submersion guard: don't report "in water" where the ground isn't
		# actually below the surface (the shore / a cliff face the mesh doesn't flood).
		if terrain.get_height_at(x, z) >= wl - BiomeMap.gen_profile().water_min_depth:
			return NO_WATER
		return wl
	# Finite festival map: its own calibrated water line (terrain heights are HEIGHT_SCALE'd).
	if not BiomeData.has_festival_water(biome):
		return NO_WATER
	return BiomeData.festival_water_level(biome)


## The shared translucent water material — unshaded, two-sided and alpha-blended, with each
## biome's tint + opacity carried in the mesh's vertex colours. Built once and reused by
## every water mesh (ChunkManager's per-chunk meshes and WorldBuilder's festival mesh) so
## there is one water look across both maps.
static var _material: StandardMaterial3D = null

static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.vertex_color_use_as_albedo = true
		_material.albedo_color = Color.WHITE
	return _material
