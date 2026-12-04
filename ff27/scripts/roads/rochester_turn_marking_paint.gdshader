shader_type spatial;
render_mode cull_back;
uniform sampler2D aggregate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 paint : source_color = vec4(0.81,0.80,0.77,1.0);
varying vec2 surface_xz;
void vertex() {
	surface_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	vec3 texel = texture(aggregate, surface_xz/1.08).rgb;
	float grain = dot(texel,vec3(0.2126,0.7152,0.0722));
	if (!OUTPUT_IS_SRGB) {
		grain = pow(max(grain,0.0),1.0/2.2);
	}
	ALBEDO = paint.rgb * mix(0.78,0.98,smoothstep(0.28,0.72,grain));
	ROUGHNESS = 0.82;
	SPECULAR = 0.22;
}
