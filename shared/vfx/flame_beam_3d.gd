extends Node3D
## World-space adapter for the shared 2D fire-beam preset. Simulation supplies origin,
## direction and range. The preset supplies the flame texture, palette and motion feel.

const MAX_PARTICLES := 48
const MAX_VISIBILITY_DISTANCE := 70.0
const BeamParameters = preload("res://shared/vfx/beam_parameters.gd")

var _flames: CPUParticles3D


func start(preset: ParticlePreset, reach: float, half_angle_degrees: float, color: Color) -> void:
	var options := BeamParameters.read(preset)
	var tint := color if preset.inherit_element_color else preset.base_color
	var material := _material(preset.blend_mode)
	material.albedo_texture = preset.make_texture()
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES

	var quad := QuadMesh.new()
	quad.size = Vector2(0.24, 0.36)
	quad.material = material

	_flames = CPUParticles3D.new()
	_flames.name = "FlameMotes"
	_flames.emitting = false
	_flames.one_shot = false
	_flames.amount = clampi(roundi(float(preset.amount) * float(options.beam_density)), 1, MAX_PARTICLES)
	_flames.lifetime = clampf(preset.lifetime, 0.12, 1.2)
	_flames.explosiveness = clampf(preset.explosiveness, 0.0, 0.7)
	_flames.direction = Vector3.FORWARD
	_flames.spread = clampf(preset.spread, 0.0, half_angle_degrees)
	_flames.gravity = Vector3.ZERO
	# Preserve the authored speed ratio, normalizing the fastest flame to the world-space reach.
	_flames.initial_velocity_max = reach / _flames.lifetime
	_flames.initial_velocity_min = _flames.initial_velocity_max * clampf(preset.velocity_min / maxf(preset.velocity_max, 1.0), 0.15, 1.0)
	_flames.scale_amount_min = clampf(preset.scale_min, 0.15, 2.0)
	_flames.scale_amount_max = clampf(preset.scale_max, _flames.scale_amount_min, 3.0)
	_flames.color = Color(preset.brightness, preset.brightness, preset.brightness, preset.opacity)
	_flames.color_initial_ramp = preset.make_palette(PackedColorArray([tint, tint.lightened(0.4)]))
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, clampf(preset.fade_in, 0.0, 0.49), clampf(preset.fade_out, 0.51, 1.0), 1.0])
	fade.colors = PackedColorArray([Color.TRANSPARENT, Color.WHITE, Color(1, 1, 1, 0.72), Color.TRANSPARENT])
	_flames.color_ramp = fade
	_flames.mesh = quad
	_flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flames.visibility_range_end = MAX_VISIBILITY_DISTANCE
	add_child(_flames)
	_flames.emitting = true

	if bool(options.beam_core_visible):
		var core_material := _material(preset.blend_mode)
		core_material.albedo_color = Color(tint, preset.opacity * 0.16)
		var core_mesh := CylinderMesh.new()
		core_mesh.top_radius = 0.04
		core_mesh.bottom_radius = 0.2
		core_mesh.height = reach * 0.83
		core_mesh.radial_segments = 8
		core_mesh.rings = 1
		core_mesh.material = core_material
		var core := MeshInstance3D.new()
		core.mesh = core_mesh
		core.rotation.x = PI * 0.5
		core.position.z = -core_mesh.height * 0.5
		core.visibility_range_end = MAX_VISIBILITY_DISTANCE
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(core)


func aim(origin: Vector3, axis: Vector3) -> void:
	if axis.length_squared() > 0.001:
		look_at_from_position(origin, origin + axis)


func stop() -> void:
	hide()
	if is_instance_valid(_flames):
		_flames.emitting = false
	queue_free()


static func _material(blend_mode: ParticlePreset.Blend) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if blend_mode == ParticlePreset.Blend.ADD else BaseMaterial3D.BLEND_MODE_MIX
	material.vertex_color_use_as_albedo = true
	return material
