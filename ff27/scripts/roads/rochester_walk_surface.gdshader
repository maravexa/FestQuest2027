shader_type spatial;
render_mode cull_disabled;
#include "res://ff27/scripts/roads/rochester_pavement_light.gdshaderinc"
#include "res://ff27/scripts/roads/rochester_finish_fields.gdshaderinc"
uniform sampler2D scan : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform bool curb = false;
uniform vec4 poured_dark : source_color = vec4(0.44,0.435,0.41,1.0);
uniform vec4 poured_light : source_color = vec4(0.64,0.635,0.608,1.0);
varying vec3 pavement_world;
void vertex(){ pavement_world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
void fragment() {
 vec2 world_xz=pavement_world.xz;
 // Project the unjointed grain continuously across adjoining corner triangles.
 // Only slab cuts are road-local, so they stay parallel to each sidewalk run.
 // Vertical curbs use their longitudinal/height frame (XZ would stretch vertically).
 vec2 grain_frame=curb?UV:finish_rotate(world_xz);
 vec3 sample_color=texture(scan,grain_frame*0.5).rgb;
 float luminance=dot(sample_color,vec3(.21,.72,.07));
 // Actual 1K scan 5th/50th/95th-percentile sRGB luma is 48/66/79.
 // Use its range, not a clamp that makes the entire Compatibility sidewalk one color.
 float gray=OUTPUT_IS_SRGB?luminance:pow(max(luminance,0.0),1.0/2.2);
 float grit=smoothstep(.17,.34,gray);
 float local=abs(mod(UV.y+1.075,2.15)-1.075);
 float footprint=max(fwidth(UV.y),0.003);
 float score=clamp((0.011+0.5*footprint-local)/footprint,0.0,1.0)*min(1.0,0.022/footprint);
 // Let drainage, staining and foot traffic vary the pour on a scale
 // independent of the repeating scan. Same fields across separate triangles.
 float mellow=finish_field(world_xz*0.29+vec2(7.5,21.0));
 float damp=smoothstep(0.54,0.83,finish_field(finish_rotate(world_xz)*0.11+vec2(8.2,15.9)));
 float dark_edge=curb?0.76:1.0;
 vec3 aged=mix(poured_dark.rgb,poured_light.rgb,grit);
 aged*=mix(vec3(0.85,0.87,0.91),vec3(1.06,1.045,1.01),mellow);
 aged*=1.0-0.11*damp;
 ALBEDO=aged*dark_edge*(1.0-0.30*score);
 EMISSION=roc_pavement_emit(pavement_world,CAMERA_POSITION_WORLD,ALBEDO,OUTPUT_IS_SRGB);
 ROUGHNESS=mix(.97,.87,grit)-0.04*damp;
 SPECULAR=.21;
}
