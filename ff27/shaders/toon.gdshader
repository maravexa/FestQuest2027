shader_type spatial;
render_mode diffuse_toon, specular_disabled;

uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float shadow_threshold : hint_range(0.0, 1.0) = 0.4;
uniform float shadow_softness : hint_range(0.0, 0.2) = 0.02;
uniform vec4 shadow_color : source_color = vec4(0.6, 0.5, 0.7, 1.0);
uniform float rim_power : hint_range(0.0, 8.0) = 3.0;
uniform float rim_intensity : hint_range(0.0, 1.0) = 0.3;
uniform vec4 rim_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform bool use_vertex_color = false;

void fragment() {
	if (use_vertex_color) {
		ALBEDO = COLOR.rgb;
	} else {
		ALBEDO = albedo_color.rgb;
	}
}

void light() {
	// Two-band toon shading with configurable threshold
	float NdotL = dot(NORMAL, LIGHT);
	float toon = smoothstep(shadow_threshold - shadow_softness, shadow_threshold + shadow_softness, NdotL);

	// Mix between shadow color and lit color
	vec3 base = ALBEDO;
	vec3 shaded = mix(base * shadow_color.rgb, base, toon);

	// Fresnel-based rim lighting (cheap edge glow for cyberpunk feel)
	float rim = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), rim_power);
	vec3 rim_contribution = rim_color.rgb * rim * rim_intensity;

	DIFFUSE_LIGHT += shaded * LIGHT_COLOR * ATTENUATION + rim_contribution;
}
