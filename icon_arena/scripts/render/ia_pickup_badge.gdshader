shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform sampler2D glyph : filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = texture(glyph, UV).a * tint.a;
}
