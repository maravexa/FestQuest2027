shader_type spatial;
render_mode cull_back;
#include "res://ff27/scripts/roads/rochester_pavement_light.gdshaderinc"
uniform sampler2D aggregate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 paint : source_color = vec4(0.81,0.80,0.77,1.0);
varying vec3 pavement_world;
void vertex() {
	pavement_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 texel = texture(aggregate, pavement_world.xz/1.08).rgb;
	float grain = dot(texel,vec3(0.2126,0.7152,0.0722));
	if (!OUTPUT_IS_SRGB) {
		grain = pow(max(grain,0.0),1.0/2.2);
	}
	ALBEDO = paint.rgb * mix(0.78,0.98,smoothstep(0.28,0.72,grain));
 EMISSION=roc_pavement_emit(pavement_world,CAMERA_POSITION_WORLD,ALBEDO,OUTPUT_IS_SRGB);
	ROUGHNESS = 0.82;
	SPECULAR = 0.22;
}
