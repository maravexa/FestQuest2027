extends MeshInstance3D
## One opaque screen quad behind the world. Particle Off retains the stage palette and stops motion.

const DISTANCE := 90.0
const STYLES := {
	&"ib_skybridge": ["11162d", "2e5786", "6e3a97", "74b6bd", 0.0],
	&"ib_flatform": ["10242b", "166452", "586628", "769f79", 1.0],
	&"ib_crucible": ["28132b", "873a42", "a56638", "bd6a3a", 2.0],
}
var _shader: ShaderMaterial
var _phase := 0.0


func configure(stage_id: StringName) -> void:
	if not STYLES.has(stage_id):
		hide()
		set_process(false)
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	mesh = quad
	position.z = -DISTANCE
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shader = ShaderMaterial.new()
	_shader.shader = preload("res://icon_brawl/scripts/render/ib_stage_backdrop.gdshader")
	var colors: Array = STYLES[stage_id]
	var parameters := ["dark_ink", "ribbon", "accent", "glint"]
	for i: int in parameters.size():
		_shader.set_shader_parameter(parameters[i], Color.html(colors[i]))
	_shader.set_shader_parameter("motif", colors[4])
	material_override = _shader
	get_viewport().size_changed.connect(_resize)
	_resize()


func _process(delta: float) -> void:
	if ParticleQuality.enabled(&"brawl"):
		_phase += delta * 0.47
		_shader.set_shader_parameter("phase", _phase)


func _resize() -> void:
	var extent := get_viewport().get_visible_rect().size
	var aspect := extent.x / maxf(1.0, extent.y)
	var camera := get_parent() as Camera3D
	var half_height := DISTANCE * tan(deg_to_rad(camera.fov * 0.5)) * 1.03
	scale = Vector3(half_height * aspect, half_height, 1.0)
	_shader.set_shader_parameter("aspect", aspect)
