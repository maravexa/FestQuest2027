shader_type spatial;
render_mode blend_mix, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

// No screen reads or renderer-specific buffers. The velocity field is in
// approximate fall-time coordinates, so material accelerates below the lip.
uniform int detail_tier = 1;
uniform float proof_time = -1.0;
varying float aeration;

float waterfall_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float waterfall_noise(vec2 p) {
	vec2 i=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(waterfall_hash(i),waterfall_hash(i+vec2(1.0,0.0)),f.x),
		mix(waterfall_hash(i+vec2(0.0,1.0)),waterfall_hash(i+vec2(1.0,1.0)),f.x),f.y);
}

void fragment() {
	vec2 p=UV;
	float seconds=proof_time>=0.0 ? proof_time : TIME;
	float y=max(0.0,p.y);
	float tau=sqrt(0.19+y*0.138)-0.4359;
	float splash=smoothstep(16.0,29.0,y);
	float head=1.0-smoothstep(0.70,5.80,y);
	float pixel=max(length(dFdx(p)),length(dFdy(p)));
	// Long coherent wet chutes are slow to meander; bubbly texture runs
	// through them quickly. Decoupling the two avoids a repeating zipper.
	float weave=waterfall_noise(vec2(p.x*0.091,y*0.044-seconds*0.066))-0.5;
	float flow_x=p.x+weave*(0.65+0.77*splash);
	float columns=waterfall_noise(vec2(flow_x*0.535,tau*1.39-seconds*1.10));
	float mass=waterfall_noise(vec2(flow_x*0.174-13.6,tau*0.66-seconds*0.44));
	float liquid_thickness=smoothstep(0.11,0.69,0.59*columns+0.41*mass);
	float base_bubbles=smoothstep(0.40,0.77,columns*0.66+mass*0.34+0.10*splash);
	// Real spillwater entrains air before it reaches the plunge pool, not
	// only in isolated white specks. Retain distinct dark, wet chutes.
	float foam=0.17+base_bubbles*(0.42+0.20*splash)+0.10*head+0.055*splash;
	float fine=1.0-smoothstep(0.16,0.69,pixel);

	if (detail_tier>=1 && fine>0.012) {
		float strands=waterfall_noise(vec2(flow_x*2.63+0.37*mass,tau*2.73-seconds*1.77));
		float pockets=waterfall_noise(vec2(p.x*0.83+3.8,tau*3.94-seconds*2.30));
		float breaks=smoothstep(0.52,0.86,strands*0.70+pockets*0.30);
		foam+=breaks*fine*(0.20+0.19*splash)*(0.56+0.44*liquid_thickness);
		// Finer spray is confined to splashing water. Preserve broader
		// streaks from the footbridge and let unresolved specks fade.
		if (detail_tier>=2 && pixel<0.28) {
			float capillaries=waterfall_noise(vec2(flow_x*6.82+8.8,tau*3.12-seconds*2.32));
			float air=waterfall_noise(vec2(p.x*2.01+24.6,tau*8.59-seconds*3.79));
			float detail=smoothstep(0.74,0.96,capillaries*0.79+air*0.21);
			float micros=1.0-smoothstep(0.07,0.28,pixel);
			foam+=detail*micros*(0.16+0.20*splash);
			NORMAL_MAP=vec3(0.50+(capillaries-0.5)*0.18*micros,
				0.50+(air-0.5)*0.15*micros,1.0);
			NORMAL_MAP_DEPTH=0.66;
		}
	}

	foam=clamp(foam,0.0,0.94);
	float facing=clamp(abs(dot(normalize(NORMAL),normalize(VIEW))),0.0,1.0);
	float r=pow(1.0-facing,3.4)*0.105;
	vec3 clear_water=mix(vec3(0.155,0.235,0.275),vec3(0.265,0.354,0.385),liquid_thickness);
	vec3 aerated=vec3(0.79,0.84,0.86);
	ALBEDO=mix(clear_water,aerated,foam+min(r,1.0-foam));
	ROUGHNESS=mix(0.28,0.76,foam);
	SPECULAR=mix(0.43,0.20,foam);
	aeration=foam;
	ALPHA=min(0.96,COLOR.a*(0.73+0.21*liquid_thickness+0.20*foam+r));
}

void light() {
	float incidence=dot(NORMAL,LIGHT);
	float direct=max(incidence,0.0);
	vec3 energy=LIGHT_COLOR*(ATTENUATION/PI);
	// Opposite-bank daylight scatters back through aerated water even on
	// a north-facing fall. Derive it from actual light, never emission:
	// it therefore runs down with the sun instead of glowing at night.
	float transmitted=0.0;
	if (LIGHT_IS_DIRECTIONAL) {
		float through=0.35+0.65*clamp(-incidence,0.0,1.0);
		transmitted=(0.37+0.52*aeration)*through;
	}
	DIFFUSE_LIGHT+=energy*ALBEDO*max(direct,transmitted);
	vec3 h=normalize(LIGHT+VIEW);
	float gloss=pow(max(dot(NORMAL,h),0.0),mix(70.0,12.0,ROUGHNESS));
	SPECULAR_LIGHT+=energy*gloss*direct*(0.16-0.105*aeration);
}
