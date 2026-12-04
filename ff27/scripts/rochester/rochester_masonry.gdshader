shader_type spatial;
// Original procedural surfaces. Dimensions are in facade-local meters, even
// when a rotated MultiMesh instance scales the unit hull.
varying vec3 building_meter;
varying vec3 building_normal;
varying flat float family;

void vertex() {
	building_meter = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	building_normal = NORMAL;
	family = INSTANCE_CUSTOM.x * 4.0;
}

void fragment() {
	float across = abs(building_normal.z) > 0.5 ? building_meter.x : building_meter.z;
	vec2 p = vec2(across, building_meter.y);
	vec3 tint = COLOR.rgb;
	float rough = 0.9;
	if (abs(building_normal.y) < 0.5) {
		if (family < 2.5) {
			// Appearance, not geometric tessellation. Derivative filtering
			// avoids making brick/siding into a moiré grid across the street.
			vec2 module = family < 0.5 ? vec2(0.24, 0.076) : (family < 1.5 ? vec2(0.78, 0.32) : vec2(40.0, 0.19));
			vec2 grid = p / module;
			grid.x += 0.5 * mod(floor(grid.y), 2.0);
			vec2 f = fract(grid);
			vec2 edge = min(f, vec2(1.0) - f);
			vec2 blur = clamp(fwidth(grid), vec2(0.001), vec2(0.42));
			vec2 joint = vec2(family < 1.5 ? 0.034 : 0.0, family < 0.5 ? 0.085 : 0.040);
			vec2 blend = 1.0 - smoothstep(max(joint - blur, vec2(0.0)), joint + blur, edge);
			float fine = 1.0 - smoothstep(0.20, 0.58, max(blur.x, blur.y));
			float course = fract(sin(dot(floor(grid), vec2(13.42, 33.17))) * 9375.0) - 0.5;
			tint *= 1.0 + course * fine * (family < 0.5 ? 0.16 : 0.07);
			vec3 grout = family < 0.5 ? mix(tint, vec3(0.38, 0.31, 0.24), 0.44) : tint * 0.71;
			float seam = family > 1.5 ? blend.y : max(blend.x, blend.y);
			tint = mix(tint, grout, seam * fine * 0.72);
		} else {
			float t = fract(p.x / 1.27);
			float aa = max(fwidth(p.x), 0.01);
			tint *= mix(0.78, 1.0, smoothstep(0.013, 0.028 + aa, min(t, 1.0 - t)));
			rough = 0.76;
		}
	}
	ALBEDO = tint;
	ROUGHNESS = rough;
}
