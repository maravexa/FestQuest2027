shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D grass_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 distant_tint : source_color = vec3(0.20, 0.26, 0.18);
varying vec2 ground_xz;
varying vec3 terrain_tint;
varying float view_range;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ground_xz = world_pos.xz;
	terrain_tint = COLOR.rgb;
	view_range = length(CAMERA_POSITION_WORLD - world_pos);
}

void fragment() {
	// World-space patches stay put across tiles and LOD changes. Two frequencies
	// and oblique axes prevent a square grid of alternating grass and soil.
	vec2 p = ground_xz;
	float wear = sin(dot(p, vec2(0.083, 0.047))) * cos(dot(p, vec2(-0.041, 0.128)))
		+ 0.31 * sin(dot(p, vec2(0.197, -0.159)));
	float soil = smoothstep(0.22, 0.76, wear);
	vec3 turf = texture(grass_color, p / 2.0).rgb * vec3(0.79, 1.0, 0.74);
	vec3 earth = texture(dirt_color, p / 2.0).rgb;
	vec3 detail = mix(turf, earth, soil) * mix(vec3(0.78), vec3(1.0), terrain_tint);
	ALBEDO = mix(detail, distant_tint * terrain_tint, smoothstep(120.0, 380.0, view_range));
	ROUGHNESS = 1.0;
}
