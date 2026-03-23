// CRT Scanline — simulates an old CRT monitor with scanlines, barrel
// distortion, vignette, phosphor glow, and subtle flicker.
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

// Scanline controls
uniform float scanline_opacity : hint_range(0.0, 1.0) = 0.15;
uniform float scanline_frequency : hint_range(100.0, 800.0) = 400.0;

// Barrel distortion
uniform float barrel_strength : hint_range(0.0, 0.1) = 0.02;

// Vignette
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.3;

// Phosphor glow / bloom
uniform float glow_strength : hint_range(0.0, 0.5) = 0.08;

// Subtle flicker
uniform float flicker_strength : hint_range(0.0, 0.05) = 0.015;

vec2 barrel_distortion(vec2 uv) {
	vec2 centered = uv - 0.5;
	float r2 = dot(centered, centered);
	vec2 distorted = centered * (1.0 + barrel_strength * r2);
	return distorted + 0.5;
}

void fragment() {
	vec2 uv = barrel_distortion(SCREEN_UV);

	vec4 final_color;

	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		// Outside barrel — black
		final_color = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		// Sample base color
		vec4 color = texture(screen_texture, uv);

		// Scanlines — darken alternating horizontal rows
		float scanline = sin(uv.y * scanline_frequency * 3.14159) * 0.5 + 0.5;
		color.rgb -= scanline_opacity * (1.0 - scanline);

		// Phosphor glow — sample offset neighbours and blend
		vec4 glow = texture(screen_texture, uv + vec2(0.001, 0.0));
		glow += texture(screen_texture, uv - vec2(0.001, 0.0));
		glow += texture(screen_texture, uv + vec2(0.0, 0.001));
		glow += texture(screen_texture, uv - vec2(0.0, 0.001));
		glow /= 4.0;
		color.rgb = mix(color.rgb, glow.rgb, glow_strength);

		// Vignette — darken edges
		vec2 vig_uv = SCREEN_UV * (1.0 - SCREEN_UV);
		float vignette = vig_uv.x * vig_uv.y * 15.0;
		vignette = pow(vignette, vignette_strength);
		color.rgb *= vignette;

		// Subtle flicker — time-based brightness variation
		float flicker = 1.0 - flicker_strength * sin(TIME * 8.0);
		color.rgb *= flicker;

		final_color = color;
	}

	COLOR = final_color;
}
