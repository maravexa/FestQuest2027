// garment_tint.gdshader — palette-aware, multi-region recolour for clothing.
//
// The plain dye path MULTIPLIES one albedo_color over a garment's texture, so a black trim stays black and
// stripes can't be driven independently. This shader instead remaps REGIONS of the texture to the palette's
// Main / Alt / Accent colours, keeping the texture's folds/weave as shading. Three modes:
//   1 LUMINANCE — split the texture by brightness: dark texels → Alt, mid → Accent, light → Main. Zero
//                 authoring; perfect for a white-cloth + black-trim texture (cloth=Main, trim=Alt).
//   2 MASK      — an authored RGB mask: R weight → Main, G → Alt, B → Accent (un-masked keeps the texture).
//                 Precise control (stripes, logos, multi-zone).
//   3 STRIPES   — procedural stripes along U or V, alternating 2–3 palette roles. No texture needed.
// Mode 0 = off (just the base texture × base_color), so the shader is always safe.
//
// Toon-lit to match the body (ff27/shaders/toon.gdshader). ClothingDyer substitutes this for a garment's
// StandardMaterial3D when a tint recipe is present, feeding base_tex/normal + the palette colours.
shader_type spatial;
render_mode diffuse_toon, specular_disabled;

uniform sampler2D base_tex : source_color, hint_default_white;
uniform bool use_base_tex = false;
uniform vec4 base_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D normal_tex : hint_normal;
uniform bool use_normal = false;

// 0 = off, 1 = luminance, 2 = mask, 3 = stripes.
uniform int tint_mode : hint_range(0, 3) = 0;
uniform vec4 tint_main : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 tint_alt : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 tint_accent : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// How dark a tinted region can get from the texture's own shading (keeps folds/weave readable without
// crushing a dark texel back to near-black).
uniform float detail_floor : hint_range(0.0, 1.0) = 0.72;

// Luminance mode: the two brightness splits (dark | mid | light) and their soft edge.
uniform float split_lo : hint_range(0.0, 1.0) = 0.33;
uniform float split_hi : hint_range(0.0, 1.0) = 0.66;
uniform float band_soft : hint_range(0.0, 0.3) = 0.06;

// Mask mode.
uniform sampler2D mask_tex : hint_default_black;
uniform bool use_mask = false;

// Stripes mode.
uniform float stripe_count = 6.0;
uniform int stripe_axis : hint_range(0, 1) = 0;       // 0 = U, 1 = V
uniform float stripe_width : hint_range(0.05, 0.95) = 0.5;
uniform int stripe_role_count : hint_range(2, 3) = 2; // alternate 2 or 3 roles

// Toon params (match toon.gdshader so garments and skin read the same).
uniform float shadow_threshold : hint_range(0.0, 1.0) = 0.4;
uniform float shadow_softness : hint_range(0.0, 0.2) = 0.02;
uniform vec4 shadow_color : source_color = vec4(0.6, 0.5, 0.7, 1.0);

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

vec3 role_color(int i) {
	if (i == 1) { return tint_alt.rgb; }
	if (i == 2) { return tint_accent.rgb; }
	return tint_main.rgb;
}

void fragment() {
	vec3 base = use_base_tex ? texture(base_tex, UV).rgb * base_color.rgb : base_color.rgb;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).xyz;
	}
	float L = luma(base);
	vec3 col;

	if (tint_mode == 1) {
		// Luminance bands. Weight each band by the texel's brightness; inside a band, normalise L to keep
		// the folds/weave as a subtle shading (floored so a dark region still shows its tint colour).
		float w_light = smoothstep(split_hi - band_soft, split_hi + band_soft, L);
		float w_dark = 1.0 - smoothstep(split_lo - band_soft, split_lo + band_soft, L);
		float w_mid = clamp(1.0 - w_light - w_dark, 0.0, 1.0);
		float d_dark = mix(detail_floor, 1.0, clamp(L / max(split_lo, 0.001), 0.0, 1.0));
		float d_mid = mix(detail_floor, 1.0, clamp((L - split_lo) / max(split_hi - split_lo, 0.001), 0.0, 1.0));
		float d_light = mix(detail_floor, 1.0, clamp((L - split_hi) / max(1.0 - split_hi, 0.001), 0.0, 1.0));
		col = tint_main.rgb * d_light * w_light
			+ tint_accent.rgb * d_mid * w_mid
			+ tint_alt.rgb * d_dark * w_dark;
	} else if (tint_mode == 2) {
		vec4 m = use_mask ? texture(mask_tex, UV) : vec4(0.0);
		float w_rem = clamp(1.0 - m.r - m.g - m.b, 0.0, 1.0);
		float detail = mix(detail_floor, 1.0, L);
		col = (tint_main.rgb * m.r + tint_alt.rgb * m.g + tint_accent.rgb * m.b) * detail
			+ base * w_rem;
	} else if (tint_mode == 3) {
		float coord = (stripe_axis == 1) ? UV.y : UV.x;
		float s = fract(coord * stripe_count);
		int idx;
		if (stripe_role_count >= 3) {
			idx = (s < 0.33333) ? 0 : ((s < 0.66666) ? 1 : 2);
		} else {
			idx = (s < stripe_width) ? 0 : 1;
		}
		float detail = mix(detail_floor, 1.0, L);
		col = role_color(idx) * detail;
	} else {
		col = base;
	}
	ALBEDO = col;
}

void light() {
	// Two-band toon shading (matches the body).
	float NdotL = dot(NORMAL, LIGHT);
	float toon = smoothstep(shadow_threshold - shadow_softness, shadow_threshold + shadow_softness, NdotL);
	vec3 shaded = mix(ALBEDO * shadow_color.rgb, ALBEDO, toon);
	DIFFUSE_LIGHT += shaded * LIGHT_COLOR * ATTENUATION;
}
