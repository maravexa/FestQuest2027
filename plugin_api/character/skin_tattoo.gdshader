// skin_tattoo.gdshader — the skin material that composites a per-character TATTOO layer over skin albedo
// (character Phase 4). Tattoos live in UV space on the skin, so they ride morphs + animation for free (the
// whole point of texture-space painting over Decal nodes). Toon-shaded to match the rest of the look
// (mirrors ff27/shaders/toon.gdshader's light()), plus the tattoo composite + optional raised-ink normal and
// ink roughness/sheen. One tattoo texture per character covers BOTH body_v1 and face_v1 (shared UV atlas),
// so a tattoo spans the neck seam continuously.
shader_type spatial;
render_mode diffuse_toon;

// ── Skin base ───────────────────────────────────────────────────────────────────────────────────
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);  // skin tint (cosmetics skin colour)
uniform sampler2D skin_tex : source_color, hint_default_white;
uniform bool use_skin_tex = false;

// ── Tattoo layer ────────────────────────────────────────────────────────────────────────────────
uniform sampler2D tattoo_tex : source_color, hint_default_transparent, filter_linear_mipmap;
uniform bool has_tattoo = false;
// Raised ink: a normal map whose strength is gated by the tattoo's own alpha (ink only).
uniform sampler2D tattoo_normal : hint_normal;
uniform bool has_tattoo_normal = false;
uniform float ink_normal_strength : hint_range(0.0, 2.0) = 0.5;
// Ink sheen: a subtle specular term where ink is present (gated by alpha), for a fresh-ink look.
uniform float ink_sheen : hint_range(0.0, 1.0) = 0.0;

// ── Toon params (match toon.gdshader) ───────────────────────────────────────────────────────────
uniform float shadow_threshold : hint_range(0.0, 1.0) = 0.4;
uniform float shadow_softness : hint_range(0.0, 0.2) = 0.02;
uniform vec4 shadow_color : source_color = vec4(0.6, 0.5, 0.7, 1.0);

varying float v_ink_alpha;

void fragment() {
	vec3 skin = use_skin_tex ? texture(skin_tex, UV).rgb * albedo_color.rgb : albedo_color.rgb;
	float ink_a = 0.0;
	if (has_tattoo) {
		vec4 ink = texture(tattoo_tex, UV);
		ink_a = ink.a;
		ALBEDO = mix(skin, ink.rgb, ink_a);
		if (has_tattoo_normal) {
			// Perturb the surface normal only where ink is, so raised ink catches light.
			NORMAL_MAP = texture(tattoo_normal, UV).xyz;
			NORMAL_MAP_DEPTH = ink_normal_strength * ink_a;
		}
	} else {
		ALBEDO = skin;
	}
	v_ink_alpha = ink_a;
}

void light() {
	// Two-band toon (identical to the body toon shader) so skin reads consistently.
	float NdotL = dot(NORMAL, LIGHT);
	float toon = smoothstep(shadow_threshold - shadow_softness, shadow_threshold + shadow_softness, NdotL);
	vec3 shaded = mix(ALBEDO * shadow_color.rgb, ALBEDO, toon);
	DIFFUSE_LIGHT += shaded * LIGHT_COLOR * ATTENUATION;
	// Fresh-ink sheen: a tight specular lobe, only where ink is present.
	if (ink_sheen > 0.0 && v_ink_alpha > 0.0) {
		vec3 H = normalize(VIEW + LIGHT);
		float spec = pow(max(dot(NORMAL, H), 0.0), 48.0);
		SPECULAR_LIGHT += spec * ink_sheen * v_ink_alpha * LIGHT_COLOR * ATTENUATION;
	}
}
