shader_type spatial;

// Single opaque stone material. Secondary micrograin is the existing
// Poly Haven CC0 smooth concrete scan; the block/mortar pattern is original.
uniform sampler2D grain : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 neutral_tint : source_color = vec3(1.0);
varying vec3 world_m;
varying vec3 outward;

void vertex() {
	world_m = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	outward = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 n = abs(normalize(outward));
	vec2 metres = n.y > 0.74 ? world_m.xz : vec2((n.z > n.x ? world_m.x : world_m.z), world_m.y);
	vec2 module_m = n.y > 0.74 ? vec2(1.05, 0.61) : vec2(0.93, 0.43);
	vec2 grid = metres / module_m;
	grid.x += 0.5 * mod(floor(grid.y), 2.0);
	vec2 fractional = fract(grid);
	vec2 distance_to_joint = min(fractional, 1.0 - fractional);
	vec2 footprint = clamp(fwidth(metres / module_m), vec2(0.001), vec2(0.50));
	vec2 joint = vec2(0.023, 0.036);
	vec2 mask = 1.0 - smoothstep(max(joint - footprint, vec2(0.0)), joint + footprint, distance_to_joint);
	float detail = 1.0 - smoothstep(0.18, 0.48, max(footprint.x, footprint.y));
	float block = fract(sin(dot(floor(grid), vec2(12.9898, 78.233))) * 43758.5453);
	float micrograin = texture(grain, metres * 0.71).r;
	vec3 stone = COLOR.rgb * neutral_tint;
	stone *= (0.91 + 0.27 * micrograin) * (1.0 + (block - 0.5) * 0.19 * detail);
	ALBEDO = mix(stone, stone * 0.58, detail * max(mask.x, mask.y));
	ROUGHNESS = mix(0.91, 0.98, max(mask.x, mask.y) * detail);
}
