// Clean Digital — passthrough shader.
// No visual effect. Exists so ScreenEffectLayer always has a material assigned,
// avoiding null checks on theme switches.
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

void fragment() {
	COLOR = texture(screen_texture, SCREEN_UV);
}
