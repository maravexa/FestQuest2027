// slot_reel_blur.gdshader — cheap 9-tap box blur for the slot-machine reels.
// Compatibility-renderer (GL 3.3) friendly: samples only the node's own TEXTURE.
// blur_amount == 0.0 collapses every tap onto the same UV, so the reel renders
// sharp; the SlotMachineController raises it while a reel is spinning.
shader_type canvas_item;

uniform float blur_amount : hint_range(0.0, 12.0) = 0.0;

void fragment() {
	vec2 ps = TEXTURE_PIXEL_SIZE * blur_amount;
	vec4 sum = vec4(0.0);
	sum += texture(TEXTURE, UV + vec2(-ps.x, -ps.y));
	sum += texture(TEXTURE, UV + vec2(0.0, -ps.y));
	sum += texture(TEXTURE, UV + vec2(ps.x, -ps.y));
	sum += texture(TEXTURE, UV + vec2(-ps.x, 0.0));
	sum += texture(TEXTURE, UV);
	sum += texture(TEXTURE, UV + vec2(ps.x, 0.0));
	sum += texture(TEXTURE, UV + vec2(-ps.x, ps.y));
	sum += texture(TEXTURE, UV + vec2(0.0, ps.y));
	sum += texture(TEXTURE, UV + vec2(ps.x, ps.y));
	COLOR = sum / 9.0;
}
