shader_type canvas_item;
// Shared attack-type glyphs carry black ink; use their alpha as a high-contrast HUD symbol.
void fragment() { COLOR=vec4(vec3(0.94),texture(TEXTURE,UV).a*COLOR.a); }
