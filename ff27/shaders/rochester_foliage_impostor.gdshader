shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_disabled;

// The alpha, branch silhouette, and diffuse daylight color were baked from
// eight views of the exact same CC0 source geometry. One texture lookup per
// fragment, two triangles per tree, no scene-facing normals after midnight.
uniform sampler2D oak : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D conifer : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying flat vec2 atlas_cell;
varying flat float needle;

void vertex() {
	vec3 pos = MODEL_MATRIX[3].xyz;
	vec3 delta = INV_VIEW_MATRIX[3].xyz - pos;
	delta.y = 0.0;
	float distance_xz = length(delta);
	vec3 facing = distance_xz > 0.01 ? delta/distance_xz : vec3(0.0,0.0,1.0);
	vec3 right = normalize(cross(vec3(0.0,1.0,0.0),facing));
	float yaw = atan(facing.x,facing.z);
	float frame = mod(floor(yaw * (8.0 / TAU) + INSTANCE_CUSTOM.g * 8.0 + 0.5),8.0);
	atlas_cell = vec2(mod(frame,4.0),floor(frame/4.0));
	needle = INSTANCE_CUSTOM.r;
	// Instance scale preserves each crown width and elevation. Tilting the
	// plane toward a chase camera would float the root, so rotate about Y only.
	vec3 sizes = vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),1.0);
	MODELVIEW_MATRIX = VIEW_MATRIX*mat4(vec4(right*sizes.x,0.0),
		vec4(0.0,sizes.y,0.0,0.0),vec4(facing,0.0),vec4(pos,1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	if (distance_xz > 265.0) {
		VERTEX = vec3(0.0); // Per-instance range even inside a visible cell.
	}
}

void fragment() {
	// Keep filtering inside the edge-padded tile, never into another pose.
	vec2 uv = (atlas_cell + clamp(UV,vec2(0.007),vec2(0.993)))/vec2(4.0,2.0);
	vec4 leaf;
	if (needle > 0.5) {
		leaf = texture(conifer,uv);
	} else {
		leaf = texture(oak,uv);
	}
	ALBEDO = leaf.rgb * vec3(0.92,0.96,0.93);
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = 0.34;
	// Blend toward above to keep a physical response to overhead sun instead of
	// bleaching one camera-facing side. Ambient lighting stays scene-owned.
	NORMAL = normalize(mix(NORMAL,(VIEW_MATRIX*vec4(0.0,1.0,0.0,0.0)).xyz,0.76));
	ROUGHNESS = 1.0;
}
