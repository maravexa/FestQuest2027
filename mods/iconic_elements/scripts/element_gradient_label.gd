extends Label
## A title label filled left-to-right with the twelve Original element colors.

const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")

var _gradient_material: ShaderMaterial


func _ready() -> void:
	var gradient := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for element in range(1, 13):
		offsets.append(float(element - 1) / 11.0)
		colors.append(Adapter.COLORS[element])
	gradient.offsets = offsets
	gradient.colors = colors
	var palette := GradientTexture1D.new()
	palette.width = 512
	palette.gradient = gradient
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform sampler2D palette;
uniform float gradient_left = 0.0;
uniform float gradient_right = 1.0;
void fragment() {
	vec4 glyph = texture(TEXTURE, UV);
	float t = clamp((SCREEN_UV.x - gradient_left) / max(gradient_right - gradient_left, 0.0001), 0.0, 1.0);
	vec3 fill_tint = texture(palette, vec2(t, 0.5)).rgb;
	vec3 border_tint = texture(palette, vec2(1.0 - t, 0.5)).rgb;
	float outline_pass = 1.0 - step(0.5, max(COLOR.r, max(COLOR.g, COLOR.b)));
	vec3 tint = mix(fill_tint, border_tint, outline_pass);
	COLOR = vec4(tint, glyph.a * COLOR.a);
}
"""
	_gradient_material = ShaderMaterial.new()
	_gradient_material.shader = shader
	_gradient_material.set_shader_parameter("palette", palette)
	material = _gradient_material
	add_theme_color_override("font_color", Color.WHITE)
	add_theme_color_override("font_outline_color", Color.BLACK)
	add_theme_constant_override("outline_size", 9)
	resized.connect(_sync_bounds)
	_sync_bounds.call_deferred()


func _sync_bounds() -> void:
	if _gradient_material == null or not is_inside_tree():
		return
	var viewport_width := maxf(1.0, get_viewport_rect().size.x)
	var bounds := get_global_rect()
	_gradient_material.set_shader_parameter("gradient_left", bounds.position.x / viewport_width)
	_gradient_material.set_shader_parameter("gradient_right", bounds.end.x / viewport_width)
