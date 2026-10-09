extends Node2D
## Low-count procedural electricity paired with point-emitted circular sparks.
## Geometry is regenerated only at the authored dance rate rather than every rendered frame.

enum VisualMode { PARTICLES, LIGHTNING_BOLT, ELECTRIC_SCATTER, ELECTRIC_BALL }

var _preset: Resource
var _extent := 300.0
var _color := Color("ffd21a")
var _primary := PackedVector2Array()
var _branches: Array[PackedVector2Array] = []
var _strokes: Array[PackedVector2Array] = []
var _spark_points := PackedVector2Array()
var _sparks: CPUParticles2D
var _rng := RandomNumberGenerator.new()
var _age := 0.0
var _refresh_left := 0.0
var _active := false
static var _circle_spark_texture: Texture2D

func configure(preset: Resource, extent: float, color: Color) -> void:
	_preset = preset
	_extent = maxf(1.0, extent)
	_color = color
	_install_additive_material()
	_configure_sparks()
	_restart_seed()
	_regenerate()

func restart() -> void:
	if _preset == null:
		return
	_age = 0.0
	_refresh_left = 0.0
	_active = true
	visible = true
	modulate.a = 1.0
	_restart_seed()
	_regenerate()
	if _sparks != null:
		_sparks.emitting = false
		_sparks.restart()
		_sparks.emitting = true
	set_process(true)

func _ready() -> void:
	set_process(false)

func _process(delta: float) -> void:
	if not _active or _preset == null:
		return
	_age += delta
	if _age >= maxf(0.05, float(_preset.lifetime)):
		_active = false
		if _sparks != null:
			_sparks.emitting = false
		visible = false
		set_process(false)
		return
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_regenerate()
	var life_ratio := _age / maxf(0.05, float(_preset.lifetime))
	var fade_in := maxf(0.01, float(_preset.fade_in))
	var fade_out := maxf(fade_in, float(_preset.fade_out))
	var alpha := clampf(life_ratio / fade_in, 0.0, 1.0)
	if life_ratio > fade_out:
		alpha *= clampf((1.0 - life_ratio) / maxf(0.01, 1.0 - fade_out), 0.0, 1.0)
	modulate.a = alpha

func _draw() -> void:
	if _strokes.is_empty() or _preset == null:
		return
	var width := maxf(0.5, float(_preset.bolt_width))
	var aura := Color(_color.r, _color.g, _color.b, 0.1)
	var glow := Color(_color.r, _color.g, _color.b, 0.34)
	var core := _color.lightened(0.48)
	if int(_preset.visual_mode) == VisualMode.ELECTRIC_BALL:
		var radius := _ball_radius()
		draw_circle(Vector2.ZERO, radius * 0.88, Color(_color.r, _color.g, _color.b, 0.055))
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, glow, width * 1.25, true)
		draw_arc(Vector2.ZERO, radius * 0.92, 0.0, TAU, 48, core, width * 0.28, true)
	for stroke: PackedVector2Array in _strokes:
		if stroke.size() < 2:
			continue
		# Three additive glow passes plus the hot core avoid a flat opaque line.
		draw_polyline(stroke, aura, width * 7.0, true)
		draw_polyline(stroke, glow, width * 3.0, true)
		draw_polyline(stroke, _color, width * 1.25, true)
		draw_polyline(stroke, core, maxf(0.65, width * 0.34), true)

func _regenerate() -> void:
	if _preset == null:
		return
	_primary = PackedVector2Array()
	_branches.clear()
	_strokes.clear()
	match int(_preset.visual_mode):
		VisualMode.ELECTRIC_SCATTER:
			_generate_scatter()
		VisualMode.ELECTRIC_BALL:
			_generate_ball()
		_:
			_generate_bolt()
	_update_spark_points()
	_refresh_left = 1.0 / maxf(1.0, float(_preset.bolt_refresh_rate))
	queue_redraw()

func _generate_bolt() -> void:
	var direction := Vector2.UP.rotated(deg_to_rad(float(_preset.direction_degrees))).normalized()
	var normal := Vector2(-direction.y, direction.x)
	var length := _extent * maxf(0.05, float(_preset.bolt_length))
	var segments := clampi(int(_preset.bolt_segments), 3, 48)
	var jitter := _extent * maxf(0.0, float(_preset.bolt_jitter))
	var arc := _extent * float(_preset.bolt_arc)
	for index in segments + 1:
		var ratio := float(index) / float(segments)
		var offset := arc * 4.0 * ratio * (1.0 - ratio)
		if index > 0 and index < segments:
			offset += _rng.randf_range(-jitter, jitter)
		_primary.append(direction * length * ratio + normal * offset)
	_strokes.append(_primary)
	for branch_index in clampi(int(_preset.bolt_branches), 0, 8):
		var start_index := _rng.randi_range(2, maxi(2, segments - 2))
		var start := _primary[start_index]
		var side := -1.0 if branch_index % 2 == 0 else 1.0
		var branch_direction := direction.rotated(side * _rng.randf_range(0.28, 0.62))
		var branch_length := length * _rng.randf_range(0.12, 0.28)
		var points := _jagged_path(start, start + branch_direction * branch_length, 4, jitter * 0.45)
		_branches.append(points)
		_strokes.append(points)

func _generate_ball() -> void:
	var radius := _ball_radius()
	var arc_count := clampi(int(_preset.bolt_branches) + 2, 3, 10)
	var segments := clampi(int(_preset.bolt_segments), 3, 14)
	var jitter := _extent * maxf(0.0, float(_preset.bolt_jitter))
	for arc_index in arc_count:
		var angle := TAU * float(arc_index) / float(arc_count) + _rng.randf_range(-0.3, 0.3)
		var start := Vector2.from_angle(angle + _rng.randf_range(-0.7, 0.7)) * radius * _rng.randf_range(0.05, 0.32)
		var finish := Vector2.from_angle(angle) * radius * _rng.randf_range(0.86, 1.08)
		var points := _jagged_path(start, finish, segments, jitter)
		if arc_index == 0:
			_primary = points
		else:
			_branches.append(points)
		_strokes.append(points)

func _generate_scatter() -> void:
	var stroke_count := clampi(int(_preset.bolt_branches) + 3, 3, 11)
	var segments := clampi(int(_preset.bolt_segments), 3, 10)
	var jitter := _extent * maxf(0.0, float(_preset.bolt_jitter))
	var bounds := Vector2(_extent * float(_preset.emission_width),
		_extent * float(_preset.emission_height)) * 0.5
	for stroke_index in stroke_count:
		var center := Vector2(_rng.randf_range(-bounds.x, bounds.x), _rng.randf_range(-bounds.y, bounds.y))
		var angle := _rng.randf_range(0.0, TAU)
		var half_length := _extent * maxf(0.04, float(_preset.bolt_length)) * _rng.randf_range(0.3, 0.55)
		var axis := Vector2.from_angle(angle) * half_length
		var points := _jagged_path(center - axis, center + axis, segments, jitter)
		if stroke_index == 0:
			_primary = points
		else:
			_branches.append(points)
		_strokes.append(points)

func _jagged_path(start: Vector2, finish: Vector2, segments: int, jitter: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var direction := (finish - start).normalized()
	var normal := Vector2(-direction.y, direction.x)
	for index in segments + 1:
		var ratio := float(index) / float(segments)
		var point := start.lerp(finish, ratio)
		if index > 0 and index < segments:
			point += normal * _rng.randf_range(-jitter, jitter)
		points.append(point)
	return points

func _update_spark_points() -> void:
	_spark_points = PackedVector2Array()
	for stroke: PackedVector2Array in _strokes:
		for point_index in stroke.size():
			if point_index % 2 == 0:
				_spark_points.append(stroke[point_index])
	if _sparks != null:
		_sparks.emission_points = _spark_points

func _configure_sparks() -> void:
	if _sparks == null:
		_sparks = CPUParticles2D.new()
		_sparks.name = "ElectricPathSparks"
		_sparks.z_index = 2
		add_child(_sparks)
	_preset.apply_to(_sparks, _extent)
	# Electrical composites use a small continuously refreshed pool. Generic particle tuning is
	# bounded here so an older mod override cannot turn path sparks back into a large fan spray.
	_sparks.amount = clampi(ceili(float(_preset.amount) / 3.0), 4, 18)
	_sparks.lifetime = clampf(float(_preset.lifetime) * 0.28, 0.14, 0.28)
	_sparks.one_shot = false
	_sparks.explosiveness = 0.0
	_sparks.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINTS
	_sparks.gravity = Vector2.ZERO
	_sparks.direction = Vector2.RIGHT
	_sparks.spread = 180.0
	_sparks.initial_velocity_min = clampf(minf(float(_preset.velocity_min), float(_preset.velocity_max)), 8.0, 52.0)
	_sparks.initial_velocity_max = clampf(maxf(float(_preset.velocity_min), float(_preset.velocity_max)),
		_sparks.initial_velocity_min, 82.0)
	_sparks.scale_amount_min = clampf(float(_preset.scale_min), 0.08, 0.2)
	_sparks.scale_amount_max = clampf(float(_preset.scale_max), _sparks.scale_amount_min, 0.3)
	_sparks.texture = _make_circle_spark_texture()
	_sparks.radial_accel_min = 0.0
	_sparks.radial_accel_max = 0.0
	_sparks.tangential_accel_min = 0.0
	_sparks.tangential_accel_max = 0.0
	_sparks.orbit_velocity_min = 0.0
	_sparks.orbit_velocity_max = 0.0
	_sparks.emitting = false

func _make_circle_spark_texture() -> Texture2D:
	if _circle_spark_texture != null:
		return _circle_spark_texture
	const EDGE := 18
	var image := Image.create(EDGE, EDGE, false, Image.FORMAT_RGBA8)
	var center := float(EDGE - 1) * 0.5
	for y in EDGE:
		for x in EDGE:
			var distance := Vector2(float(x) - center, float(y) - center).length() / center
			var alpha := pow(clampf(1.0 - distance, 0.0, 1.0), 1.8)
			image.set_pixel(x, y, Color(1, 1, 1, alpha))
	_circle_spark_texture = ImageTexture.create_from_image(image)
	return _circle_spark_texture

func _install_additive_material() -> void:
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive

func _ball_radius() -> float:
	return _extent * minf(float(_preset.emission_width), float(_preset.emission_height)) * 0.5

func _restart_seed() -> void:
	_rng.seed = Time.get_ticks_usec() ^ get_instance_id()
