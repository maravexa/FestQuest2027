shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 dark_ink : source_color;
uniform vec4 ribbon : source_color;
uniform vec4 accent : source_color;
uniform vec4 glint : source_color;
uniform float motif = 0.0;
uniform float phase = 0.0;
uniform float aspect = 1.7778;

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	float r = length(p);
	float a = atan(p.y, p.x + 0.0001);
	float flow;
	float detail;
	if (motif < 0.5) {
		// Skybridge: slowly drifting aurora ribbons and a fine prismatic interference pattern.
		float w = p.y + 0.18 * sin(p.x * 3.1 + phase) + 0.08 * sin(p.x * 7.0 - phase * 1.4);
		flow = sin(w * 18.0 + phase);
		detail = cos(w * 43.0 - p.x * 2.5 - phase * 0.6);
	} else if (motif < 1.5) {
		// Flatform: concentric liquid waves folding into a five-point rosette.
		float w = r + 0.05 * cos(a * 5.0 - r * 9.0 + phase);
		flow = cos(w * 27.0 - phase * 1.4);
		detail = cos(w * 56.0 - phase * 2.0);
	} else {
		// Crucible: mirrored heat currents threaded through an amber lattice.
		vec2 q = vec2(abs(p.x), p.y);
		float w = q.x * 8.0 - q.y * 7.0 + 1.6 * sin(q.y * 4.0 - phase);
		flow = cos(w + phase + cos(q.x * 13.0 + q.y * 9.0));
		detail = cos(w * 2.6 + phase * 0.5);
	}
	float edge = smoothstep(0.1, 0.95, r);
	float filaments = smoothstep(0.60, 0.96, detail);
	vec3 tone = mix(dark_ink.rgb, ribbon.rgb, (0.50 + flow * 0.34) * (0.52 + edge * 0.38));
	tone = mix(tone, accent.rgb, smoothstep(0.72, 1.0, flow) * (0.12 + edge * 0.22));
	ALBEDO = tone + glint.rgb * filaments * (0.12 + 0.2 * edge);
}
