// ocean.gdshader — the FF27 water surface, drawn on OceanRenderer's camera-following plane.
//
// The shoreline is NOT clipped into this mesh: the plane is a flat sheet that extends UNDER the land,
// and the opaque terrain drawn in front of it occludes it wherever the ground is above water — so the
// coastline is pixel-perfect at any slope, with none of the per-cell stair-stepping / air-pocket
// artefacts of the old terrain-conforming water mesh. Colour + wave amplitude come from a CPU-baked
// depth field (depth_tex), so this stays Compatibility/GL3.3-safe (no screen-space depth read).
//
// The vertex wave SUM is the mirror of res://ff27/scripts/water_waves.gd — keep the two in sync. The one
// exception is `wave_drift` (a visual-only Doppler-softening offset, see below): it is ~0 whenever the
// buoyant surface is sampled (in-water = slow movement), so CPU/GPU still agree where it matters.
shader_type spatial;
render_mode cull_disabled, unshaded, depth_draw_never, blend_mix;

// Wave clock + base swell (LAKE → wave_amp 0 → perfectly flat).
uniform float wave_time = 0.0;
uniform float wave_speed = 1.0;
uniform float wave_amp = 0.0;
uniform float wave_len = 34.0;
// Depth modulation: at full depth, wavelength ×deep_len_mult (longer rollers) and clock ×deep_spd_mult
// (slower) — deep water = big slow swells, not chop. Mirrors WaterWaves.
uniform float deep_len_mult = 2.2;
uniform float deep_spd_mult = 0.55;

// Doppler softening: a world-space offset subtracted from the swell sampling position. OceanRenderer
// grows it while the observer (the camera-following plane) crosses the wave field faster than a walk —
// so a 5× sprint on the shore no longer whips the crests past at 5×; the swell reads calm the way it does
// for a ship (whose gentler BOAT_SPRINT_MULT already limited its traversal Doppler). It decays back to 0
// when the player slows, so the swell re-settles onto its true world phase. VISUAL ONLY (not depth/foam).
uniform vec2 wave_drift = vec2(0.0);

// CPU-baked water-column depth, covering a region_size square centred on region_center (world XZ).
// Stored 8-bit-normalised as depth/(2*depth_encode)+0.5 so it filters linearly on any GPU (RGBA8).
// An authored shoreline ribbon can encode visual depth in vertex red (0..16 m).
uniform bool mesh_depth = false;
uniform float mesh_light = 1.0;
uniform sampler2D depth_tex : filter_linear, repeat_disable;
uniform vec2 region_center = vec2(0.0);
uniform float region_size = 4000.0;
uniform float depth_encode = 90.0;

// Depth tint + shore foam.
uniform float shallow_depth = 2.5;
uniform float deep_depth = 30.0;
uniform float foam_band = 1.2;
// Murk: the depth by which the water reaches (near) full opacity — usually SHALLOWER than deep_depth,
// so the shallows stay clear but you can't see the seabed far out in deeper water.
uniform float murk_depth = 16.0;
uniform vec4 col_shallow : source_color = vec4(0.20, 0.62, 0.66, 0.60);
uniform vec4 col_mid : source_color = vec4(0.13, 0.43, 0.60, 0.80);
uniform vec4 col_deep : source_color = vec4(0.04, 0.16, 0.36, 0.92);
uniform vec4 col_foam : source_color = vec4(0.85, 0.95, 1.0, 0.9);

// ── Y2K toon seafoam ──────────────────────────────────────────────────────────────────────────────
// A bright, cel-shaded surf ring hugging the sea/land waterline: the near-shore depth band is quantised
// into a few HARD stepped rings (no soft gradient) and warped by the churn field, for that late-'90s /
// early-2000s toon-water look. Layered OVER the softer procedural shore foam above.
uniform vec4 col_seafoam : source_color = vec4(0.90, 1.0, 1.0, 0.95);
uniform float seafoam_band = 1.0;    // depth over which the toon rings fade out (usually tighter than foam_band)
uniform int seafoam_steps = 3;       // number of hard cel-shaded rings (higher = finer stepping)
uniform float seafoam_churn = 0.6;   // how much the churn field warps the ring edges (the cartoon-surf wobble)

// Live rogue swell (deep ocean only) — amplitude is enveloped on the CPU (OceanState) and pushed here.
uniform vec2 rogue_center = vec2(0.0);
uniform float rogue_amp = 0.0;
uniform float rogue_radius = 70.0;

// Animated shore foam: a procedural (texture-free) churn hugging the waterline over the foam_band, so
// the foam moves instead of sitting as a flat rim — hides the small water/shore gaps. foam_scale is the
// pattern's spatial frequency; foam_scroll is how fast it churns (driven off the wave clock).
uniform float foam_scale = 0.25;
uniform float foam_scroll = 0.6;

// VideoSettings water-quality tier (0 = Low, 1 = Mid, 2 = High). Gates the tiered fragment FX: the
// organic sun-sparkle glints + the fresnel sky reflection turn on at Mid, brighter on High. Fragment-only
// — never the vertex wave sum, which must stay the mirror of water_waves.gd for buoyancy.
uniform int quality = 1;

// ── Fresnel sky reflection (Mid+) ────────────────────────────────────────────────────────────────────
// A cheap, second-render-free "planar reflection": at grazing angles the surface picks up the sky/horizon
// colours + a sun glint (fresnel), perturbed by a fine ripple normal so it shimmers. Reflects the SKY,
// not scene geometry — the right fit for the Compatibility/integrated-GPU budget (the whole ocean is one
// draw call). OceanRenderer feeds the live sky palette + sun from the environment each frame.
uniform vec3 cam_pos = vec3(0.0);
uniform vec4 sky_top_color : source_color = vec4(0.35, 0.55, 0.85, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.72, 0.80, 0.88, 1.0);
uniform vec3 sun_dir = vec3(0.3, 0.6, 0.3);
uniform vec4 sun_color : source_color = vec4(1.0, 0.96, 0.82, 1.0);
uniform float reflect_strength = 0.55;   // max fresnel blend toward the reflection (0 = off)
uniform float ripple_scale = 0.35;       // spatial frequency of the reflection ripple normal
uniform float ripple_strength = 0.35;    // how much the ripple bends the reflection (shimmer amount)

// ── True planar reflection (High tier) ───────────────────────────────────────────────────────────────
// On HIGH, OceanRenderer renders the scene from a camera mirrored across the sea plane into reflection_tex
// (a half-res SubViewport). We sample it at the screen position, nudged by the ripple normal so the mirror
// shimmers. `use_planar` is only set true once that texture is live; otherwise the Mid fresnel-sky path is
// used. This is the heavier "for High performance tier" reflection — a real second scene render.
uniform sampler2D reflection_tex : filter_linear;
uniform bool use_planar = false;
uniform float planar_distort = 0.03;     // how far the ripple perturbs the mirror sample (screen UV)
uniform bool reflect_flip_x = true;      // mirror camera renders x-flipped; flip the sample back

varying float v_depth;
varying vec2 v_world_xz;
varying vec3 v_world;

float sample_depth(vec2 world_xz) {
	vec2 uv = (world_xz - region_center) / region_size + 0.5;
	return (texture(depth_tex, uv).r - 0.5) * 2.0 * depth_encode;
}

// One swell component (vertical only) — mirrors WaterWaves._w.
float swell(vec2 p, vec2 dir, float len, float amp, float t) {
	float k = 6.283185307179586 / len;
	return amp * sin((dir.x * p.x + dir.y * p.y) * k + t);
}

// ── Organic value noise (replaces the old crossed-sine churn) ────────────────────────────────────────
// The previous foam/sparkle field was a product of a few sines; thresholding its peaks produced a
// perfectly regular GRID of white circles (geometric + faintly psychedelic). Value-noise fbm gives an
// irregular, non-tiling churn at the scales we sample, so the foam blotches and sun glints read organic.
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 345.45));
	p += dot(p, p + 34.345);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Four-octave fbm, ~0..1 (peaks near 0.9). Rotated/offset per octave so the lattice never lines up.
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.02 + vec2(11.7, 3.1);
		a *= 0.5;
	}
	return v;
}

// Organic churn field in 0..1 — a domain-warped fbm scrolling with `t`. Same signature as the old
// foam_churn so both call sites (shore foam + sparkle) just inherit the organic pattern.
float foam_churn(vec2 p, float t) {
	vec2 q = p * foam_scale;
	vec2 warp = vec2(fbm(q * 0.5 + vec2(0.0, t * 0.15)), fbm(q * 0.5 + vec2(5.2, -t * 0.12)));
	return clamp(fbm(q + warp + vec2(t * 0.1, -t * 0.08)), 0.0, 1.0);
}

// A cheap ripple normal (3 value-noise taps, not full fbm) used to shimmer the fresnel sky reflection.
vec3 ripple_normal(vec2 p, float t) {
	vec2 sp = p * ripple_scale + vec2(t * 0.15, -t * 0.1);
	float e = 2.0;
	float h0 = vnoise(sp);
	float hx = vnoise(sp + vec2(e, 0.0));
	float hz = vnoise(sp + vec2(0.0, e));
	return normalize(vec3((h0 - hx) * ripple_strength, 1.0, (h0 - hz) * ripple_strength));
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = mesh_depth ? COLOR.r * 16.0 : sample_depth(world.xz);
	v_depth = d;
	v_world_xz = world.xz;

	// Swell is sampled at the Doppler-softened position (world.xz - wave_drift). Depth + foam still use the
	// true world.xz above, so only the crest PHASE eases when the observer sprints — geography is untouched.
	vec2 swell_xz = world.xz - wave_drift;

	float df = clamp((d - shallow_depth) / max(deep_depth - shallow_depth, 0.001), 0.0, 1.0);
	float len_factor = mix(1.0, deep_len_mult, df);
	float spd_factor = mix(1.0, deep_spd_mult, df);
	float amp = wave_amp * df;
	float t = wave_time * wave_speed * spd_factor;
	float wl = wave_len * len_factor;
	float h = 0.0;
	if (amp > 0.0001) {
		h += swell(swell_xz, vec2(1.0, 0.0), wl * 1.0, amp * 1.0, t * 1.0);
		h += swell(swell_xz, vec2(0.6, 0.8), wl * 1.7, amp * 0.5, t * 0.7);
		h += swell(swell_xz, vec2(-0.8137, 0.5812), wl * 1.4, amp * 0.35, t * 0.85);
		h += swell(swell_xz, vec2(0.2060, -0.9786), wl * 1.1, amp * 0.15, t * 1.0);
	}
	if (rogue_amp > 0.0001) {
		float rd = distance(world.xz, rogue_center);
		float g = exp(-(rd * rd) / (2.0 * rogue_radius * rogue_radius));
		h += rogue_amp * g * sin(rd * 0.03 - t * 1.2);
	}
	VERTEX.y += h;
	v_world = vec3(world.x, world.y + h, world.z);
}

void fragment() {
	float d = v_depth;
	if (d <= 0.0) {
		// Land (ground above the water line): show nothing so the terrain reads through. (Belt-and-
		// braces with the terrain occlusion — covers the plane region beyond the loaded chunks too.)
		discard;
	}
	float t_shallow = clamp(d / shallow_depth, 0.0, 1.0);
	float t_deep = clamp((d - shallow_depth) / max(deep_depth - shallow_depth, 0.001), 0.0, 1.0);
	vec4 col = mix(col_shallow, col_mid, t_shallow);
	col = mix(col, col_deep, t_deep);
	// Murk opacity ramps toward the deep alpha by murk_depth (faster than the colour ramp): the shallows
	// keep their clear tint alpha, the deeps go near-opaque so the seabed vanishes at range.
	float t_murk = clamp((d - shallow_depth) / max(murk_depth - shallow_depth, 0.001), 0.0, 1.0);
	float opacity = mix(col_shallow.a, col_deep.a, t_murk);

	// Fresnel sky reflection (Mid+): at grazing view angles the surface takes on the sky/horizon colour +
	// a sun glint, rippled for shimmer. A cheap stand-in for a true planar reflection (no second render).
	if (quality >= 1) {
		vec3 view_dir = normalize(v_world - cam_pos);          // camera → surface (points downward-ish)
		vec3 nrm = ripple_normal(v_world_xz, wave_time);       // up, bent by the ripple field
		float fres = pow(clamp(1.0 - max(dot(-view_dir, nrm), 0.0), 0.0, 1.0), 4.0);   // Schlick-ish
		vec3 refl_col;
		if (quality >= 2 && use_planar) {
			// HIGH: sample the true mirror render at the screen position, rippled for shimmer.
			vec2 ruv = SCREEN_UV;
			if (reflect_flip_x) { ruv.x = 1.0 - ruv.x; }
			ruv += nrm.xz * planar_distort;
			refl_col = texture(reflection_tex, clamp(ruv, vec2(0.001), vec2(0.999))).rgb;
		} else {
			// MID: the cheap fresnel SKY reflection — reflected ray tints from horizon → overhead + a sun streak.
			vec3 refl = reflect(view_dir, nrm);
			float sky_t = clamp(refl.y, 0.0, 1.0);
			refl_col = mix(sky_horizon_color.rgb, sky_top_color.rgb, sky_t);
			float sun = pow(max(dot(refl, normalize(sun_dir)), 0.0), 48.0);   // tight specular sun streak
			refl_col += sun_color.rgb * sun;
		}
		col.rgb = mix(col.rgb, refl_col, clamp(fres * reflect_strength, 0.0, 1.0));
	}

	// Animated shore foam over the foam_band nearest the waterline. A solid core right at the line hides
	// any water/shore gap; churning blotches ride outward from it. The foam carries its OWN alpha so it
	// stays opaque at the shore even as the water body's alpha fades in.
	float shore = 1.0 - clamp(d / foam_band, 0.0, 1.0);            // 1 at waterline → 0 by foam_band depth
	float core = 1.0 - clamp(d / (foam_band * 0.35), 0.0, 1.0);    // near-solid strip right at the line
	float foam = core;
	// The value-noise churn is only visible over the thin shore band (shore > 0), so skip its (fbm) cost on
	// the vast deep-water interior — keeps Low tier cheap even though the churn is now organic noise.
	if (shore > 0.001) {
		foam = max(core, smoothstep(0.45, 0.80, foam_churn(v_world_xz, wave_time * foam_scroll)) * shore);
	}
	col.rgb = mix(col.rgb, col_foam.rgb, foam);
	// Y2K toon seafoam: quantise the near-shore depth band into HARD cel-shaded rings hugging the
	// waterline, warped by the same churn so the rings wobble like cartoon surf. Layered over the foam.
	float sf_toon = 0.0;
	float sf = 1.0 - clamp(d / seafoam_band, 0.0, 1.0);          // 1 at the waterline → 0 by seafoam_band depth
	if (sf > 0.001) {
		float sf_churn = foam_churn(v_world_xz, wave_time * foam_scroll);
		float sf_ramp = clamp(sf + (sf_churn - 0.5) * seafoam_churn, 0.0, 1.0);
		float sf_steps = max(float(seafoam_steps), 1.0);
		sf_toon = ceil(sf_ramp * sf_steps) / sf_steps;          // hard stepped rings, 0 outside the band
		col.rgb = mix(col.rgb, col_seafoam.rgb, sf_toon * col_seafoam.a);
	}
	// Organic sun-sparkle (Mid+): sparse twinkling glints over the open water — high-frequency fbm
	// thresholded to sparse peaks that drift over time, so the surface glints like Wave Race / Sunshine
	// WITHOUT the old sine-lattice grid. Off on Low, brighter on High. Suppressed on the foam.
	if (quality >= 1) {
		float spk = fbm(v_world_xz * (foam_scale * 4.0) + vec2(wave_time * 0.5, wave_time * 0.37));
		float glint = smoothstep(0.66, 0.82, spk) * (1.0 - foam) * clamp(t_shallow, 0.0, 1.0);
		col.rgb += col_foam.rgb * glint * ((quality >= 2) ? 0.9 : 0.5);
	}
	// Alpha fade-in across the foam band, so the open water still dissolves into the dry shore (no hard rim).
	float edge = clamp(d / foam_band, 0.0, 1.0);
	ALBEDO = col.rgb * (mesh_depth ? mesh_light : 1.0);
	// The toon seafoam carries its own opacity too, so its bright rings stay solid right at the shore.
	ALPHA = max(opacity * edge, max(foam * col_foam.a, sf_toon * col_seafoam.a));
}
