shader_type spatial;
render_mode cull_disabled;
uniform sampler2D occupied_tiles : filter_nearest, repeat_disable;
uniform vec3 terrain_tint : source_color = vec3(0.20, 0.26, 0.18);
varying vec2 world_xz;
varying vec3 vertex_tint;
void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vertex_tint = COLOR.rgb;
}
void fragment() {
	// Never draw the lower-resolution background through a resident road/terrain tile.
	vec2 tile = floor(world_xz/256.0) + vec2(36.0, 24.0);
	vec2 uv = (tile + vec2(0.5)) / vec2(72.0, 48.0);
	if (texture(occupied_tiles, uv).r > 0.5) {
		discard;
	}
	ALBEDO = terrain_tint * vertex_tint;
	ROUGHNESS = 1.0;
}
