shader_type spatial;
render_mode unshaded;

uniform vec4 edge_color : source_color;
uniform vec4 stripe_color : source_color;
uniform vec4 body_color : source_color;
uniform float slab_height = 1.0;
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float inset = max(0.0, slab_height * 0.5 - local_pos.y);
	float top_edge = 1.0 - smoothstep(0.045, min(0.11, slab_height * 0.48), inset);
	float chevron = local_pos.x * 1.2 + abs(local_pos.z) * 0.65 + local_pos.y * 0.8;
	float stripe = abs(fract(chevron) - 0.5);
	float aa = max(fwidth(chevron), 0.025);
	float tread = 1.0 - smoothstep(0.19 - aa, 0.19 + aa, stripe);
	vec3 sides = mix(body_color.rgb, stripe_color.rgb, tread * 0.62);
	vec3 rim = mix(stripe_color.rgb, edge_color.rgb, 0.65 + 0.35 * tread);
	ALBEDO = mix(sides, rim, top_edge);
}
