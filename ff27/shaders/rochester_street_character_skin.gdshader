// BodyRegionMap packs the body_v1 anatomical region as COLOR.r * 255.
// Retain the player's existing skin, eye and outfit materials everywhere else.
shader_type spatial;

uniform int region_mask = 0;
uniform vec4 body_tint : source_color = vec4(1.0);
uniform sampler2D body_albedo : source_color, hint_default_white;
uniform float body_roughness = 0.8;
uniform float body_metallic = 0.0;
varying float covered_vertex;

void vertex() {
	int index = clamp(int(round(COLOR.r * 255.0)), 0, 5);
	covered_vertex = (region_mask & (1 << index)) != 0 ? 1.0 : 0.0;
}

void fragment() {
	// Inner triangles only; mixed region edges blend into the skin at cuffs.
	if (covered_vertex > 0.75) {
		discard;
	}
	ALBEDO = texture(body_albedo, UV).rgb * body_tint.rgb;
	ROUGHNESS = body_roughness;
	METALLIC = body_metallic;
}
