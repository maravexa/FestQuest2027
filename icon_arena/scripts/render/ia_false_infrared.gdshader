shader_type spatial;
// Authored opaque surface variant for the reviewed Arena scans and stock body materials.
// Existing texture detail, normal map, roughness and world triplanar scale remain in one pass.
uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D base_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap;
uniform bool use_texture = false;
uniform bool use_roughness = false;
uniform bool use_normal = false;
uniform bool world_triplanar = false;
uniform vec3 uv_scale = vec3(1.0);
uniform float normal_strength = 1.0;
uniform float roughness_value = 0.88;
uniform float infrared_strength = 0.0;
uniform float infrared_tone = 0.5;
varying vec3 world_position;
varying vec3 world_normal;
void vertex() {
 world_position=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 world_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
vec3 tri_sample(sampler2D source,vec3 weights) {
 vec3 p=world_position*uv_scale;
 return texture(source,p.zy).rgb*weights.x+texture(source,p.xz).rgb*weights.y+texture(source,p.xy).rgb*weights.z;
}
void fragment() {
 vec3 weights=pow(abs(world_normal),vec3(4.0)); weights/=max(dot(weights,vec3(1.0)),0.001);
 vec3 rgb=base_color.rgb;
 if (use_texture) rgb*=world_triplanar?tri_sample(base_texture,weights):texture(base_texture,UV*uv_scale.xy).rgb;
 ALBEDO=rgb;
 if (infrared_strength>0.0) {
  float detail=dot(rgb,vec3(0.2126,0.7152,0.0722));
  ALBEDO=mix(rgb,vec3(infrared_tone)*(0.82+detail*0.18),infrared_strength);
 }
 ROUGHNESS=roughness_value;
 if (use_roughness) ROUGHNESS*=world_triplanar?tri_sample(roughness_texture,weights).r:texture(roughness_texture,UV*uv_scale.xy).r;
 if (use_normal) {
  if (world_triplanar) {
   vec3 p=world_position*uv_scale;
   vec3 nx=texture(normal_texture,p.zy).rgb*2.0-1.0;
   vec3 ny=texture(normal_texture,p.xz).rgb*2.0-1.0;
   vec3 nz=texture(normal_texture,p.xy).rgb*2.0-1.0;
   nx.xy*=normal_strength;ny.xy*=normal_strength;nz.xy*=normal_strength;
   vec3 n=vec3(nx.z*sign(world_normal.x),nx.y,nx.x)*weights.x;
   n+=vec3(ny.x,ny.z*sign(world_normal.y),ny.y)*weights.y;
   n+=vec3(nz.x,nz.y,nz.z*sign(world_normal.z))*weights.z;
   NORMAL=normalize(mat3(VIEW_MATRIX)*n);
  } else {
   NORMAL_MAP=texture(normal_texture,UV*uv_scale.xy).rgb;
   NORMAL_MAP_DEPTH=normal_strength;
  }
 }
}
