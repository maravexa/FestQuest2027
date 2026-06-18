// cutscene_transition.gdshader — the masked-cover transitions for SceneTransition.
//
// A single full-screen ColorRect uses this. `progress` drives the effect from 0 (fully CLEAR — the
// cover is invisible, the scene behind shows) to 1 (fully COVERED — the cover_color fills the
// screen). SceneTransition animates progress 1->0 to reveal (intro) and 0->1 to cover (outro).
//
// `mode` selects the pattern: 1 fade (uniform alpha), 2 wipe (left-to-right), 3 dissolve (fine
// random cells), 4 pixelate (coarse blocky cells). The dissolve/pixelate threshold is remapped by
// `softness` so progress 0 and 1 are always exactly clear/covered with no residual seam.
// All maths are GL Compatibility (ES 3.0) safe — no screen-texture sampling, just a procedural mask.
shader_type canvas_item;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform int mode : hint_range(1, 4) = 1;
uniform vec4 cover_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float softness : hint_range(0.001, 0.5) = 0.06;
// Cell grid for dissolve (mode 3) / pixelate (mode 4). x,y so blocks can be made square per aspect.
uniform vec2 cells = vec2(64.0, 36.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void fragment() {
	// Remap so the soft edge can't leave a seam at the endpoints.
	float pr = progress * (1.0 + 2.0 * softness) - softness;
	float a;
	if (mode == 2) {
		// Wipe: cover grows from the left edge.
		a = 1.0 - smoothstep(pr - softness, pr + softness, UV.x);
	} else if (mode == 3 || mode == 4) {
		// Dissolve / pixelate: each cell flips to covered once progress passes its random threshold.
		vec2 b = floor(UV * cells);
		float n = hash(b);
		a = smoothstep(n - softness, n + softness, pr);
	} else {
		// Fade: uniform alpha.
		a = progress;
	}
	COLOR = vec4(cover_color.rgb, cover_color.a * clamp(a, 0.0, 1.0));
}
