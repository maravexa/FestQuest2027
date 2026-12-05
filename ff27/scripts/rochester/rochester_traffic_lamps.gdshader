shader_type spatial;
render_mode unshaded, shadows_disabled;
varying float brake;

void vertex() {
	brake = INSTANCE_CUSTOM.x;
}

void fragment() {
	vec3 lens = COLOR.rgb;
	float tail = step(lens.g * 2.8 + 0.03, lens.r);
	float output_power = mix(1.1, mix(0.46, 2.1, brake), tail);
	ALBEDO = lens * output_power;
}
