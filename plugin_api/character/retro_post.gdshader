// retro_post.gdshader — the SCREEN-SPACE half of the "retro" RenderProfile.
//
// Assigned as the CanvasItem `material` of the SubViewportContainer, so it post-processes the already-
// rendered low-resolution viewport image: reduced colour depth + ordered (Bayer 4x4) dithering, the classic
// "15-bit colour with dither" console read. The container's nearest-filter upscale supplies the pixelation;
// this supplies the colour banding/dither. Preserves the character's real colours (it works on the image),
// unlike the per-material retro_psx.gdshader which replaces textures.
//
// Constants are conventional starting values pending an in-engine tune (no Godot binary here — see CLAUDE.md).
shader_type canvas_item;

// Colour-depth quantisation per channel (lower = more banding; PSX ≈ 16–32).
uniform float color_levels = 32.0;
// 0 = no dither, 1 = full ordered dither applied before quantisation.
uniform float dither_strength : hint_range(0.0, 1.0) = 0.5;
// Pixel size of one Bayer cell on screen (keeps the dither pattern crisp after upscale).
uniform float dither_pixel = 2.0;

// Normalised 4x4 Bayer matrix (0..15)/16 - 0.5, centred so it adds/subtracts symmetrically.
const float BAYER[16] = float[](
	 0.0,  8.0,  2.0, 10.0,
	12.0,  4.0, 14.0,  6.0,
	 3.0, 11.0,  1.0,  9.0,
	15.0,  7.0, 13.0,  5.0
);

void fragment() {
	vec4 col = texture(TEXTURE, UV);
	// Ordered dither offset from the Bayer cell this fragment falls in.
	vec2 px = floor(FRAGCOORD.xy / dither_pixel);
	int idx = int(mod(px.x, 4.0)) + int(mod(px.y, 4.0)) * 4;
	float threshold = (BAYER[idx] / 16.0) - 0.5;
	col.rgb += (threshold / color_levels) * dither_strength;
	// Quantise to the reduced palette.
	col.rgb = floor(col.rgb * color_levels + 0.5) / color_levels;
	COLOR = col;
}
