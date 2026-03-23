// E-Ink — converts the CyberGIRL UI to a high-contrast monochrome
// appearance with a warm paper tint and ordered dithering at contrast edges.
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

// Contrast boost
uniform float contrast : hint_range(1.0, 3.0) = 1.8;

// Paper tint — slight warm off-white
uniform vec3 paper_color : source_color = vec3(0.95, 0.93, 0.88);

// Ink color — not pure black, slightly warm
uniform vec3 ink_color : source_color = vec3(0.1, 0.1, 0.08);

// Dithering strength (simulates e-ink pixel pattern at contrast edges)
uniform float dither_strength : hint_range(0.0, 0.1) = 0.03;

// Threshold for black vs white (adjusts how much content reads as ink)
uniform float threshold : hint_range(0.1, 0.9) = 0.5;

// Smooth gradient width around threshold
uniform float sharpness : hint_range(0.01, 0.5) = 0.15;

float luminance(vec3 color) {
	return dot(color, vec3(0.299, 0.587, 0.114));
}

// 2×2 ordered dithering
float dither_2x2(vec2 position) {
	int x = int(mod(position.x, 2.0));
	int y = int(mod(position.y, 2.0));
	int index = x + y * 2;
	float dither_table[4] = float[4](0.0, 0.5, 0.75, 0.25);
	return dither_table[index];
}

void fragment() {
	vec4 color = texture(screen_texture, SCREEN_UV);

	// Convert to luminance
	float lum = luminance(color.rgb);

	// Boost contrast
	lum = (lum - 0.5) * contrast + 0.5;
	lum = clamp(lum, 0.0, 1.0);

	// Apply ordered dithering to soften the threshold edge
	float dither_val = dither_2x2(FRAGCOORD.xy) * dither_strength;
	lum += dither_val - dither_strength * 0.5;

	// Smooth threshold — the e-ink look
	float ink_amount = smoothstep(threshold - sharpness, threshold + sharpness, 1.0 - lum);

	// Mix between paper and ink
	vec3 result = mix(paper_color, ink_color, ink_amount);

	COLOR = vec4(result, 1.0);
}
