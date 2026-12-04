shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://ff27/scripts/roads/rochester_finish_fields.gdshaderinc"

uniform sampler2D grass_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 distant_tint : source_color = vec3(0.20, 0.26, 0.18);
varying vec3 ground_world;
varying float view_range;

void vertex() {
	ground_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	view_range = length(CAMERA_POSITION_WORLD - ground_world);
}

void fragment() {
	// Near ground, filled shoulders and sidewalk backs use EXACTLY the same
	// physical scale, elevation tint and patch mask, regardless of mesh/UV.
	vec2 p = ground_world.xz;
	float macro = finish_field(p * 0.033);
	float cluster = finish_field(p * 0.091 + 41.0);
	// Meadow/dry patch outlines stay on the terrain when the driver moves.
	// Use two grass octaves and one soil read, not a separate field of detail
	// objects. Neither octave rotates abruptly at any tile or patch boundary.
	float soil = smoothstep(0.58,0.85,0.60*macro+0.40*cluster);
	vec2 turned=finish_rotate(p);
	vec3 turf = texture(grass_color, p / 1.56).rgb;
	vec3 secondary = texture(grass_color, turned / 4.65 + vec2(0.32,-0.42)).rgb;
	turf = mix(turf,secondary,smoothstep(0.12,0.88,cluster)*0.78);
	vec3 dry=mix(vec3(0.70,0.86,0.68),vec3(0.90,0.94,0.72),smoothstep(0.31,0.80,macro));
	turf*=dry;
	vec3 earth = texture(dirt_color, turned / 2.6).rgb*vec3(0.94,0.93,0.89);
	float land = clamp((ground_world.y-82.0)/132.0 + (macro-0.5)*0.12, 0.0, 1.0);
	vec3 tint = mix(vec3(0.57,0.65,0.60),vec3(0.95,0.96,0.83),land);
	vec3 detail = mix(turf, earth, soil) * mix(vec3(0.79), vec3(1.0), tint) * (0.84+0.27*macro);
	ALBEDO = mix(detail, distant_tint * tint, smoothstep(120.0, 380.0, view_range));
	ROUGHNESS = 1.0;
}
