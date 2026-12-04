shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Scans and line work are independent. Irregular sedimentary ledges and a
// hand-fitted wet mask vary on metre scales and stay continuous through tiles.
uniform sampler2D slate_scan : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slate_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mineral_scan : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform int detail_tier = 1;
varying vec3 metres;

void vertex() {
	metres=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}

float shale_hash(vec2 p) {
	vec3 q=fract(vec3(p.xyx)*0.11369);
	q+=dot(q,q.yzx+19.19);
	return fract((q.x+q.y)*q.z);
}
float shale_noise(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(shale_hash(i),shale_hash(i+vec2(1,0)),f.x),
		mix(shale_hash(i+vec2(0,1)),shale_hash(i+vec2(1,1)),f.x),f.y);
}
vec2 spin(vec2 uv, float radians) {
	vec2 q=vec2(cos(radians),sin(radians));
	return vec2(dot(uv,vec2(q.x,-q.y)),dot(uv,q.yx));
}

void fragment() {
	vec2 p=vec2(metres.x+metres.z*0.25,metres.y);
	float macro=shale_noise(p*vec2(0.118,0.27));
	float layer_m=p.y+0.24*shale_noise(p*vec2(0.15,0.45))+0.13*sin(p.x*0.091);
	vec2 uv=vec2(p.x*0.255,layer_m*0.46);
	vec3 scan=texture(slate_scan,uv).rgb;
	float texel=max(length(dFdx(p)),length(dFdy(p)));
	float fine=1.0-smoothstep(0.19,0.69,texel);
	if(detail_tier>=1) {
		vec2 alt=spin(uv*0.64,0.41)+vec2(0.373,14.89);
		float patch=shale_noise(p*vec2(0.272,0.173)+27.0);
		scan=mix(scan,texture(slate_scan,alt).rgb,smoothstep(0.27,0.82,patch)*0.83);
		if(fine>0.012) {
			vec3 surface_normal=texture(slate_normal,uv).rgb;
			NORMAL_MAP=mix(vec3(0.5,0.5,1.0),surface_normal,0.74*fine);
			NORMAL_MAP_DEPTH=0.83;
		}
		if(detail_tier>=2 && fine>0.012) {
			vec2 det=spin(p*vec2(0.54,0.39),-0.28)+vec2(9.7,0.2);
			vec3 mineral=texture(mineral_scan,det).rgb;
			scan=mix(scan,mineral,(0.13+0.25*macro)*fine+0.06);
		}
	}

	// Bed boundaries are stratified but not perfectly horizontal,
	// broad and faint in the distance without pixel-sized mortar lines.
	float phase=layer_m*1.30+0.18*macro+0.13*sin(layer_m*1.73);
	float seam=min(fract(phase),1.0-fract(phase));
	float edge_aa=max(0.04,fwidth(phase));
	float division=(1.0-smoothstep(0.042,0.11+edge_aa,seam))*
		(1.0-smoothstep(0.48,0.95,edge_aa));
	float strata=0.87+0.26*shale_hash(vec2(floor(phase),0.67))-0.18*division;
	float cap=smoothstep(143.6,147.7,metres.y);
	float luminance=dot(scan,vec3(0.2126,0.7152,0.0722));
	vec3 pale=vec3(0.22,0.20,0.162);
	vec3 stone=mix(vec3(luminance)*vec3(0.93,0.99,1.045),scan,0.34);
	stone=mix(stone*1.28,stone*1.20+pale*0.24,cap);
	float damp=clamp(COLOR.a*(0.63+0.37*macro),0.0,0.97);
	float face_variation=0.91+0.12*macro+0.13*COLOR.r;
	vec3 albedo=stone*strata*mix(1.0,0.57,damp)*face_variation;
	ALBEDO=albedo;
	ROUGHNESS=mix(0.87,0.32,damp);
	SPECULAR=mix(0.27,0.55,damp);
	AO=1.0-0.17*division*fine;
	EMISSION=albedo*0.12;
}
