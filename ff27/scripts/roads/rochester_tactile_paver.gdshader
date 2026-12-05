shader_type spatial;
render_mode cull_disabled;
#include "res://ff27/scripts/roads/rochester_pavement_light.gdshaderinc"

uniform vec3 cast_iron_orange : source_color = vec3(0.87, 0.31, 0.055);
varying vec3 pavement_world;
void vertex() { pavement_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// 60 mm centres. Resolve the 25 mm dome near the player then let the
	// pattern converge to its mean to avoid shimmer at a distance.
	vec2 p = fract(UV / 0.06 + 0.5) - 0.5;
	float footprint = fwidth(UV.x) + fwidth(UV.y);
	float dome = (1.0 - smoothstep(0.17, 0.23, length(p))) * (1.0 - smoothstep(0.01, 0.042, footprint));
	float edge = smoothstep(0.0, 0.016, min(UV.x, 0.61 - UV.x));
	ALBEDO = cast_iron_orange * mix(0.67, 1.0, edge) * (0.91 + 0.20 * dome);
	ROUGHNESS = 0.86 - dome * 0.17;
	if (length(p) > 0.001) {
		NORMAL_MAP = vec3(0.5 - p * (1.55 * dome), 1.0);
	}
	EMISSION = roc_pavement_emit(pavement_world, CAMERA_POSITION_WORLD, ALBEDO, OUTPUT_IS_SRGB);
}
