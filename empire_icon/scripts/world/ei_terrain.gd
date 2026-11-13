## EITerrain — bounded, procedural map generator for Empire Icon.
##
## Unlike the FF27 overworld (a streamed/zone-driven world coupled to ZoneData), an RTS match
## needs a small BOUNDED map of a chosen TYPE. This generator bakes an elevation grid from a
## map-type formula + seed, builds a single vertex-colored terrain mesh (one draw call) plus a
## water plane, and answers height/land queries by bilinear-sampling its grid. Callers may pin sampling spacing for authority
## and configure a separate instance for display tessellation.
##
## Mirrors TerrainGenerator's shape (resolution grid, vertex colors, get_height_at) without its
## ZoneData coupling, so Empire Icon stays self-contained and deletable.
class_name EITerrain
extends RefCounted

## The battlefield shapes. Defined in ei_map_type.gd so data-side code (EILibrary, and through it
## ModLoader) can name a map type without pulling this 3D mesh builder in at parse time —
## see EIMapType's docs and BuildProfile.has_3d.
const MapType = EIMapType.MapType

## FASTEST8 (the "Fastest Map 8" hub-and-spoke arena) geometry, as fractions of half_size so the
## shape scales with the map. Eight spokes (4 cardinal + 4 diagonal) radiate from a central hub,
## each joined to it by a THIN land bridge and capped by a wide command-center PAD at its far end.
## Everything off the hub/bridges/pads sits below the waterline (rendered as glowing lava). The base
## positions (fastest8_base_positions) reuse FASTEST8_PAD_DIST_FRAC so bases land dead-center on the
## pads. Keep these in sync — the pad disks in _fastest8_land_field and the base ring share them.
const FASTEST8_HUB_FRAC: float = 0.17       ## central hub disk radius
const FASTEST8_PAD_FRAC: float = 0.17       ## command-center pad disk radius
const FASTEST8_PAD_DIST_FRAC: float = 0.74  ## distance from center to each pad's center
const FASTEST8_BRIDGE_FRAC: float = 0.05    ## half-width of the thin land bridges

const WATER_LEVEL: float = 0.0
## A point counts as land (for spawning/placement) a little above the waterline.
const LAND_MARGIN: float = 0.35
## Target world units between grid samples, by the player's Terrain Density setting (Conservative /
## Balanced / High); resolution is derived from the map size and this spacing. The skirmish maps are
## large (half_size 320–400 ⇒ 640–800 units across), so MAX_RES is high enough that these spacings
## are actually reached rather than clamped — the old MAX_RES of 130 forced ~5–6u on every map,
## which read as conspicuously low-poly. MAX_RES 280 caps the single battlefield mesh near ~157k
## triangles, inside the integrated-GPU budget.
const SPACING_BY_DENSITY: Array[float] = [6.0, 4.0, 3.0]  # Conservative, Balanced, High
const MIN_RES: int = 48
const MAX_RES: int = 280

# Elevation tiers for vertex coloring.
const COL_SAND := Color(0.76, 0.70, 0.50)
const COL_GRASS := Color(0.34, 0.45, 0.27)
const COL_ROCK := Color(0.40, 0.38, 0.35)
const COL_SNOW := Color(0.90, 0.90, 0.93)
const COL_DEEP := Color(0.12, 0.20, 0.30)

var map_type: int = MapType.ISLAND
var half_size: float = 60.0
var res: int = 80
var step: float = 1.5

## Water-plane appearance (defaults = the ordinary blue sea). A map can override these before
## build_water() so, e.g., FASTEST8 renders a red, self-lit LAVA sea between its spokes.
var water_albedo: Color = Color(0.18, 0.36, 0.55, 0.72)
var water_emission: Color = Color(0.0, 0.0, 0.0)
var water_emission_energy: float = 0.0  # > 0 turns the plane into a glowing (emissive) surface
var water_roughness: float = 0.2

var _noise := FastNoiseLite.new()
var _noise2 := FastNoiseLite.new()
## Baked elevation grid, row-major, (res+1) x (res+1). Index = iz * (res+1) + ix.
var _elev: PackedFloat32Array = PackedFloat32Array()


func configure(type: int, seed: int, map_half_size: float, sampling_spacing: float = 0.0) -> void:
	map_type = type
	half_size = map_half_size
	res = clampi(int(half_size * 2.0 / (sampling_spacing if sampling_spacing > 0.0 else _target_spacing())), MIN_RES, MAX_RES)
	step = (half_size * 2.0) / float(res)

	_noise.seed = seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 4
	_noise.frequency = 0.012

	_noise2.seed = seed + 91
	_noise2.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise2.frequency = 0.05

	_bake()


## Target vertex spacing for the player's current Terrain Density setting (defaults to Balanced if
## VideoSettings isn't available, e.g. a tool/headless context).
func _target_spacing() -> float:
	if VideoSettings == null:
		return SPACING_BY_DENSITY[1]
	return SPACING_BY_DENSITY[clampi(VideoSettings.terrain_density(), 0, SPACING_BY_DENSITY.size() - 1)]


# ---------------------------------------------------------------------------
# Elevation
# ---------------------------------------------------------------------------

func _bake() -> void:
	_elev = PackedFloat32Array()
	_elev.resize((res + 1) * (res + 1))
	for iz in range(res + 1):
		for ix in range(res + 1):
			var x: float = -half_size + float(ix) * step
			var z: float = -half_size + float(iz) * step
			_elev[iz * (res + 1) + ix] = _raw_elevation(x, z)


## Raw map elevation (can be negative = underwater) for a world point.
func _raw_elevation(x: float, z: float) -> float:
	var n: float = _noise.get_noise_2d(x, z) * 0.5 + 0.5        # 0..1 fbm
	var detail: float = _noise2.get_noise_2d(x, z) * 0.5 + 0.5  # 0..1
	var d: float = Vector2(x, z).length() / half_size           # 0 center .. ~1.41 corner
	match map_type:
		MapType.MEADOWS:
			# Almost all land to the edge, gentle rolling hills, thin water rim.
			var fo: float = clampf(1.0 - smoothstep(0.82, 1.06, d), 0.0, 1.0)
			return fo * (1.2 + n * 3.0) - (1.0 - fo) * 3.0
		MapType.ARCHIPELAGO:
			# Noise dampened toward the edges → scattered islands in open water.
			var fo2: float = clampf(1.0 - smoothstep(0.45, 1.05, d), 0.0, 1.0)
			var v: float = n * fo2
			return (v - 0.46) * 16.0 + (detail - 0.5) * 1.5
		MapType.HIGHLANDS:
			# Big land mass with tall ridged hills.
			var fo3: float = clampf(1.0 - smoothstep(0.85, 1.1, d), 0.0, 1.0)
			var ridged: float = 1.0 - absf(n * 2.0 - 1.0)  # 0..1, peaks mid-band
			return fo3 * (2.0 + ridged * 13.0 + detail * 1.5) - (1.0 - fo3) * 3.5
		MapType.FASTEST8:
			# Hub-and-spoke arena: a central hub + 8 thin land bridges out to 8 wide pads, all raised
			# well above the waterline; everything else drops into a deep lava sea. `field` is how far
			# INSIDE the land silhouette a point is (world units); ramp it smoothly across the coast so
			# the shore isn't a vertical cliff (units wade / the cursor picks cleanly at the edges).
			var field: float = _fastest8_land_field(x, z)
			var ramp: float = smoothstep(-3.0, 1.5, field)  # 0 in the lava gap → 1 on solid land
			var land_h: float = 1.9 + n * 0.9 + detail * 0.5
			return lerpf(-5.0, land_h, ramp)
		_:  # ISLAND
			# One central landmass with an irregular coastline, sea all around.
			var fo4: float = clampf(1.0 - smoothstep(0.5, 0.98, d), 0.0, 1.0)
			return fo4 * (1.5 + n * 6.0) - (1.0 - fo4) * 4.0


## Signed "landness" for the FASTEST8 map: > 0 inside the land silhouette (hub disk ∪ the 8 thin
## bridges ∪ the 8 command-center pads), and increasingly negative out in the lava gaps. The value is
## roughly world-unit distance inside/outside the coast, so _raw_elevation can ramp a smooth shore.
func _fastest8_land_field(x: float, z: float) -> float:
	var hub_r: float = FASTEST8_HUB_FRAC * half_size
	var pad_c: float = FASTEST8_PAD_DIST_FRAC * half_size
	var pad_r: float = FASTEST8_PAD_FRAC * half_size
	var bridge_hw: float = FASTEST8_BRIDGE_FRAC * half_size
	# Start with the central hub disk.
	var field: float = hub_r - Vector2(x, z).length()
	for k in range(8):
		var ang: float = deg_to_rad(45.0 * float(k))
		var dx: float = cos(ang)
		var dz: float = sin(ang)
		var proj: float = x * dx + z * dz  # distance along the spoke axis
		if proj <= 0.0:
			continue  # this spoke points the other way
		# Thin bridge running from the hub out to the pad (only along the spoke's own axis band).
		if proj <= pad_c:
			var perp: float = -x * dz + z * dx
			field = maxf(field, bridge_hw - absf(perp))
		# Wide command-center pad disk at the spoke's far end.
		var to_pad := Vector2(x - dx * pad_c, z - dz * pad_c)
		field = maxf(field, pad_r - to_pad.length())
	return field


## The eight command-center pad centers (spoke ends) for the FASTEST8 map — where each faction's base
## is seated. Order is cardinal/diagonal by 45° steps; EIWorld spreads factions across them.
func fastest8_base_positions() -> Array:
	var out: Array = []
	var pad_c: float = FASTEST8_PAD_DIST_FRAC * half_size
	for k in range(8):
		var ang: float = deg_to_rad(45.0 * float(k))
		out.append(Vector3(cos(ang) * pad_c, 0.0, sin(ang) * pad_c))
	return out


func height_at(x: float, z: float) -> float:
	# Bilinear-sample the baked grid (matches the mesh exactly).
	var fx: float = (x + half_size) / step
	var fz: float = (z + half_size) / step
	var ix: int = clampi(int(floor(fx)), 0, res - 1)
	var iz: int = clampi(int(floor(fz)), 0, res - 1)
	var tx: float = clampf(fx - float(ix), 0.0, 1.0)
	var tz: float = clampf(fz - float(iz), 0.0, 1.0)
	var w: int = res + 1
	var h00: float = _elev[iz * w + ix]
	var h10: float = _elev[iz * w + ix + 1]
	var h01: float = _elev[(iz + 1) * w + ix]
	var h11: float = _elev[(iz + 1) * w + ix + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func is_land(x: float, z: float) -> bool:
	return height_at(x, z) > WATER_LEVEL + LAND_MARGIN


## True if the ring at `radius` around (x,z) straddles the coast — some land AND some water — so a
## dock can sit half on the shore and half in the sea.
func is_shoreline(x: float, z: float, radius: float) -> bool:
	var has_land: bool = false
	var has_water: bool = false
	for a in range(0, 360, 45):
		var rad: float = deg_to_rad(float(a))
		var px: float = x + cos(rad) * radius
		var pz: float = z + sin(rad) * radius
		if is_land(px, pz):
			has_land = true
		else:
			has_water = true
		if has_land and has_water:
			return true
	return false


## Nearest water point to (x,z) (returns the point itself if it is already water). Used to seat ships
## and to snap ship move/rally targets so they never path onto land.
func nearest_water(x: float, z: float) -> Vector3:
	if not is_land(x, z):
		return Vector3(x, WATER_LEVEL, z)
	for r in range(2, int(half_size), 2):
		for a in range(0, 360, 30):
			var rad: float = deg_to_rad(float(a))
			var px: float = x + cos(rad) * float(r)
			var pz: float = z + sin(rad) * float(r)
			if absf(px) <= half_size and absf(pz) <= half_size and not is_land(px, pz):
				return Vector3(px, WATER_LEVEL, pz)
	return Vector3(x, WATER_LEVEL, z)


## Average XZ direction from (x,z) toward the surrounding water (for orienting a dock + spawning
## ships on its seaward side); falls back to +Z if no water is found within `radius`.
func water_direction(x: float, z: float, radius: float) -> Vector3:
	var acc := Vector3.ZERO
	for a in range(0, 360, 30):
		var rad: float = deg_to_rad(float(a))
		var dir := Vector3(cos(rad), 0.0, sin(rad))
		if not is_land(x + dir.x * radius, z + dir.z * radius):
			acc += dir
	if acc.length() < 0.001:
		return Vector3(0.0, 0.0, 1.0)
	return acc.normalized()


## Walk from `start` toward `toward` and return the first land point (start clamped into bounds).
## Falls back to the center if the whole line is water.
func nearest_land(start: Vector3, toward: Vector3 = Vector3.ZERO) -> Vector3:
	var s := Vector3(clampf(start.x, -half_size, half_size), 0.0, clampf(start.z, -half_size, half_size))
	var to_dir := Vector3(toward.x - s.x, 0.0, toward.z - s.z)
	var dist: float = to_dir.length()
	if dist < 0.01:
		return s if is_land(s.x, s.z) else Vector3.ZERO
	to_dir /= dist
	var t: float = 0.0
	while t <= dist:
		var p := s + to_dir * t
		if is_land(p.x, p.z):
			return Vector3(p.x, 0.0, p.z)
		t += 2.0
	# Fallback: ring-search outward from the start for the nearest land cell.
	for r in range(2, int(half_size), 3):
		for a in range(0, 360, 20):
			var rad: float = deg_to_rad(float(a))
			var p := Vector3(s.x + cos(rad) * float(r), 0.0, s.z + sin(rad) * float(r))
			if absf(p.x) <= half_size and absf(p.z) <= half_size and is_land(p.x, p.z):
				return p
	return Vector3.ZERO


# ---------------------------------------------------------------------------
# Mesh building
# ---------------------------------------------------------------------------

func build_terrain_mesh() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(res):
		for ix in range(res):
			var x0: float = -half_size + float(ix) * step
			var z0: float = -half_size + float(iz) * step
			var x1: float = x0 + step
			var z1: float = z0 + step
			var v00 := Vector3(x0, height_at(x0, z0), z0)
			var v10 := Vector3(x1, height_at(x1, z0), z0)
			var v01 := Vector3(x0, height_at(x0, z1), z1)
			var v11 := Vector3(x1, height_at(x1, z1), z1)
			_emit_tri(st, v00, v01, v11)
			_emit_tri(st, v00, v11, v10)
	var mesh: ArrayMesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED  # winding-agnostic; normals set analytically
	mi.material_override = mat
	return mi


func _emit_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for v: Vector3 in [a, b, c]:
		st.set_color(_color_for(v.y))
		st.set_normal(_normal_at(v.x, v.z))
		st.add_vertex(v)


func _color_for(y: float) -> Color:
	if y < WATER_LEVEL:
		return COL_DEEP
	if y < 0.8:
		return COL_SAND
	if y < 3.5:
		return COL_GRASS
	if y < 8.0:
		return COL_ROCK
	return COL_SNOW


func _normal_at(x: float, z: float) -> Vector3:
	var e: float = step * 0.6
	var hl: float = height_at(x - e, z)
	var hr: float = height_at(x + e, z)
	var hd: float = height_at(x, z - e)
	var hu: float = height_at(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


func build_water() -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(half_size * 2.3, half_size * 2.3)
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = plane
	mi.position = Vector3(0.0, WATER_LEVEL, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = water_albedo
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = water_roughness
	mat.metallic = 0.3
	# A glowing sea (e.g. FASTEST8's lava): light the plane itself so the gaps read as molten.
	if water_emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = water_emission
		mat.emission_energy_multiplier = water_emission_energy
		mat.metallic = 0.0
	mi.material_override = mat
	return mi
