// Supplemental lamp bounce for Rochester road and sidewalk receivers ONLY.
// Page index is nearest-filtered; the world atlas is linear with a 1-texel gutter.
// Independent ground/upper-deck slots + height rejection prevent stacked-road bleed.
global uniform sampler2D roc_pavement_page : filter_nearest, repeat_disable;
global uniform sampler2D roc_pavement_atlas : filter_linear, repeat_disable;
global uniform vec4 roc_pavement_grid;
global uniform vec2 roc_pavement_layout;
global uniform vec2 roc_pavement_state;
global uniform vec4 roc_pavement_near_a;
global uniform vec4 roc_pavement_near_b;
global uniform vec4 roc_pavement_near_c;

float roc_height_filtered(vec2 addr, vec2 local_texel, float y) {
	vec2 slot = floor(addr * 255.0 + 0.5) - 1.0;
	if (slot.x < 0.0 || slot.y < 0.0) { return 0.0; }
	vec2 atlas_px = slot * roc_pavement_layout.y + local_texel;
	vec2 tap = textureLod(roc_pavement_atlas,atlas_px / vec2(textureSize(roc_pavement_atlas,0)),0.0).rg;
	float height = tap.g / max(tap.r,0.001);
	return min(1.22,tap.r) * (1.0 - smoothstep(0.72,2.15,abs(height - y)));
}

float roc_near_real(vec4 lamp, vec3 p) {
	if (lamp.w <= 0.0) { return 0.0; }
	vec2 dxz = p.xz - lamp.xz;
	float lens = 1.0 - smoothstep(0.27,1.0,dot(dxz,dxz)/(lamp.w*lamp.w));
	float band = 1.0 - smoothstep(0.65,2.0,abs(p.y-lamp.y));
	return band*lens;
}

vec3 roc_pavement_emit(vec3 p, vec3 eye, vec3 albedo, bool compatibility) {
	if (roc_pavement_state.x <= 0.001) { return vec3(0.0); }
	vec2 world_cell = floor(p.xz / 64.0);
	vec2 page_cell = world_cell - roc_pavement_grid.xy;
	if (any(lessThan(page_cell,vec2(0.0))) || any(greaterThanEqual(page_cell,roc_pavement_grid.zw))) { return vec3(0.0); }
	vec2 eye_delta = p.xz - eye.xz;
	float view = roc_pavement_state.y;
	float fade = 1.0-smoothstep((view-115.0)*(view-115.0),view*view,dot(eye_delta,eye_delta));
	if (fade <= 0.001) { return vec3(0.0); }
	vec4 address = textureLod(roc_pavement_page,(page_cell+0.5)/roc_pavement_grid.zw,0.0);
	// World centers at half texel inside a cell, plus one replicated gutter.
	vec2 local_sample = (p.xz - world_cell*64.0)*(roc_pavement_layout.x/64.0) + vec2(1.0);
	float power=max(roc_height_filtered(address.rg,local_sample,p.y),
		roc_height_filtered(address.ba,local_sample,p.y));
	if (power <= 0.001) { return vec3(0.0); }
	float real=max(roc_near_real(roc_pavement_near_a,p),
		max(roc_near_real(roc_pavement_near_b,p),roc_near_real(roc_pavement_near_c,p)));
	float light = power*fade*(1.0-0.78*real)*roc_pavement_state.x;
	// Display and linear renderers receive comparable broad luminance without
	// washing out aggregate or white paint. Model diffuse reflectance only.
	vec3 color = compatibility ? vec3(1.0,0.85,0.65) : vec3(1.0,0.70,0.42);
	return albedo * color * light * (compatibility ? 0.79 : 0.57);
}
