// U signed cross-section metres (+right in FT); V continuously measured along the corridor.
// UV2.x full cross-section half-width; UV2.y signed packed game marking profile (see surface kit).
shader_type spatial;
render_mode cull_back;
uniform sampler2D aggregate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 white_paint : source_color = vec4(0.81,0.80,0.77,1.0);
uniform vec4 yellow_paint : source_color = vec4(0.82,0.67,0.32,1.0);
uniform vec4 binder : source_color = vec4(0.145,0.151,0.157,1.0);
uniform vec4 worn_aggregate : source_color = vec4(0.315,0.322,0.327,1.0);
varying vec2 world_xz;
void vertex(){ world_xz=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz; }
// Difference of smooth edges, rather than an unbounded smoothstep: subpixel lines lose coverage.
float stripe(float d,float halfw,float foot) {
 return clamp((halfw+0.5*foot-abs(d))/foot,0.0,1.0)*min(1.0,2.0*halfw/foot);
}
void fragment() {
 float gray=dot(texture(aggregate,world_xz/2.3).rgb,vec3(0.2126,0.7152,0.0722));
 float macro=dot(texture(aggregate,world_xz/18.73+vec2(0.17,0.63)).rgb,vec3(0.2126,0.7152,0.0722));
 // Compatibility lights in display-space; Forward+/Mobile decode source_color.
 // Remap the measured scan around its midgray in either renderer, never crush it twice.
 float grain_luma=OUTPUT_IS_SRGB?gray:pow(max(gray,0.0),1.0/2.2);
 float macro_luma=OUTPUT_IS_SRGB?macro:pow(max(macro,0.0),1.0/2.2);
 float exposed=.70*smoothstep(.39,.62,grain_luma)+.30*smoothstep(.43,.57,macro_luma);
 vec3 base=mix(binder.rgb,worn_aggregate.rgb,exposed);
 float u=UV.x*sign(UV2.y), station=UV.y;
 float footprint=clamp(fwidth(UV.x),0.008,12.0);
 float longitudinal=max(0.02,fwidth(station));
 int packed=int(round(abs(UV2.y)));
 bool low_volume=(packed&512)!=0;
 packed=packed&511;
 int flags=packed%8;
 int nf=(packed/8)%8, nr=packed/64;
 float width=UV2.x, shoulder=min(width*0.16,(nr==0 && nf>=2)?0.68:0.32);
 float span=max(0.2,width-shoulder);
 float lane=2.0*span/max(1.0,float(nf+nr));
 float division=-span+float(nr)*lane;
 // A local wheel frame ceases to exist at a junction mouth. Blend it away
 // before the asphalt switches to the shared intersection polygon; otherwise
 // every port exposes a black rectangular border even on a welded deck.
 float road_wear=0.0;
 if(nf+nr>0){
   float lane_u=fract((u+span)/lane);
   float distance_to_track=min(abs(lane_u-0.25),abs(lane_u-0.75));
   float tire=1.0-smoothstep(0.005,0.165,distance_to_track);
   float apron=smoothstep(0.46,0.62,COLOR.r);
   road_wear=tire*apron*(1.0-smoothstep(span-0.5,span,abs(u)));
   base*=1.0-0.055*road_wear*(0.75+0.25*macro_luma);
 }
 float white=0.0, yellow=0.0;
 if((flags&1)!=0){
   white=stripe(u-span,0.075,footprint);
   if(nr==0){yellow=stripe(u+span,0.075,footprint);}
   else {white=max(white,stripe(u+span,0.075,footprint));}
 }
 if((flags&2)!=0 && nr>0 && nf>0){
   float halfwidth=low_volume?0.0508:0.060;
   float offset=low_volume?0.095:0.105;
   yellow=max(yellow,max(stripe(u-division-offset,halfwidth,footprint),stripe(u-division+offset,halfwidth,footprint)));
   if(low_volume){yellow*=0.69;}
 }
 if((flags&4)!=0 && nf+nr>1){
   float index=round((u+span)/lane);
   if(index>=1.0 && index<float(nf+nr) && (nr==0 || abs(index-float(nr))>0.25)){
     float d=abs(mod(station+6.096,12.192)-6.096);
     float dash=mix(stripe(d,1.524,longitudinal),0.25,smoothstep(1.5,6.096,longitudinal));
     white=max(white,dash*stripe(u-(-span+index*lane),0.075,footprint));
   }
 }
 // Crown sections supply a per-approach exclusion at real crossing mouths and
 // the West Main zebras. Never stretch ink across the shared junction patch.
 float ink_clearance=smoothstep(3.65,3.75,COLOR.r*8.0);
 white*=ink_clearance;
 yellow*=ink_clearance;
 float wear=clamp(0.66+0.26*grain_luma,0.66,0.85);
 ALBEDO=mix(mix(base,white_paint.rgb,white*wear),yellow_paint.rgb,yellow*wear);
 // Recover millimetre-scale light response from the filtered CC0 aggregate,
 // using view-space position derivatives (no tangent channel/textures needed).
 // Limit the slope at glancing angles where a small determinant is unstable.
 vec3 px=dFdx(VERTEX);
 vec3 py=dFdy(VERTEX);
 vec3 nx=cross(py,NORMAL);
 vec3 ny=cross(NORMAL,px);
 float area=dot(px,nx);
 float paint=max(white,yellow);
 float detail=1.0-smoothstep(0.07,0.23,length(fwidth(world_xz)));
 float bump=0.0013*detail*(1.0-0.65*paint);
 vec3 gradient=sign(area)*(dFdx(grain_luma)*nx+dFdy(grain_luma)*ny)*bump/max(abs(area),0.0000001);
 NORMAL=normalize(NORMAL-gradient/max(1.0,5.5*length(gradient)));
 ROUGHNESS=mix(0.91+0.045*(1.0-exposed)-0.040*road_wear,0.80,paint);
 SPECULAR=0.23;
}
