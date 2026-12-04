shader_type spatial;

// Both scans are CC0. Concrete, steel and reflectors retain one tile draw.
uniform sampler2D clean_scan : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_scan : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Material preview only. World position chooses the age in the shipped scene.
uniform float wear_override : hint_range(-1.0, 1.0, 0.01) = -1.0;
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float hash_cell(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float field(vec2 p) {
	vec2 a = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(mix(hash_cell(a), hash_cell(a + vec2(1.0, 0.0)), t.x),
		mix(hash_cell(a + vec2(0.0, 1.0)), hash_cell(a + vec2(1.0, 1.0)), t.x), t.y);
}

void fragment() {
	// Keep the former StandardMaterial3D appearance for steel and terminals.
	ALBEDO = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 0.74;
	if (UV2.x > 0.5) {
		// World-anchored age: neither tile IDs nor segment order change it.
		float region = 0.72 * field(world_xz / 37.0) + 0.28 * field(world_xz / 12.0);
		float age = wear_override >= 0.0 ? wear_override : smoothstep(0.25, 0.73, region);
		vec2 surface_uv = vec2(UV.x, -UV.y);
		vec3 clean = texture(clean_scan, surface_uv / 2.0).rgb;
		vec3 worn = texture(worn_scan, surface_uv / 2.16).rgb;
		// The pumice-gray clean scan is much darker in its raw capture
		// than the aged wall. Normalize in display pigment space first.
		if (!OUTPUT_IS_SRGB) {
			clean = pow(clean, vec3(1.0 / 2.2));
			worn = pow(worn, vec3(1.0 / 2.2));
		}
		const vec3 luma = vec3(0.2126, 0.7152, 0.0722);
		vec3 clean_gray = mix(vec3(dot(clean, luma)), clean, 0.31);
		vec3 worn_gray = mix(vec3(dot(worn, luma)), worn, 0.42);
		vec3 newer = vec3(0.60) + 0.85 * (clean_gray - vec3(0.25));
		vec3 older = vec3(0.52) + 1.12 * (worn_gray - vec3(0.51));
		vec3 concrete = mix(newer, older, smoothstep(0.14, 0.78, age));
		// Road spray concentrates low; softly broken, narrow runoff trails
		// follow gravity rather than repeating at the same point per tile.
		float drip = field(vec2(UV.x * 6.0, UV.y * 0.46) + vec2(31.0, 17.0));
		float splash = (1.0 - smoothstep(0.12, 0.65, UV2.y)) *
			(0.51 + 0.49 * field(world_xz / 1.7));
		float dirt = (0.11 + 0.31 * age) * splash +
			(0.03 + 0.16 * age) * smoothstep(0.53, 0.84, drip);
		vec3 pigment = clamp(concrete * (1.0 - dirt), vec3(0.0), vec3(1.0));
		ALBEDO = OUTPUT_IS_SRGB ? pigment : pow(pigment, vec3(2.2));
		ROUGHNESS = mix(0.78, 0.94, age);
	}
}
