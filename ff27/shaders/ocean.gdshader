// ocean.gdshader — the FF27 water surface, drawn on OceanRenderer's camera-following plane.
//
// The shoreline is NOT clipped into this mesh: the plane is a flat sheet that extends UNDER the land,
// and the opaque terrain drawn in front of it occludes it wherever the ground is above water — so the
// coastline is pixel-perfect at any slope, with none of the per-cell stair-stepping / air-pocket
// artefacts of the old terrain-conforming water mesh. Colour + wave amplitude come from a CPU-baked
// depth field (depth_tex), so this stays Compatibility/GL3.3-safe (no screen-space depth read).
//
// The vertex wave sum is the EXACT mirror of res://ff27/scripts/water_waves.gd — keep the two in sync.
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

// CPU-baked water-column depth, covering a region_size square centred on region_center (world XZ).
// Stored 8-bit-normalised as depth/(2*depth_encode)+0.5 so it filters linearly on any GPU (RGBA8).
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

// Live rogue swell (deep ocean only) — amplitude is enveloped on the CPU (OceanState) and pushed here.
uniform vec2 rogue_center = vec2(0.0);
uniform float rogue_amp = 0.0;
uniform float rogue_radius = 70.0;

// Animated shore foam: a procedural (texture-free) churn hugging the waterline over the foam_band, so
// the foam moves instead of sitting as a flat rim — hides the small water/shore gaps. foam_scale is the
// pattern's spatial frequency; foam_scroll is how fast it churns (driven off the wave clock).
uniform float foam_scale = 0.25;
uniform float foam_scroll = 0.6;

// VideoSettings water-quality tier (0 = Low, 1 = Mid, 2 = High). Gates the tiered fragment FX (sparkle
// now; a reflection/ripple pass is reserved for Mid+). Fragment-only — never the vertex wave sum, which
// must stay the exact mirror of water_waves.gd for buoyancy.
uniform int quality = 1;

varying float v_depth;
varying vec2 v_world_xz;

float sample_depth(vec2 world_xz) {
	vec2 uv = (world_xz - region_center) / region_size + 0.5;
	return (texture(depth_tex, uv).r - 0.5) * 2.0 * depth_encode;
}

// One swell component (vertical only) — mirrors WaterWaves._w.
float swell(vec2 p, vec2 dir, float len, float amp, float t) {
	float k = 6.283185307179586 / len;
	return amp * sin((dir.x * p.x + dir.y * p.y) * k + t);
}

// Cheap texture-free foam churn: two crossed scrolling sine lobes remapped to a soft 0..1 blotchy field.
float foam_churn(vec2 p, float t) {
	float a = sin(p.x * foam_scale + t) * cos(p.y * foam_scale * 1.3 - t * 0.8);
	float b = sin((p.x + p.y) * foam_scale * 0.6 - t * 1.3);
	return clamp(0.5 + 0.35 * a + 0.25 * b, 0.0, 1.0);
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = sample_depth(world.xz);
	v_depth = d;
	v_world_xz = world.xz;

	float df = clamp((d - shallow_depth) / max(deep_depth - shallow_depth, 0.001), 0.0, 1.0);
	float len_factor = mix(1.0, deep_len_mult, df);
	float spd_factor = mix(1.0, deep_spd_mult, df);
	float amp = wave_amp * df;
	float t = wave_time * wave_speed * spd_factor;
	float wl = wave_len * len_factor;
	float h = 0.0;
	if (amp > 0.0001) {
		h += swell(world.xz, vec2(1.0, 0.0), wl * 1.0, amp * 1.0, t * 1.0);
		h += swell(world.xz, vec2(0.6, 0.8), wl * 1.7, amp * 0.5, t * 0.7);
		h += swell(world.xz, vec2(-0.8137, 0.5812), wl * 1.4, amp * 0.35, t * 0.85);
		h += swell(world.xz, vec2(0.2060, -0.9786), wl * 1.1, amp * 0.15, t * 1.0);
	}
	if (rogue_amp > 0.0001) {
		float rd = distance(world.xz, rogue_center);
		float g = exp(-(rd * rd) / (2.0 * rogue_radius * rogue_radius));
		h += rogue_amp * g * sin(rd * 0.03 - t * 1.2);
	}
	VERTEX.y += h;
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
	// Animated shore foam over the foam_band nearest the waterline. A solid core right at the line hides
	// any water/shore gap; churning blotches ride outward from it. The foam carries its OWN alpha so it
	// stays opaque at the shore even as the water body's alpha fades in.
	float shore = 1.0 - clamp(d / foam_band, 0.0, 1.0);            // 1 at waterline → 0 by foam_band depth
	float core = 1.0 - clamp(d / (foam_band * 0.35), 0.0, 1.0);    // near-solid strip right at the line
	float foam = max(core, smoothstep(0.35, 0.85, foam_churn(v_world_xz, wave_time * foam_scroll)) * shore);
	col.rgb = mix(col.rgb, col_foam.rgb, foam);
	// Y2K sun-sparkle (Mid+): sparse twinkling glints over the open water — a high-frequency thresholded
	// churn that shifts over time, so the surface glints like Wave Race / Sunshine. Off on Low, brighter
	// on High. Suppressed on the foam and right at the shore.
	if (quality >= 1) {
		float spk = foam_churn(v_world_xz * 3.7, wave_time * 1.7);
		float glint = smoothstep(0.86, 0.98, spk) * (1.0 - foam) * clamp(t_shallow, 0.0, 1.0);
		col.rgb += col_foam.rgb * glint * ((quality >= 2) ? 0.9 : 0.5);
	}
	// Alpha fade-in across the foam band, so the open water still dissolves into the dry shore (no hard rim).
	float edge = clamp(d / foam_band, 0.0, 1.0);
	ALBEDO = col.rgb;
	ALPHA = max(opacity * edge, foam * col_foam.a);
}
