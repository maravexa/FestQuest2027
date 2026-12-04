shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// Test-only copy of the original material, never selected by gameplay.
uniform float proof_time = 14.75;
uniform bool body = false;

// Downstream-scrolling sheets use the same blue-gray palette as the Genesee
// surface. UVs are in metres; the finest streaks fade by pixel footprint.
float hash(vec2 p) {
	return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}

float spray_noise(vec2 p) {
	vec2 a=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash(a),hash(a+vec2(1.0,0.0)),f.x),
		mix(hash(a+vec2(0.0,1.0)),hash(a+vec2(1.0,1.0)),f.x),f.y);
}

void fragment() {
	vec2 p=UV;
	float density=spray_noise(vec2(p.x*0.7,p.y*0.11-proof_time*0.95));
	float lanes=spray_noise(vec2(p.x*3.0,p.y*0.18-proof_time*1.67));
	float footprint=max(length(dFdx(p)),length(dFdy(p)));
	float fine=1.0-smoothstep(0.2,1.25,footprint);
	float bottom=smoothstep(13.0,30.0,p.y);
	float foam=smoothstep(0.19,0.80,0.56*density+0.36*lanes*fine+0.20*bottom);
	ALBEDO=mix(vec3(0.33,0.53,0.56),vec3(0.86,0.94,0.91),clamp(0.25+0.69*foam,0.0,1.0));
	ALPHA=COLOR.a*(0.71+0.29*foam);
	if (body) {
		ALBEDO=COLOR.rgb;
		ALPHA=COLOR.a*(0.55/0.17);
	}
}
