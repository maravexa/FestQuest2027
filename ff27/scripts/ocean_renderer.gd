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

## Fresnel sky-reflection tunables (Mid+; the shader also holds these as defaults).
const REFLECT_STRENGTH: float = 0.5
const RIPPLE_SCALE: float = 0.35
const RIPPLE_STRENGTH: float = 0.35

## Doppler softening (see the shader's wave_drift). The wave-phase anchor chases the player but no faster
## than this (world units/sec); a sprint outruns it and the lag becomes the crest-easing drift, while a
## walk keeps it pinned (drift ~0). ~1.3× the on-foot walk speed so only sprinting softens the swell.
const WAVE_ANCHOR_FOLLOW_SPEED: float = 6.2
## Cap on how far the wave field may lag the player (world units) so the swell never drifts absurdly far.
const WAVE_DRIFT_MAX: float = 140.0

## The dedicated visual layer the water plane lives on (a single high bit), so the High-tier planar
## reflection camera can exclude it (it can't reflect its own underside). The main overworld camera renders
## all 20 layers, so the water still draws normally.
const WATER_VISUAL_LAYER: int = 20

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

## Doppler-softening anchor (lagged player XZ; seeded on the first tick).
var _wave_anchor: Vector2 = Vector2(INF, INF)
## Cached sun DirectionalLight3D for the reflection sky palette (found once; refreshed if freed).
var _sun: DirectionalLight3D = null
var _sun_searched: bool = false
## Ocean-surface FX (spawned on OCEAN maps): drifting marine fog banks + the High-tier foam spray.
var _fog: OceanFog = null
var _foam: OceanFoamSpray = null
## The High-tier true planar reflection (a second scene render); null on Low/Mid.
var _planar: PlanarReflection = null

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
	_mat.set_shader_parameter("col_seafoam", config.color_seafoam)
	_mat.set_shader_parameter("seafoam_band", config.seafoam_band)
	_mat.set_shader_parameter("seafoam_steps", config.seafoam_steps)
	_mat.set_shader_parameter("seafoam_churn", config.seafoam_churn)
	_mat.set_shader_parameter("wave_speed", config.wave_speed)
	_mat.set_shader_parameter("wave_len", config.wave_length)
	_mat.set_shader_parameter("deep_len_mult", config.deep_wave_length_mult)
	_mat.set_shader_parameter("deep_spd_mult", config.deep_wave_speed_mult)
	_mat.set_shader_parameter("wave_amp", config.wave_amplitude if config.is_ocean() else 0.0)
	_mat.set_shader_parameter("wave_time", 0.0)
	_mat.set_shader_parameter("rogue_amp", 0.0)
	_mat.set_shader_parameter("rogue_radius", config.rogue_radius)
	_mat.set_shader_parameter("quality", VideoSettings.water_quality())
	# Fresnel sky-reflection tunables + the Doppler drift + the (initially off) planar-mirror toggle.
	_mat.set_shader_parameter("reflect_strength", REFLECT_STRENGTH)
	_mat.set_shader_parameter("ripple_scale", RIPPLE_SCALE)
	_mat.set_shader_parameter("ripple_strength", RIPPLE_STRENGTH)
	_mat.set_shader_parameter("wave_drift", Vector2.ZERO)
	_mat.set_shader_parameter("use_planar", false)
	material_override = _mat

	# Re-apply the tier live when the player changes Water Quality in the Video panel.
	if not VideoSettings.changed.is_connected(_on_video_setting_changed):
		VideoSettings.changed.connect(_on_video_setting_changed)

	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Put the water on its own visual layer so the planar-reflection camera can exclude it.
	layers = 1 << (WATER_VISUAL_LAYER - 1)
	add_to_group(ProfilerGroups.TERRAIN)

	# Ocean-surface FX: drifting marine fog banks (Mid+) + (High-tier) foam spray. Ocean-mode maps only.
	if config.is_ocean():
		_foam = OceanFoamSpray.new()
		_foam.sea_level = config.sea_level
		add_child(_foam)
	_apply_fog_tier()
	_apply_planar_tier()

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
	# Create / free the marine fog banks + the true planar reflection as the tier crosses the
	# Mid / High thresholds.
	_apply_fog_tier()
	_apply_planar_tier()


func _process(delta: float) -> void:
	var p: Vector2 = _player_xz()
	# Follow the player continuously — waves use WORLD coordinates in the shader, so the swell never
	# swims as the plane slides under the camera.
	global_position = Vector3(p.x, config.sea_level, p.y)
	# Doppler softening + the live reflection palette (camera + sky + sun).
	_update_wave_drift(p, delta)
	_update_reflection_uniforms()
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


# ── Doppler softening + reflection palette ─────────────────────────────────────────────────────────

## Grows / decays the wave_drift the shader subtracts from the swell sampling position. The anchor chases
## the player capped at WAVE_ANCHOR_FOLLOW_SPEED: a sprint outruns it (the lag becomes drift, easing the
## crest traversal), a walk keeps it pinned (drift ~0). Decays to 0 as the player slows, so the swell
## re-settles onto its true world phase — softening the "waves whip by when I sprint on the shore" effect.
func _update_wave_drift(p: Vector2, delta: float) -> void:
	if _wave_anchor.x == INF:
		_wave_anchor = p
	# While sailing, the boat samples the TRUE buoyant surface — the drawn swell must match it, so no drift
	# (the boat's gentler BOAT_SPRINT_MULT already tames its traversal Doppler). Snap the anchor + clear it.
	var player: Node3D = MapContext.instance.player if MapContext.instance else null
	if player != null and player.has_method("is_boating") and player.is_boating():
		_wave_anchor = p
		_mat.set_shader_parameter("wave_drift", Vector2.ZERO)
		return
	var to_player: Vector2 = p - _wave_anchor
	var max_step: float = WAVE_ANCHOR_FOLLOW_SPEED * maxf(delta, 0.0)
	if max_step > 0.0 and to_player.length() > max_step:
		_wave_anchor += to_player.normalized() * max_step
	else:
		_wave_anchor = p
	var drift: Vector2 = (p - _wave_anchor).limit_length(WAVE_DRIFT_MAX)
	_mat.set_shader_parameter("wave_drift", drift)


## Feeds the reflection its live palette each frame: the camera position (for the fresnel view angle), the
## sky top/horizon colours + sun (so the water mirrors the day/night sky), and — on High — the planar
## mirror texture. Falls back to the shader's authored sky defaults when the environment can't be read.
func _update_reflection_uniforms() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		_mat.set_shader_parameter("cam_pos", cam.global_position)
	var env: Environment = _world_environment()
	if env != null and env.sky != null and env.sky.sky_material != null:
		var sm: Material = env.sky.sky_material
		if sm is ProceduralSkyMaterial:
			var pm: ProceduralSkyMaterial = sm as ProceduralSkyMaterial
			_mat.set_shader_parameter("sky_top_color", pm.sky_top_color)
			_mat.set_shader_parameter("sky_horizon_color", pm.sky_horizon_color)
		elif sm is ShaderMaterial:
			var shm: ShaderMaterial = sm as ShaderMaterial
			var top: Variant = shm.get_shader_parameter("sky_top_color")
			var hor: Variant = shm.get_shader_parameter("sky_horizon_color")
			if top is Color:
				_mat.set_shader_parameter("sky_top_color", top)
			if hor is Color:
				_mat.set_shader_parameter("sky_horizon_color", hor)
	var sun: DirectionalLight3D = _sun_light()
	if sun != null:
		# The vector TOWARD the sun is +Z of the light's basis (a DirectionalLight emits along its −Z).
		_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z.normalized())
		_mat.set_shader_parameter("sun_color", sun.light_color)


## The active world's Environment (from the WorldEnvironment node), or null.
func _world_environment() -> Environment:
	var w: World3D = get_world_3d()
	return w.environment if w != null else null


## The scene's sun (first DirectionalLight3D) — found once and cached; its transform is read live so the
## reflection's sun streak tracks the day/night cycle.
func _sun_light() -> DirectionalLight3D:
	if _sun != null and is_instance_valid(_sun):
		return _sun
	if _sun_searched:
		return null
	_sun_searched = true
	_sun = _find_dir_light(get_tree().root)
	return _sun


## Depth-first search for the first DirectionalLight3D under `n` (used once to cache the sun).
func _find_dir_light(n: Node) -> DirectionalLight3D:
	if n is DirectionalLight3D:
		return n as DirectionalLight3D
	for c: Node in n.get_children():
		var found: DirectionalLight3D = _find_dir_light(c)
		if found != null:
			return found
	return null


## Creates the drifting marine fog banks when Water Quality is Medium+ (and this is an ocean map), or frees
## them on Low — the fog billboards are a Mid+ ocean FX, so Low keeps the tuned cheap plane only.
func _apply_fog_tier() -> void:
	var want: bool = config != null and config.is_ocean() and VideoSettings.water_quality() >= 1
	if want and _fog == null:
		_fog = OceanFog.new()
		_fog.sea_level = config.sea_level
		add_child(_fog)
	elif not want and _fog != null:
		_fog.queue_free()
		_fog = null


## Creates the High-tier planar reflection when Water Quality is High (and this is an ocean map), or frees
## it otherwise, toggling the shader's use_planar so it falls back to the Mid fresnel-sky reflection.
func _apply_planar_tier() -> void:
	var want: bool = config != null and config.is_ocean() and VideoSettings.water_quality() >= 2
	if want and _planar == null:
		_planar = PlanarReflection.new()
		_planar.name = "PlanarReflection"
		_planar.sea_level = config.sea_level
		_planar.exclude_mask = 0xFFFFF & ~(1 << (WATER_VISUAL_LAYER - 1))
		add_child(_planar)
		_mat.set_shader_parameter("reflection_tex", _planar.texture())
		_mat.set_shader_parameter("use_planar", true)
	elif not want and _planar != null:
		_mat.set_shader_parameter("use_planar", false)
		_planar.queue_free()
		_planar = null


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
