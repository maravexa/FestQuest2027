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

## Plane-subdivision multiplier per VideoSettings water-quality tier (Low / Mid / High): a coarser wave
## mesh on Low, a denser one on High. Applied on top of the config's authored plane_subdivisions.
const QUALITY_SUBDIV_MULT: Array[float] = [0.6, 1.0, 1.4]

## The water body this renderer draws. Set by the owning map BEFORE add_child().
var config: WaterConfig = null

## Optional PURE height sampler `(x, z) -> ground_height`. When set (BEFORE add_child), the depth bake
## samples THIS instead of the live terrain node, and runs OFF-THREAD on JobSystem.STREAMING — so the
## whole field bakes in one worker pass and the loading veil's spinner keeps animating. The sampler MUST
## be thread-safe (e.g. a lambda over IslandOceanProvider.surface_height: a static, seed-cached noise
## field read lock-free by workers). Left unset, the bake samples MapContext.terrain on the MAIN THREAD,
## stepped under BAKE_BUDGET_MS — the safe default for finite maps, whose terrain node a worker could
## touch after a map swap has begun freeing it.
var height_sampler: Callable = Callable()

var _mat: ShaderMaterial = null
var _depth_tex: ImageTexture = null
var _region_center: Vector2 = Vector2(INF, INF)

## The depth field bake. Two paths, chosen by whether `height_sampler` is set:
##   • THREADED (height_sampler set, e.g. IslandMap) — the whole depth_tex_size² field is computed on a
##     JobSystem.STREAMING worker via a pure sampler and committed on the main thread, so the loading
##     veil's spinner animates throughout and a mid-gameplay recentre never hitches the main thread.
##   • MAIN-THREAD (no sampler, e.g. finite maps) — baked INCREMENTALLY across frames under a per-frame
##     wall-clock budget, because it samples the live terrain node, which a worker could touch after a map
##     swap has begun freeing it (finite maps carry an OceanRenderer but no ChunkManager to drain the
##     streaming lane on teardown). The very FIRST bake runs with the far larger FIRST_BAKE_BUDGET_MS so
##     it finishes in one frame behind the veil instead of dribbling out over ~50 frames; the small
##     BAKE_BUDGET_MS time-box only matters for mid-gameplay recentres.
## Either path writes into a working image and only swaps in the live depth texture + region centre when
## it COMPLETES, so an in-flight recentre never blanks the water. has_baked() reports the first completion.
const BAKE_BUDGET_MS: float = 2.0
const FIRST_BAKE_BUDGET_MS: float = 100.0
var _baked: bool = false               # true once the first full depth field has been committed
var _baking: bool = false              # true while a bake is stepping across frames
var _bake_center: Vector2 = Vector2.ZERO
var _bake_img: Image = null
var _bake_row: int = 0
var _bake_n: int = 0


func _ready() -> void:
	if config == null:
		push_warning("OceanRenderer: no config set — using defaults.")
		config = WaterConfig.new()

	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(config.plane_extent, config.plane_extent)
	var subdiv: int = _tier_subdiv()
	plane.subdivide_width = subdiv
	plane.subdivide_depth = subdiv
	mesh = plane

	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("region_size", config.plane_extent)
	_mat.set_shader_parameter("depth_encode", config.depth_encode_range)
	_mat.set_shader_parameter("shallow_depth", config.shallow_depth)
	_mat.set_shader_parameter("deep_depth", config.deep_depth)
	_mat.set_shader_parameter("murk_depth", config.murk_depth)
	_mat.set_shader_parameter("foam_band", config.foam_band)
	_mat.set_shader_parameter("foam_scale", config.foam_scale)
	_mat.set_shader_parameter("foam_scroll", config.foam_scroll_speed)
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
	_mat.set_shader_parameter("quality", VideoSettings.water_quality())
	material_override = _mat

	# Re-apply the tier live when the player changes Water Quality in the Video panel.
	if not VideoSettings.changed.is_connected(_on_video_setting_changed):
		VideoSettings.changed.connect(_on_video_setting_changed)

	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_to_group(ProfilerGroups.TERRAIN)

	# Show a neutral all-deep depth until the first real field bakes in (over the next frames), so the
	# shader samples a valid texture (open water) rather than an unset one. The plane is behind the
	# loading veil meanwhile; the bake is started here and stepped in _process.
	_install_placeholder_depth()
	var start: Vector2 = _player_xz()
	global_position = Vector3(start.x, config.sea_level, start.y)
	_begin_bake(_snapped(start))


## The plane subdivision for the active water-quality tier: the config's authored value scaled by the
## tier multiplier (coarser on Low, denser on High), clamped to at least 1.
func _tier_subdiv() -> int:
	var tier: int = VideoSettings.water_quality()
	var mult: float = QUALITY_SUBDIV_MULT[clampi(tier, 0, QUALITY_SUBDIV_MULT.size() - 1)]
	return maxi(1, int(round(float(config.plane_subdivisions) * mult)))


## Live-applies a Water Quality change: rebuilds the plane at the new density and pushes the `quality`
## uniform (which gates the shader's tier FX — ripple detail, reflection, sparkle strength). Other video
## settings are ignored here (each has its own consumer).
func _on_video_setting_changed(key: StringName) -> void:
	if key != &"" and key != &"water_quality":
		return
	if mesh is PlaneMesh:
		var plane: PlaneMesh = mesh as PlaneMesh
		var subdiv: int = _tier_subdiv()
		plane.subdivide_width = subdiv
		plane.subdivide_depth = subdiv
	if _mat != null:
		_mat.set_shader_parameter("quality", VideoSettings.water_quality())


func _process(_delta: float) -> void:
	var p: Vector2 = _player_xz()
	# Follow the player continuously — waves use WORLD coordinates in the shader, so the swell never
	# swims as the plane slides under the camera.
	global_position = Vector3(p.x, config.sea_level, p.y)
	# Step an in-progress bake a budget's worth, or start a fresh one when the player has crossed the
	# coarse depth grid. Only one bake runs at a time; the live texture + region stay put until it
	# finishes, so a mid-gameplay recentre never blanks the water.
	if _baking:
		# The threaded bake waits on its JobSystem callback (_on_bake_done) — nothing to step here.
		if not height_sampler.is_valid():
			_step_bake()
	elif _snapped(p).distance_to(_region_center) > 0.5:
		_begin_bake(_snapped(p))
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


## True once the first full depth field has been baked + committed. A map that adds an OceanRenderer
## during a veiled load (e.g. IslandMap) gates its is_content_ready() on this so the veil doesn't lift
## onto un-tinted (placeholder-deep) water.
func has_baked() -> bool:
	return _baked


## Installs a 1×1 all-deep depth texture, shown until the first real bake completes so the shader
## always samples a valid texture (deep water everywhere) instead of an unset one.
func _install_placeholder_depth() -> void:
	var img: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color(1.0, 0.0, 0.0, 1.0))   # R=1 → maximally deep
	_depth_tex = ImageTexture.create_from_image(img)
	_mat.set_shader_parameter("depth_tex", _depth_tex)
	_mat.set_shader_parameter("region_center", Vector2.ZERO)


## Starts a bake of the water-column depth (sea_level − ground) over the plane_extent square centred on
## `center`. With a height_sampler set it is submitted to a JobSystem worker (pure, off-thread) and
## committed by _on_bake_done; otherwise it bakes into a fresh working image stepped by _step_bake over
## the next frames. Either way the live texture is untouched until the bake COMPLETES.
func _begin_bake(center: Vector2) -> void:
	if _baking:
		return
	_bake_n = maxi(2, config.depth_tex_size)
	_bake_center = center
	if height_sampler.is_valid():
		_baking = true
		JobSystem.submit_streaming(
			_bake_image_pure.bind(_bake_n, center, config.plane_extent, maxf(config.depth_encode_range, 1.0), config.sea_level, height_sampler),
			_on_bake_done,
			0.0)
		return
	_bake_img = Image.create(_bake_n, _bake_n, false, Image.FORMAT_RGBA8)
	_bake_row = 0
	_baking = true


## PURE worker-thread bake: samples `sampler(x, z)` across the plane_extent square and returns the depth
## Image. Touches NO scene tree (the JobSystem purity contract) — only used when height_sampler is set.
## Mirrors _step_bake's depth encode exactly (R = depth/(2*enc)+0.5; 0.5 is the waterline).
func _bake_image_pure(n: int, center: Vector2, ext: float, enc: float, sea_level: float, sampler: Callable) -> Image:
	var img: Image = Image.create(n, n, false, Image.FORMAT_RGBA8)
	for j in range(n):
		var wz: float = center.y + (float(j) / float(n - 1) - 0.5) * ext
		for i in range(n):
			var wx: float = center.x + (float(i) / float(n - 1) - 0.5) * ext
			var ground: float = sampler.call(wx, wz)
			var r: float = clampf((sea_level - ground) / (2.0 * enc) + 0.5, 0.0, 1.0)
			img.set_pixel(i, j, Color(r, 0.0, 0.0, 1.0))
	return img


## Main-thread commit of an off-thread bake (the JobSystem callback). Swaps the freshly baked field in as
## the live depth texture exactly like _step_bake's completion branch. A null image (worker skipped after
## a map swap freed this node) just clears the baking flag.
func _on_bake_done(img: Image) -> void:
	_baking = false
	if img == null:
		return
	if not _baked:
		_depth_tex = ImageTexture.create_from_image(img)   # replaces the placeholder
	else:
		_depth_tex.update(img)
	_mat.set_shader_parameter("depth_tex", _depth_tex)
	_mat.set_shader_parameter("region_center", _bake_center)
	_region_center = _bake_center
	_baked = true


## Processes rows of the in-progress bake until this frame's BAKE_BUDGET_MS is spent, resuming where it
## left off next frame. When the last row is done it commits the working image as the live depth field
## (creating the texture on the first bake — replacing the placeholder — and updating it in place after).
func _step_bake() -> void:
	var n: int = _bake_n
	var terrain: TerrainGenerator = MapContext.instance.terrain if MapContext.instance else null
	var ext: float = config.plane_extent
	var enc: float = maxf(config.depth_encode_range, 1.0)
	# The first bake runs behind the loading veil (nothing else needs the frame), so give it a far larger
	# budget to finish in one frame instead of dribbling out over ~50; the small time-box is only to keep
	# mid-gameplay recentres from hitching.
	var budget_ms: float = BAKE_BUDGET_MS if _baked else FIRST_BAKE_BUDGET_MS
	var start_us: int = Time.get_ticks_usec()
	while _bake_row < n:
		var j: int = _bake_row
		_bake_row += 1
		var wz: float = _bake_center.y + (float(j) / float(n - 1) - 0.5) * ext
		for i in range(n):
			var wx: float = _bake_center.x + (float(i) / float(n - 1) - 0.5) * ext
			var ground: float = terrain.get_height_at(wx, wz) if terrain != null else -1.0e9
			# Encode depth into the R channel: depth/(2*enc)+0.5 → 0.5 is the waterline, >0.5 water,
			# <0.5 land. Clamped to [0,1] (out-of-range deeps/highs are cosmetic). Decoded in the shader.
			var r: float = clampf((config.sea_level - ground) / (2.0 * enc) + 0.5, 0.0, 1.0)
			_bake_img.set_pixel(i, j, Color(r, 0.0, 0.0, 1.0))
		# Time-box: stop once this frame's budget is spent; resume the remaining rows next frame.
		if float(Time.get_ticks_usec() - start_us) / 1000.0 >= budget_ms:
			return
	# Done — commit the freshly baked field as the live depth texture.
	if not _baked:
		_depth_tex = ImageTexture.create_from_image(_bake_img)   # replaces the placeholder
	else:
		_depth_tex.update(_bake_img)
	_mat.set_shader_parameter("depth_tex", _depth_tex)
	_mat.set_shader_parameter("region_center", _bake_center)
	_region_center = _bake_center
	_bake_img = null
	_baking = false
	_baked = true
