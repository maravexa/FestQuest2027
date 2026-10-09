class_name ParticlePathEffect2D
extends Node2D
## Runs one authored ParticlePreset either along a tracer path or as a target impact.

const Preset = preload("res://shared/types/particle_preset.gd")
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
		quality_game: StringName = &"tcg") -> void:
	var preset: Resource = source.duplicate(true)
	_from = from_local
	_to = to_local
	_travel_time = maxf(0.01, travel_time)
	_lifetime = maxf(_travel_time, total_lifetime)
	_moving = preset.emission_shape != Preset.EmissionShape.POINT
	position = _from
	var distance := _from.distance_to(_to)
	var extent := 84.0 * maxf(0.1, vfx_scale)
	if not _moving:
		rotation = (_to - _from).angle()
		if preset.visual_mode != Preset.VisualMode.PARTICLES:
			extent = distance / maxf(0.05, preset.bolt_length)
	_build(preset, extent, _lifetime, quality_game)
	if not _moving and _particles != null and preset.visual_mode == Preset.VisualMode.PARTICLES:
		# Point presets are authored facing local +X. Fit their velocity to the path while retaining
		# their spread and texture, so a flame/frost beam reaches its target at any board size.
		_particles.direction = Vector2.RIGHT
		var reach_time := maxf(0.08, minf(preset.lifetime * 0.72, _lifetime * 0.45))
		var speed := distance / reach_time
		_particles.initial_velocity_min = speed * 0.78
		_particles.initial_velocity_max = speed * 1.12
	set_process(true)

func configure_impact(source: Resource, at_local: Vector2, available_lifetime: float,
		vfx_scale: float = 1.0, quality_game: StringName = &"tcg") -> void:
	var preset: Resource = source.duplicate(true)
	position = at_local
	_lifetime = maxf(0.08, available_lifetime)
	_build(preset, 92.0 * maxf(0.1, vfx_scale), _lifetime, quality_game)
	set_process(true)

func _build(preset: Resource, extent: float, available_lifetime: float, quality_game: StringName) -> void:
	if not Quality.enabled(quality_game):
		return
	_particles = CPUParticles2D.new()
	_particles.z_index = 20
	_particles.local_coords = true
	add_child(_particles)
	preset.apply_to(_particles, extent)
	Quality.apply_to(_particles, quality_game)
	_particles.lifetime = minf(_particles.lifetime, maxf(0.08, available_lifetime))
	_companion = preset.make_companion(extent) if Quality.tier(quality_game) >= Quality.Tier.MEDIUM else null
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
