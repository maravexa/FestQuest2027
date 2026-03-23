shader_type spatial;
render_mode unshaded;

uniform vec4 emission_color : source_color = vec4(1.0, 0.5, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 5.0) = 2.0;
uniform float pulse_speed : hint_range(0.0, 4.0) = 0.0;
uniform float pulse_min : hint_range(0.0, 1.0) = 0.7;

void fragment() {
	float energy = emission_energy;
	if (pulse_speed > 0.0) {
		float pulse = mix(pulse_min, 1.0, (sin(TIME * pulse_speed) + 1.0) * 0.5);
		energy *= pulse;
	}
	ALBEDO = emission_color.rgb * energy;
	EMISSION = emission_color.rgb * energy;
}
