// retro_psx.gdshader — the GEOMETRY half of the "retro" RenderProfile (PSX look), applied per-material.
//
// This is the optional, in-material part of the retro path: vertex snapping (the wobble), affine / non-
// perspective-correct UVs (the texture "swim"), and reduced colour depth. The PIXELATION half is the
// low-resolution SubViewport + nearest upscale that RenderProfile sets up; the dither/quantise half is the
// screen-space retro_post.gdshader. Together they read as PSX without touching the source geometry.
//
// NOTE (no Godot binary here — see CLAUDE.md): the constants below are conventional starting values; the
// snap grid and colour levels want an in-engine tune per context (see the task's report-back). Used as a
// material_override it replaces the source material's textures with this uniform set, so it suits the flat-
// shaded character bodies; a textured body should feed its albedo into `albedo_tex`.
shader_type spatial;
render_mode specular_disabled, vertex_lighting;

// Vertex-snap grid resolution in normalised device units. Lower = chunkier wobble (PSX ≈ 160 across).
uniform float snap_grid = 160.0;
// Colour-depth quantisation (PSX ≈ 16–32 levels per channel = the 15-bit look).
uniform float color_levels = 32.0;
// Toggle affine (non-perspective-correct) UVs — the signature texture swim on large near polygons.
uniform bool affine = true;

uniform sampler2D albedo_tex : source_color, filter_nearest, hint_default_white;
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

varying float v_w;

void vertex() {
	// Snap the vertex in clip space onto a coarse grid (the PSX integer-vertex wobble).
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	clip.xy = round(clip.xy / clip.w * snap_grid) / snap_grid * clip.w;
	POSITION = clip;
	// Affine UVs: pre-multiply by w so the GPU's perspective-correct interpolation is cancelled when we
	// divide back out in fragment(). This re-creates the PSX lack of perspective correction.
	v_w = clip.w;
	if (affine) {
		UV *= clip.w;
	}
}

void fragment() {
	vec2 uv = UV;
	if (affine) {
		uv /= v_w;
	}
	vec4 tex = texture(albedo_tex, uv) * albedo_color;
	tex.rgb = floor(tex.rgb * color_levels) / color_levels;
	ALBEDO = tex.rgb;
	ALPHA = tex.a;
}
