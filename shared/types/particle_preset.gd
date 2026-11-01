class_name ParticlePreset
extends Resource
## Serializable 2D particle tuning shared by runtime effects and the live Particle Editor.

enum Blend { MIX, ADD }
enum Palette { SINGLE, RAINBOW }
enum EmissionShape { RECTANGLE, CIRCLE, POINT, RING }
enum TextureShape { GLOW, FLAME, SPARK, FROST, SMOKE, SHARD, DROPLET, LEAF, STREAK }
enum VisualMode { PARTICLES, LIGHTNING_BOLT, ELECTRIC_SCATTER, ELECTRIC_BALL, CENTER_EXPLOSION }
enum PathStyle { LEGACY, BEAM, FIRE_BEAM, LIGHTNING_BEAM, LIGHTNING_BOLT, CENTER_IMPACT, ARROW }

@export var path_style: PathStyle = PathStyle.LEGACY
@export_enum("Static", "Forward", "Backward") var beam_flow: int = 0
@export_range(0, 600, 5) var beam_flow_velocity: float = 60.0
@export var beam_core_visible: bool = true
@export_enum("Orbit", "Twisted pair") var beam_orbit_pattern: int = 0
@export_range(0.25, 3.0, 0.25) var beam_density: float = 1.0

## Zero preserves older fixed-pixel resources; positive values normalize all spatial tuning.
@export var reference_extent: float = 0.0

enum ScaleCurve { CONSTANT, GROW, SHRINK, BURST }

const PathVisual = preload("res://shared/vfx/combat_path_visual.gd")
const LightningVisual = preload("res://shared/ui/particle_editor/particle_lightning_2d.gd")

@export var preset_id: String = "new_particle"
@export var display_name: String = "New Particle"
@export var amount: int = 68
@export var lifetime: float = 0.96
@export_range(0.0, 1.0, 0.01) var explosiveness: float = 0.8
@export var emission_width: float = 0.92
@export var emission_height: float = 0.84
@export var emission_shape: EmissionShape = EmissionShape.RECTANGLE
@export_range(0.0, 0.95, 0.01) var emission_inner_ratio: float = 0.72
@export var origin_y: float = -0.5
@export var direction_degrees: float = 0.0
@export_range(0.0, 180.0, 1.0) var spread: float = 48.0
@export var gravity: Vector2 = Vector2(0, -6)
@export var velocity_min: float = 10.0
@export var velocity_max: float = 40.0
@export var linear_accel_min: float = 0.0
@export var linear_accel_max: float = 0.0
@export var radial_accel_min: float = 0.0
@export var radial_accel_max: float = 0.0
@export var tangential_accel_min: float = 0.0
@export var tangential_accel_max: float = 0.0
@export var damping_min: float = 0.0
@export var damping_max: float = 0.0
@export var orbit_velocity_min: float = 0.0
@export var orbit_velocity_max: float = 0.0
@export var angle_min: float = 0.0
@export var angle_max: float = 0.0
@export var angular_velocity_min: float = 0.0
@export var angular_velocity_max: float = 0.0
@export var scale_min: float = 0.85
@export var scale_max: float = 2.35
@export var scale_curve: ScaleCurve = ScaleCurve.CONSTANT
@export_range(0.0, 2.0, 0.01) var brightness: float = 0.68
@export_range(0.0, 1.0, 0.01) var opacity: float = 0.76
@export_range(0.0, 0.49, 0.01) var fade_in: float = 0.12
@export_range(0.51, 1.0, 0.01) var fade_out: float = 0.68
@export var blend_mode: Blend = Blend.ADD
@export var palette_mode: Palette = Palette.SINGLE
@export var base_color: Color = Color("ff3426")
@export var palette_colors: PackedColorArray = PackedColorArray()
## When enabled, runtime effects replace the authored palette with the event's element colour.
## Shape, motion and brightness remain authored, so one generic preset can serve every TCG element.
@export var inherit_element_color: bool = false
@export_range(8, 64, 1) var texture_size: int = 24
@export_range(0.5, 5.0, 0.05) var glow_power: float = 2.0
@export var texture_shape: TextureShape = TextureShape.GLOW
## Tracer-only presentation hint. Path-bound presets decorate the readable damage tracer instead of
## replacing it with a projectile spray; impacts and editor previews retain the authored emitter.
@export var path_bound_tracer: bool = false
@export var visual_mode: VisualMode = VisualMode.PARTICLES
@export var bolt_length: float = 1.25
@export var bolt_width: float = 4.0
@export_range(3, 48, 1) var bolt_segments: int = 14
@export var bolt_jitter: float = 0.08
@export var bolt_arc: float = 0.18
@export_range(0, 8, 1) var bolt_branches: int = 2
@export var bolt_refresh_rate: float = 22.0
var _texture_cache: Texture2D
var _texture_signature := ""

func apply_to(particles: CPUParticles2D, extent: float, colors: PackedColorArray = PackedColorArray()) -> void:
	particles.amount = maxi(1, amount)
	particles.lifetime = maxf(0.05, lifetime)
	particles.one_shot = true
	particles.explosiveness = clampf(explosiveness, 0.0, 1.0)
	match emission_shape:
		EmissionShape.CIRCLE:
			particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
			particles.emission_sphere_radius = extent * minf(emission_width, emission_height) * 0.5
		EmissionShape.POINT:
			particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINT
		EmissionShape.RING:
			particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINTS
			particles.emission_points = _make_ring_points(extent)
		_:
			particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	particles.emission_rect_extents = Vector2(extent * emission_width * 0.5, extent * emission_height * 0.5)
	particles.direction = Vector2.UP.rotated(deg_to_rad(direction_degrees))
	particles.spread = clampf(spread, 0.0, 180.0)
	particles.gravity = gravity
	particles.initial_velocity_min = maxf(0.0, velocity_min)
	particles.initial_velocity_max = maxf(particles.initial_velocity_min, velocity_max)
	particles.linear_accel_min = minf(linear_accel_min, linear_accel_max)
	particles.linear_accel_max = maxf(linear_accel_min, linear_accel_max)
	particles.radial_accel_min = minf(radial_accel_min, radial_accel_max)
	particles.radial_accel_max = maxf(radial_accel_min, radial_accel_max)
	particles.tangential_accel_min = minf(tangential_accel_min, tangential_accel_max)
	particles.tangential_accel_max = maxf(tangential_accel_min, tangential_accel_max)
	particles.damping_min = minf(damping_min, damping_max)
	particles.damping_max = maxf(damping_min, damping_max)
	particles.orbit_velocity_min = minf(orbit_velocity_min, orbit_velocity_max)
	particles.orbit_velocity_max = maxf(orbit_velocity_min, orbit_velocity_max)
	particles.angle_min = minf(angle_min, angle_max)
	particles.angle_max = maxf(angle_min, angle_max)
	particles.angular_velocity_min = minf(angular_velocity_min, angular_velocity_max)
	particles.angular_velocity_max = maxf(angular_velocity_min, angular_velocity_max)
	particles.scale_amount_min = maxf(0.01, scale_min)
	particles.scale_amount_max = maxf(particles.scale_amount_min, scale_max)
	particles.scale_amount_curve = _make_scale_curve()
	particles.color = Color(brightness, brightness, brightness, opacity)
	particles.color_initial_ramp = make_palette(colors)
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, clampf(fade_in, 0.0, 0.49), clampf(fade_out, 0.51, 1.0), 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0.72), Color(1, 1, 1, 0)])
	particles.color_ramp = fade
	particles.texture = make_texture()
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD if blend_mode == Blend.ADD else CanvasItemMaterial.BLEND_MODE_MIX
	particles.material = material
	var ratio := spatial_ratio(extent)
	particles.scale_amount_min *= ratio
	particles.scale_amount_max *= ratio
	particles.gravity *= ratio
	particles.initial_velocity_min *= ratio
	particles.initial_velocity_max *= ratio
	for key: String in ["linear_accel_min", "linear_accel_max", "radial_accel_min", "radial_accel_max", "tangential_accel_min", "tangential_accel_max", "damping_min", "damping_max"]:
		particles.set(key, float(particles.get(key)) * ratio)

func spatial_ratio(extent: float) -> float:
	return maxf(0.01, extent / reference_extent) if reference_extent > 0.0 else 1.0

func make_palette(override_colors: PackedColorArray = PackedColorArray()) -> Gradient:
	var colors := override_colors if not override_colors.is_empty() else palette_colors
	if colors.is_empty():
		colors = PackedColorArray([base_color.darkened(0.34), base_color.darkened(0.12),
			base_color.lightened(0.14), base_color.lightened(0.32)])
	var gradient := Gradient.new()
	var offsets := PackedFloat32Array()
	for index in colors.size():
		offsets.append(float(index) / maxf(1.0, float(colors.size() - 1)))
	gradient.offsets = offsets
	gradient.colors = colors
	return gradient

func make_texture() -> Texture2D:
	var edge := clampi(texture_size, 8, 64)
	var signature := "%d:%.3f:%d" % [edge, glow_power, texture_shape]
	if _texture_cache != null and _texture_signature == signature:
		return _texture_cache
	var center := (edge - 1) * 0.5
	var image := Image.create(edge, edge, false, Image.FORMAT_RGBA8)
	for y in edge:
		for x in edge:
			var point := Vector2(x - center, y - center) / maxf(center, 1.0)
			var alpha := _texture_alpha(point)
			image.set_pixel(x, y, Color(1, 1, 1, alpha))
	_texture_cache = ImageTexture.create_from_image(image)
	_texture_signature = signature
	return _texture_cache

func make_companion(extent: float, color: Color = Color.TRANSPARENT) -> Node2D:
	if path_style != PathStyle.LEGACY:
		var path := PathVisual.new()
		path.centered = true
		path.configure(path_style, extent, extent / 100.0, base_color if color.a <= 0.0 else color, lifetime, 3, preload("res://shared/vfx/beam_parameters.gd").read(self))
		return path
	if visual_mode == VisualMode.CENTER_EXPLOSION:
		var burst := PathVisual.new()
		burst.configure(5, extent, extent / 100.0, base_color if color.a <= 0.0 else color, lifetime, 3, preload("res://shared/vfx/beam_parameters.gd").read(self))
		return burst
	if visual_mode == VisualMode.PARTICLES:
		return null
	var visual: Node2D = LightningVisual.new()
	visual.configure(self, extent, base_color if color.a <= 0.0 else color)
	return visual

func _make_ring_points(extent: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var outer := Vector2(extent * emission_width * 0.5, extent * emission_height * 0.5)
	var inner := clampf(emission_inner_ratio, 0.0, 0.95)
	# Two deterministic elliptical bands give CPU particles a filled annulus without a texture mask.
	for band: float in [inner, lerpf(inner, 1.0, 0.55), 1.0]:
		for index in 32:
			var radians := TAU * float(index) / 32.0
			points.append(Vector2(cos(radians) * outer.x * band, sin(radians) * outer.y * band))
	return points

func _make_scale_curve() -> Curve:
	if scale_curve == ScaleCurve.CONSTANT:
		return null
	var curve := Curve.new()
	match scale_curve:
		ScaleCurve.GROW:
			curve.add_point(Vector2(0.0, 0.08))
			curve.add_point(Vector2(0.35, 0.72))
			curve.add_point(Vector2(1.0, 1.0))
		ScaleCurve.SHRINK:
			curve.add_point(Vector2(0.0, 1.0))
			curve.add_point(Vector2(0.72, 0.68))
			curve.add_point(Vector2(1.0, 0.04))
		_:
			curve.add_point(Vector2(0.0, 0.06))
			curve.add_point(Vector2(0.18, 1.0))
			curve.add_point(Vector2(0.68, 0.72))
			curve.add_point(Vector2(1.0, 0.04))
	return curve

func _texture_alpha(point: Vector2) -> float:
	match texture_shape:
		TextureShape.FLAME:
			# A soft teardrop: narrow at the top, broad and rounded at the base.
			var vertical := clampf((point.y + 1.0) * 0.5, 0.0, 1.0)
			var half_width := 0.08 + sin(vertical * PI) * 0.54 + vertical * 0.16
			var edge_distance := absf(point.x) / maxf(half_width, 0.01)
			var silhouette := 1.0 - maxf(edge_distance, absf(point.y + 0.12) * 0.78)
			return pow(clampf(silhouette, 0.0, 1.0), glow_power * 0.72)
		TextureShape.SPARK:
			var diamond := absf(point.x) + absf(point.y)
			var cross_distance := minf(absf(point.x), absf(point.y))
			var core := clampf(1.0 - point.length() * 1.8, 0.0, 1.0)
			var rays := clampf(1.0 - cross_distance * 11.0, 0.0, 1.0) * clampf(1.15 - diamond, 0.0, 1.0)
			return pow(maxf(core, rays), glow_power * 0.65)
		TextureShape.FROST:
			var radius := point.length()
			var arm_distance := 1.0
			for arm in 3:
				arm_distance = minf(arm_distance, absf(point.rotated(float(arm) * PI / 3.0).y))
			var arms := clampf(1.0 - arm_distance * 13.0, 0.0, 1.0) * clampf(1.05 - radius, 0.0, 1.0)
			var crystal := clampf(1.0 - radius * 2.4, 0.0, 1.0)
			return pow(maxf(arms, crystal), glow_power * 0.7)
		TextureShape.SMOKE:
			var cloud := 0.0
			for lobe: Vector3 in [Vector3(-0.34, 0.12, 0.56), Vector3(0.24, 0.18, 0.64),
					Vector3(-0.04, -0.28, 0.68), Vector3(0.04, 0.34, 0.62)]:
				cloud = maxf(cloud, 1.0 - point.distance_to(Vector2(lobe.x, lobe.y)) / lobe.z)
			return pow(clampf(cloud, 0.0, 1.0), glow_power * 0.55)
		TextureShape.SHARD:
			var shard := 1.0 - maxf(absf(point.x) * 3.8, absf(point.y + point.x * 0.2))
			return pow(clampf(shard, 0.0, 1.0), glow_power * 0.65)
		TextureShape.DROPLET:
			var vertical := clampf((point.y + 1.0) * 0.5, 0.0, 1.0)
			var half_width := 0.04 + sin(vertical * PI) * 0.42
			var drop := 1.0 - maxf(absf(point.x) / maxf(half_width, 0.01), absf(point.y + 0.08) * 0.86)
			return pow(clampf(drop, 0.0, 1.0), glow_power * 0.72)
		TextureShape.LEAF:
			var lens := 1.0 - (absf(point.x) * 2.5 + absf(point.y) * 0.82)
			var vein := clampf(1.0 - absf(point.x + point.y * 0.18) * 15.0, 0.0, 1.0) * 0.7
			return pow(clampf(maxf(lens, vein), 0.0, 1.0), glow_power * 0.75)
		TextureShape.STREAK:
			var streak := 1.0 - maxf(absf(point.x) * 7.0, absf(point.y) * 0.85)
			return pow(clampf(streak, 0.0, 1.0), glow_power * 0.6)
		_:
			return pow(clampf(1.0 - point.length(), 0.0, 1.0), glow_power)
