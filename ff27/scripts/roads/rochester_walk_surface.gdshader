shader_type spatial;
render_mode cull_disabled;
uniform sampler2D scan : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform bool curb = false;
uniform vec4 poured_dark : source_color = vec4(0.44,0.435,0.41,1.0);
uniform vec4 poured_light : source_color = vec4(0.64,0.635,0.608,1.0);
void fragment() {
 // 2 m source scan, with no baked tile grid. Transverse slab cuts follow chain station.
 vec3 sample_color=texture(scan,UV*0.5).rgb;
 float luminance=dot(sample_color,vec3(.21,.72,.07));
 // Actual 1K scan 5th/50th/95th-percentile sRGB luma is 48/66/79.
 // Use its range, not a clamp that makes the entire Compatibility sidewalk one color.
 float gray=OUTPUT_IS_SRGB?luminance:pow(max(luminance,0.0),1.0/2.2);
 float grit=smoothstep(.17,.34,gray);
 float local=abs(mod(UV.y+1.075,2.15)-1.075);
 float footprint=max(fwidth(UV.y),0.003);
 float score=clamp((0.011+0.5*footprint-local)/footprint,0.0,1.0)*min(1.0,0.022/footprint);
 ALBEDO=mix(poured_dark.rgb,poured_light.rgb,grit)*(curb?0.77:1.0)*(1.0-0.35*score);
 ROUGHNESS=.94;
 SPECULAR=.21;
}
