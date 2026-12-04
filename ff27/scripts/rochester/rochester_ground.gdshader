shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D grass_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 distant_tint : source_color = vec3(0.20, 0.26, 0.18);
varying vec3 ground_world;
varying float view_range;

void vertex() {
	ground_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	view_range = length(CAMERA_POSITION_WORLD - ground_world);
}

float hash2(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.x + q.y) * q.z);
}

float terrain_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 u = fract(p);
	u = u*u*(3.0-2.0*u);
	return mix(mix(hash2(i),hash2(i+vec2(1,0)),u.x),
		mix(hash2(i+vec2(0,1)),hash2(i+vec2(1,1)),u.x),u.y);
}

void fragment() {
	// Near ground, filled shoulders and sidewalk backs use EXACTLY the same
	// physical scale, elevation tint and patch mask, regardless of mesh/UV.
	vec2 p = ground_world.xz;
	float macro = terrain_noise(p * 0.033);
	float cluster = terrain_noise(p * 0.091 + 41.0);
	float soil = smoothstep(0.54, 0.80, 0.62 * macro + 0.38 * cluster);
	vec2 turned = vec2(dot(p,vec2(0.80,0.60)),dot(p,vec2(-0.60,0.80)));
	vec3 turf = texture(grass_color, p / 1.65).rgb;
	vec3 secondary = texture(grass_color, turned / 4.25).rgb;
	turf = mix(turf, secondary, 0.20 + 0.45 * cluster) * vec3(0.79, 0.94, 0.74);
	vec3 earth = texture(dirt_color, turned / 2.6).rgb;
	float land = clamp((ground_world.y-82.0)/132.0 + (macro-0.5)*0.12, 0.0, 1.0);
	vec3 tint = mix(vec3(0.57,0.65,0.60),vec3(0.95,0.96,0.83),land);
	vec3 detail = mix(turf, earth, soil) * mix(vec3(0.79), vec3(1.0), tint) * (0.89+0.20*macro);
	ALBEDO = mix(detail, distant_tint * tint, smoothstep(120.0, 380.0, view_range));
	ROUGHNESS = 1.0;
}
