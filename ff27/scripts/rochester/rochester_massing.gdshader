shader_type spatial;
render_mode cull_back;
uniform float window_strength = 0.34;
uniform bool footprint_instances = false;

// The tiled background kit has one opaque material. Surface dimensions and
// type are encoded on the mesh so the pattern stays fixed through streaming.
varying vec3 world_pos;
varying vec3 wall_tint;
varying flat vec2 catalog;
varying vec2 facade_uv;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wall_tint = COLOR.rgb;
	catalog = UV2;
	facade_uv = UV;
	if (footprint_instances) {
		float side_scale = abs(NORMAL.z)>0.5 ? length(MODEL_MATRIX[0].xyz) : length(MODEL_MATRIX[2].xyz);
		facade_uv *= vec2(side_scale,length(MODEL_MATRIX[1].xyz));
		catalog.y *= side_scale;
		catalog.x = UV2.x<0.5 ? 0.0 : floor(UV2.x)+mod(fract(UV2.x)+INSTANCE_CUSTOM.r*0.957,0.999);
	}
}

float rect_aa(vec2 p, vec2 half_extent) {
	vec2 d = abs(p) - half_extent;
	float edge = max(d.x,d.y);
	float aa = max(fwidth(edge), 0.001);
	return 1.0 - smoothstep(-aa,aa,edge);
}

float pane_hash(vec2 cell, float key) {
	// Stable authored seed plus face-local floor/bay, not camera or absolute world pixel.
	vec3 q = fract(vec3(cell, key)*vec3(0.1031,0.1030,0.0973));
	q += dot(q, q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

void fragment() {
	float dist = distance(world_pos,CAMERA_POSITION_WORLD);
	vec2 p = facade_uv;
	float detail = 1.0 - smoothstep(110.0,480.0,dist);
	float tone = 0.96 + 0.035*sin(dot(world_pos,vec3(0.39,0.19,0.56)));
	vec3 finish = wall_tint * tone;
	float window = 0.0;
	vec3 lighting = vec3(0.0);
	if (catalog.x > 0.5) {
		float style = floor(catalog.x);
		float commercial = step(2.0,style);
		float industrial = step(4.0,style);
		float office = step(3.0,style)*(1.0-industrial);
		vec2 spacing = mix(vec2(2.35,2.9),vec2(3.4,3.55),commercial);
		spacing.x = mix(spacing.x,2.65,office);
		spacing = mix(spacing,vec2(4.5,4.2),industrial);
		vec2 grid = (p-vec2(0.0,0.17)) / spacing;
		vec2 pane = fract(grid) - vec2(0.5,0.52);
		vec2 aperture = mix(vec2(0.22,0.28),vec2(0.36,0.29),commercial);
		aperture.y += office * 0.07 - industrial * 0.12;
		float clear_edges = smoothstep(0.14,0.32,min(p.x,catalog.y-p.x)) * smoothstep(0.25,0.65,p.y);
		float surround = rect_aa(pane,aperture+vec2(0.034,0.03))*clear_edges;
		window=rect_aa(pane,aperture)*clear_edges;
		float divider = (1.0-smoothstep(0.013,0.013+max(fwidth(pane.x),0.0001),abs(pane.x)))*detail;
		float sill = rect_aa(pane+vec2(0.0,aperture.y+0.044),vec2(aperture.x+0.055,0.018))*clear_edges*detail;
		vec2 brick = p / mix(vec2(0.29,0.088),vec2(0.48,0.18),commercial);
		brick.x += mod(floor(brick.y),2.0)*0.5;
		vec2 grout = min(fract(brick),1.0-fract(brick));
		float mortar = 1.0-smoothstep(0.014,0.049,min(grout.x,grout.y));
		float micro = (1.0-smoothstep(24.0,72.0,dist))*(1.0-office);
		finish=mix(finish,finish*0.69,mortar*micro*0.68);
		vec3 rim = mix(finish*0.62,vec3(0.25,0.25,0.23),commercial*0.5);
		finish=mix(finish,rim,surround);
		float glass_tone = 0.83 + 0.17*sin(dot(floor(grid),vec2(1.62,2.57))+world_pos.x*0.05);
		vec3 glass = vec3(0.073,0.105,0.129)*glass_tone;
		glass += vec3(0.026,0.043,0.054)*smoothstep(0.0,0.30,pane.y);
		finish=mix(finish,mix(glass,rim,divider),window);
		finish=mix(finish,rim*1.18,sill);
		// One mask in the same draw; silhouette detail can fall off without
		// losing illuminated rows across the downtown background.
		float seed = fract(catalog.x)*1024.0;
		float occupied = pane_hash(floor(grid),seed);
		float probability = mix(0.47,0.33,office);
		float is_lit = 1.0 - step(probability,occupied);
		float warm = occupied < probability*0.62 ? 1.0 : 0.0;
		vec3 hue = mix(vec3(0.68,0.80,1.0),vec3(1.0,0.76,0.51),warm);
		float curtain = mix(0.68,1.0,smoothstep(-0.2,0.31,pane.y));
		float distant = 1.0-smoothstep(560.0,900.0,dist);
		lighting = hue * is_lit * window * (1.0-0.78*divider) * curtain * distant * window_strength;

		// Once inter-window detail becomes subpixel, carry only its broad tint.
		finish=mix(mix(wall_tint,vec3(0.11,0.14,0.16),0.20),finish,detail);
	}
	ALBEDO = finish;
	EMISSION = lighting;
	ROUGHNESS = mix(0.93,0.38,window*detail);
	SPECULAR = mix(0.24,0.48,window*detail);
}
