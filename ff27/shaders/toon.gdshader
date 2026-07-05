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
// Optional albedo texture used as TINTED detail (off by default so every existing toon material is
// unchanged). When on, the texture's luminance modulates the flat tint — the surface stays albedo_color
// but picks up the texture's light/dark pattern. Used to dress the palm trunk + coconuts with the fern
// frond atlas tinted to the wood/coconut colour (see PalmMeshBuilder).
uniform bool use_albedo_texture = false;
uniform sampler2D albedo_texture : source_color, hint_default_white;
uniform vec2 uv_scale = vec2(1.0, 1.0);

void fragment() {
	vec3 col;
	if (use_vertex_color) {
		col = COLOR.rgb;
	} else {
		col = albedo_color.rgb;
	}
	if (use_albedo_texture) {
		vec4 tex = texture(albedo_texture, UV * uv_scale);
		// Luminance-as-detail: keep the tint's hue, borrow only the texture's brightness variation so a
		// leaf atlas reads as bark-like mottling rather than green. Blend to a flat tint on the atlas's
		// transparent gaps (alpha 0) so cut-out borders never punch dark holes into a solid trunk.
		float lum = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
		float detail = mix(1.0, clamp(lum * 1.5 + 0.25, 0.35, 1.15), tex.a);
		col *= detail;
	}
	ALBEDO = col;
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
