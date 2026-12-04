shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform vec4 lamp_color : source_color = vec4(1.0);
uniform float night : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float size = max(0.65, -center.z * mix(0.0008, 0.0035, night));
	VERTEX = center + vec3(VERTEX.xy * size, 0.0);
}

void fragment() {
	float radius = length(UV - vec2(0.5)) * 2.0;
	float glow = 1.0 - smoothstep(0.12, 1.0, radius);
	ALBEDO = lamp_color.rgb * mix(0.65, 2.5, night);
	ALPHA = glow * mix(0.32, 1.0, night);
}
