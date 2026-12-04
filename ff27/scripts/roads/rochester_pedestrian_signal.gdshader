shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
// Original small pictograms; no fonts, dynamic lights, texture imports or glows.
varying float signal_code;

void vertex() {
	signal_code=INSTANCE_CUSTOM.r;
}

float stroke(vec2 p,vec2 a,vec2 b,float r) {
	vec2 v=b-a;
	return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.0,1.0))-r;
}

void fragment() {
	vec2 p=UV;
	float s=1.0;
	vec3 lamp=vec3(1.0,0.25,0.018);
	if (signal_code>0.25 && signal_code<0.75) {
		lamp=vec3(0.91,0.95,1.0);
		s=length(p-vec2(0.54,0.18))-0.081;
		s=min(s,stroke(p,vec2(0.51,0.34),vec2(0.45,0.57),0.054));
		s=min(s,stroke(p,vec2(0.49,0.37),vec2(0.32,0.53),0.034));
		s=min(s,stroke(p,vec2(0.50,0.37),vec2(0.65,0.48),0.035));
		s=min(s,stroke(p,vec2(0.46,0.56),vec2(0.28,0.82),0.042));
		s=min(s,stroke(p,vec2(0.45,0.55),vec2(0.60,0.70),0.043));
		s=min(s,stroke(p,vec2(0.60,0.70),vec2(0.72,0.83),0.040));
	} else if (signal_code<0.75) {
		s=length((p-vec2(0.52,0.63))*vec2(1.0,0.95))-0.163;
		s=min(s,stroke(p,vec2(0.38,0.65),vec2(0.27,0.53),0.049));
		s=min(s,stroke(p,vec2(0.40,0.59),vec2(0.38,0.30),0.037));
		s=min(s,stroke(p,vec2(0.48,0.55),vec2(0.47,0.21),0.043));
		s=min(s,stroke(p,vec2(0.57,0.55),vec2(0.57,0.19),0.040));
		s=min(s,stroke(p,vec2(0.65,0.58),vec2(0.66,0.27),0.036));
	}
	float pixel=clamp(fwidth(s),0.004,0.1);
	ALBEDO=mix(vec3(0.012,0.014,0.014),lamp,1.0-smoothstep(-pixel,pixel,s));
}
