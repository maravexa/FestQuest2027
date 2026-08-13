// kaleidoscope.gdshader — the Jukebox's Kaleidoscope visualisation.
//
// A canvas_item shader, deliberately cheap: the Compatibility renderer on an integrated GPU is the
// target, and this covers the whole stage, so every instruction here is paid ~1M times a frame.
// No loops, no branches, one texture fetch — the spectrum arrives as a 1-pixel-tall texture
// (x = frequency band, red channel = energy) because a uniform float array would have to be
// re-uploaded element by element, while a texture is one upload.
//
// The shape is a polar fold: the angle is wrapped into one wedge and then mirrored about the
// wedge's centre line — the same thing a ring of mirrors does to a real kaleidoscope's wedge, done
// once per pixel so the figure has no polygon edges anywhere in it.
shader_type canvas_item;
render_mode blend_mix;

uniform sampler2D bands_tex : filter_linear, repeat_disable;
uniform vec4 accent : source_color = vec4(1.0);
uniform vec4 accent_dim : source_color = vec4(0.35, 0.28, 0.10, 1.0);
// Seconds, supplied by the visualiser rather than read from TIME: the Jukebox runs over a paused
// tree, and TIME keeps advancing while the game is paused, so driving motion from it would make the
// warp jump whenever the player pauses and resumes.
uniform float elapsed = 0.0;
uniform float peak = 0.0;
uniform float aspect = 1.0;
uniform float segments = 6.0;
// The Rainbow palette's ramp has to walk the hue wheel rather than mix in RGB — mixing two hues in
// RGB passes through grey, which on a figure this size is a dead band across the middle of it. The
// CPU sends the dim end as HSV plus the signed step to the bright end (so the shader does not have
// to work out which way round the wheel to go), and `hue_wheel` blends between the two ramps rather
// than branching between them.
uniform float hue_wheel = 0.0;
uniform vec3 hsv_from = vec3(0.0);
uniform vec3 hsv_step = vec3(0.0);

vec3 hsv_to_rgb(vec3 c) {
	vec4 k = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + k.xyz) * 6.0 - k.www);
	return c.z * mix(k.xxx, clamp(p - k.xxx, 0.0, 1.0), c.y);
}

void fragment() {
	// Centre the UV and correct for the stage being wide, so the figure stays circular.
	vec2 uv = UV - vec2(0.5);
	uv.x *= aspect;

	float radius = length(uv) * 1.6;
	float angle = atan(uv.y, uv.x) + elapsed * 0.18;

	// Fold the angle into one segment, then mirror it about the segment's centre line.
	float wedge = TAU / segments;
	float folded = abs(mod(angle, wedge) - wedge * 0.5);

	// The spectrum read along the radius: bass at the centre, treble at the rim.
	float energy = texture(bands_tex, vec2(clamp(radius, 0.0, 1.0), 0.5)).r;

	// Two travelling waves — one around the fold, one outward — beat against each other so the
	// figure never settles into a repeating frame.
	float ripple = sin(folded * 9.0 - elapsed * 1.7 + energy * 7.0)
		* sin(radius * 11.0 - elapsed * 1.1);
	float glow = clamp(energy * (0.55 + 0.45 * ripple) + peak * 0.18, 0.0, 1.0);

	// Fade to nothing before the corners, so the shader never paints a hard rectangular edge over
	// the stage's rounded frame.
	float vignette = smoothstep(1.05, 0.25, radius);

	vec3 tint = mix(
		mix(accent_dim.rgb, accent.rgb, glow),
		hsv_to_rgb(hsv_from + hsv_step * glow),
		hue_wheel);
	COLOR = vec4(tint, vignette * clamp(0.10 + glow * 1.15, 0.0, 1.0));
}
