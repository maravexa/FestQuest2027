class_name ParticlePathEffect2D
extends Node2D
## Runs one authored ParticlePreset either along a tracer path or as a target impact.

const Preset = preload("res://shared/types/particle_preset.gd")
const PathVisual = preload("res://shared/vfx/combat_path_visual.gd")
const Quality = preload("res://shared/vfx/particle_quality.gd")

var _particles: CPUParticles2D
var _companion: Node2D
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _travel_time := 0.0
var _lifetime := 0.0
var _elapsed := 0.0
var _moving := false

func configure_tracer(source: Resource, from_local: Vector2, to_local: Vector2,
		travel_time: float, total_lifetime: float, vfx_scale: float = 1.0,
		quality_game: StringName = &"tcg", colors: PackedColorArray = PackedColorArray(), options: Dictionary = {}) -> void:
	# Elements contributor fans share the read-only preset and its generated texture cache.
	# Path fitting below changes only the per-effect particle node.
	var preset: Resource = source if quality_game == &"iconic_elements" else source.duplicate(true)
	_from = from_local
	_to = to_local
	_travel_time = maxf(0.01, travel_time)
	_lifetime = maxf(_travel_time, total_lifetime)
	if int(preset.path_style) != 0:
		position = _from
		rotation = (_to - _from).angle()
		var path := PathVisual.new()
		add_child(path)
		path.configure(int(preset.path_style), _from.distance_to(_to), vfx_scale,
			colors[mini(1, colors.size() - 1)] if not colors.is_empty() else preset.base_color,
			_lifetime, Quality.tier(quality_game), options if not options.is_empty() else preload("res://shared/vfx/beam_parameters.gd").read(preset))
		path.travel_duration = _travel_time
		_companion = path
		set_process(true)
		return
	var path_bound: bool = bool(preset.path_bound_tracer)
	_moving = preset.emission_shape != Preset.EmissionShape.POINT and not path_bound
	position = _from.lerp(_to, 0.5) if path_bound else _from
	var distance := _from.distance_to(_to)
	var extent := 84.0 * maxf(0.1, vfx_scale)
	if not _moving and not path_bound:
		rotation = (_to - _from).angle()
		if preset.visual_mode != Preset.VisualMode.PARTICLES:
			extent = distance / maxf(0.05, preset.bolt_length)
	elif path_bound:
		rotation = (_to - _from).angle()
		extent = distance
	_build(preset, extent, _lifetime, quality_game, colors)
	if path_bound and _particles != null:
		# Seed the whole tracer at once. A shallow band plus low perpendicular velocity lets flame,
		# frost and the other authored textures dance just beyond the bar without opening into a fan.
		_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		_particles.emission_rect_extents = Vector2(distance * 0.5, 5.0 * maxf(0.5, vfx_scale))
		_particles.direction = Vector2.UP
		_particles.spread = minf(_particles.spread, 28.0)
		_particles.initial_velocity_min = minf(_particles.initial_velocity_min * 0.06, 16.0)
		_particles.initial_velocity_max = minf(_particles.initial_velocity_max * 0.06, 28.0)
		_particles.scale_amount_min = minf(_particles.scale_amount_min * 0.35, 0.42)
		_particles.scale_amount_max = minf(_particles.scale_amount_max * 0.35, 0.55)
	elif not _moving and _particles != null and preset.visual_mode == Preset.VisualMode.PARTICLES:
		# Point presets are authored facing local +X. Fit their velocity to the path while retaining
		# their spread and texture, so a flame/frost beam reaches its target at any board size.
		_particles.direction = Vector2.RIGHT
		var reach_time := maxf(0.08, minf(preset.lifetime * 0.72, _lifetime * 0.45))
		var speed := distance / reach_time
		_particles.initial_velocity_min = speed * 0.78
		_particles.initial_velocity_max = speed * 1.12
	set_process(true)

func configure_impact(source: Resource, at_local: Vector2, available_lifetime: float,
		vfx_scale: float = 1.0, quality_game: StringName = &"tcg",
		colors: PackedColorArray = PackedColorArray()) -> void:
	# Impact setup only reads the preset. Keep the library resource so its generated texture cache is
	# shared across repeated impacts instead of rebuilding an ImageTexture on the impact frame.
	var preset: Resource = source
	position = at_local
	_lifetime = maxf(0.08, available_lifetime)
	_build(preset, (100.0 if int(preset.visual_mode) == Preset.VisualMode.CENTER_EXPLOSION else 92.0) * maxf(0.1, vfx_scale), _lifetime, quality_game, colors)
	set_process(true)

func _build(preset: Resource, extent: float, available_lifetime: float, quality_game: StringName,
		colors: PackedColorArray = PackedColorArray()) -> void:
	if not Quality.enabled(quality_game):
		return
	if int(preset.visual_mode) == Preset.VisualMode.CENTER_EXPLOSION:
		var burst := PathVisual.new()
		add_child(burst)
		burst.configure(5, extent, extent / 100.0, colors[mini(1, colors.size() - 1)] if not colors.is_empty() else preset.base_color, minf(preset.lifetime, available_lifetime), Quality.tier(quality_game))
		_companion = burst
		return
	_particles = CPUParticles2D.new()
	_particles.z_index = 20
	_particles.local_coords = true
	add_child(_particles)
	preset.apply_to(_particles, extent, colors)
	Quality.apply_to(_particles, quality_game)
	_particles.lifetime = minf(_particles.lifetime, maxf(0.08, available_lifetime))
	_companion = preset.make_companion(extent, colors[mini(1, colors.size() - 1)] if not colors.is_empty() else Color.TRANSPARENT) if Quality.tier(quality_game) >= Quality.Tier.MEDIUM else null
	if _companion != null:
		_companion.z_index = 21
		add_child(_companion)
		_companion.call("restart")
	else:
		_particles.restart()
		_particles.emitting = true

func _process(delta: float) -> void:
	_elapsed += delta
	if _moving:
		position = _from.lerp(_to, clampf(_elapsed / _travel_time, 0.0, 1.0))
	if _elapsed >= _lifetime:
		queue_free()

func cancel() -> void:
	queue_free()

func make_persistent() -> void:
	set_process(false)
	if _particles != null:
		_particles.one_shot=false;_particles.emitting=true
	if _companion != null:
		if _companion is PathVisual:_companion.persistent=true
