## OceanRenderer — draws a map's water as ONE camera-following flat plane (the reusable water surface
## for any FF27 overworld map that declares a constant sea level via a WaterConfig). The plane is a
## transparent sheet at sea level that extends under the land; the opaque terrain drawn in front of it
## occludes the shoreline, so the coast is pixel-perfect at any slope — no per-cell water mesh, none of
## the stair-step / air-pocket / shore-gap artefacts that approach caused. It's also a single draw call
## regardless of map size, far cheaper than the per-chunk water meshes it replaces.
##
## Colour (shallow → deep tint + a shore foam band) and wave amplitude come from a CPU-baked depth field
## (sea_level − ground), rebaked on a coarse grid as the player roams — Compatibility/GL3.3-safe, no
## screen-space depth read. Waves (OCEAN mode) are displaced in ocean.gdshader, mirrored by WaterWaves
## for buoyancy; OceanState drives the shared clock + rogue swells. LAKE mode just leaves the plane flat.
##
## Usage: a map sets `.config`, then add_child()s this. It also installs the config on OceanState so the
## swim/boat surface matches; the map clears OceanState on exit.
class_name OceanRenderer
extends MeshInstance3D

const SHADER: Shader = preload("res://ff27/shaders/ocean.gdshader")
## The depth field is re-baked when the player crosses this coarse grid (world units). Coarse keeps the
## rebake rare; the field stays valid between recentres because the baked region spans the whole plane.
const DEPTH_RECENTER: float = 128.0

## The water body this renderer draws. Set by the owning map BEFORE add_child().
var config: WaterConfig = null

var _mat: ShaderMaterial = null
var _depth_tex: ImageTexture = null
var _region_center: Vector2 = Vector2(INF, INF)


func _ready() -> void:
	if config == null:
		push_warning("OceanRenderer: no config set — using defaults.")
		config = WaterConfig.new()

	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(config.plane_extent, config.plane_extent)
	var subdiv: int = maxi(1, config.plane_subdivisions)
	plane.subdivide_width = subdiv
	plane.subdivide_depth = subdiv
	mesh = plane

	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("region_size", config.plane_extent)
	_mat.set_shader_parameter("depth_encode", config.depth_encode_range)
	_mat.set_shader_parameter("shallow_depth", config.shallow_depth)
	_mat.set_shader_parameter("deep_depth", config.deep_depth)
	_mat.set_shader_parameter("foam_band", config.foam_band)
	_mat.set_shader_parameter("col_shallow", config.color_shallow)
	_mat.set_shader_parameter("col_mid", config.color_mid)
	_mat.set_shader_parameter("col_deep", config.color_deep)
	_mat.set_shader_parameter("col_foam", config.color_foam)
	_mat.set_shader_parameter("wave_speed", config.wave_speed)
	_mat.set_shader_parameter("wave_len", config.wave_length)
	_mat.set_shader_parameter("deep_len_mult", config.deep_wave_length_mult)
	_mat.set_shader_parameter("deep_spd_mult", config.deep_wave_speed_mult)
	_mat.set_shader_parameter("wave_amp", config.wave_amplitude if config.is_ocean() else 0.0)
	_mat.set_shader_parameter("wave_time", 0.0)
	_mat.set_shader_parameter("rogue_amp", 0.0)
	_mat.set_shader_parameter("rogue_radius", config.rogue_radius)
	material_override = _mat

	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_to_group(ProfilerGroups.TERRAIN)

	var start: Vector2 = _player_xz()
	global_position = Vector3(start.x, config.sea_level, start.y)
	_bake_depth(_snapped(start))


func _process(_delta: float) -> void:
	var p: Vector2 = _player_xz()
	# Follow the player continuously — waves use WORLD coordinates in the shader, so the swell never
	# swims as the plane slides under the camera.
	global_position = Vector3(p.x, config.sea_level, p.y)
	# Re-bake the depth field only when the player crosses the coarse grid.
	var snapped: Vector2 = _snapped(p)
	if snapped.distance_to(_region_center) > 0.5:
		_bake_depth(snapped)
	# Live wave clock + rogue swell.
	_mat.set_shader_parameter("wave_time", OceanState.time)
	var rogue: Dictionary = OceanState.current_rogue()
	if rogue.is_empty():
		_mat.set_shader_parameter("rogue_amp", 0.0)
	else:
		_mat.set_shader_parameter("rogue_center", rogue["center"])
		_mat.set_shader_parameter("rogue_amp", rogue["amp"])
		_mat.set_shader_parameter("rogue_radius", rogue["radius"])


## The player's world XZ (origin before the player exists, e.g. during the first preload frame).
func _player_xz() -> Vector2:
	var player: Node3D = MapContext.instance.player if MapContext.instance else null
	if player == null:
		return Vector2.ZERO
	return Vector2(player.global_position.x, player.global_position.z)


func _snapped(p: Vector2) -> Vector2:
	return Vector2(roundf(p.x / DEPTH_RECENTER) * DEPTH_RECENTER, roundf(p.y / DEPTH_RECENTER) * DEPTH_RECENTER)


## Bakes the water-column depth (sea_level − ground) over the plane_extent square centred on `center`
## into the depth texture the shader reads. Synchronous but rare (only on a coarse-grid recentre) and
## modest (depth_tex_size² pure height samples), so it never hitches in practice.
func _bake_depth(center: Vector2) -> void:
	var n: int = maxi(2, config.depth_tex_size)
	var terrain: TerrainGenerator = MapContext.instance.terrain if MapContext.instance else null
	var img: Image = Image.create(n, n, false, Image.FORMAT_RGBA8)
	var ext: float = config.plane_extent
	var enc: float = maxf(config.depth_encode_range, 1.0)
	for j in range(n):
		var wz: float = center.y + (float(j) / float(n - 1) - 0.5) * ext
		for i in range(n):
			var wx: float = center.x + (float(i) / float(n - 1) - 0.5) * ext
			var ground: float = terrain.get_height_at(wx, wz) if terrain != null else -1.0e9
			# Encode depth into the R channel: depth/(2*enc)+0.5 → 0.5 is the waterline, >0.5 water,
			# <0.5 land. Clamped to [0,1] (out-of-range deeps/highs are cosmetic). Decoded in the shader.
			var r: float = clampf((config.sea_level - ground) / (2.0 * enc) + 0.5, 0.0, 1.0)
			img.set_pixel(i, j, Color(r, 0.0, 0.0, 1.0))
	if _depth_tex == null:
		_depth_tex = ImageTexture.create_from_image(img)
	else:
		_depth_tex.update(img)
	_mat.set_shader_parameter("depth_tex", _depth_tex)
	_mat.set_shader_parameter("region_center", center)
	_region_center = center
