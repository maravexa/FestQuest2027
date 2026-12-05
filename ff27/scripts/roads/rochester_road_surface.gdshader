// U signed cross-section metres (+right in FT); V continuously measured along the corridor.
// UV2.x full cross-section half-width; UV2.y signed packed game marking profile (see surface kit).
shader_type spatial;
render_mode cull_back;
#include "res://ff27/scripts/roads/rochester_pavement_light.gdshaderinc"
#include "res://ff27/scripts/roads/rochester_finish_fields.gdshaderinc"
uniform sampler2D aggregate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 white_paint : source_color = vec4(0.81,0.80,0.77,1.0);
uniform vec4 yellow_paint : source_color = vec4(0.82,0.67,0.32,1.0);
uniform vec4 binder : source_color = vec4(0.145,0.151,0.157,1.0);
uniform vec4 worn_aggregate : source_color = vec4(0.315,0.322,0.327,1.0);
varying vec3 pavement_world;
void vertex(){ pavement_world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
// Difference of smooth edges, rather than an unbounded smoothstep: subpixel lines lose coverage.
float stripe(float d,float halfw,float foot) {
 return clamp((halfw+0.5*foot-abs(d))/foot,0.0,1.0)*min(1.0,2.0*halfw/foot);
}
void fragment() {
 vec2 world_xz=pavement_world.xz;
 float gray=dot(texture(aggregate,finish_rotate(world_xz)/2.3).rgb,vec3(0.2126,0.7152,0.0722));
 float macro=dot(texture(aggregate,world_xz/14.7+vec2(0.17,0.63)).rgb,vec3(0.2126,0.7152,0.0722));
 // Compatibility lights in display-space; Forward+/Mobile decode source_color.
 // Remap the measured scan around its midgray in either renderer, never crush it twice.
 float grain_luma=OUTPUT_IS_SRGB?gray:pow(max(gray,0.0),1.0/2.2);
 float macro_luma=OUTPUT_IS_SRGB?macro:pow(max(macro,0.0),1.0/2.2);
 // Stable broad oxidation changes the binder, not the driving surface.
 float oxidation=finish_field(world_xz*0.035+vec2(4.9,12.3));
 float exposed=.60*smoothstep(.39,.63,grain_luma)+.24*smoothstep(.40,.61,macro_luma)+.16*oxidation;
 vec3 base=mix(binder.rgb,worn_aggregate.rgb,exposed);
 base*=mix(vec3(0.88,0.92,0.95),vec3(1.10,1.06,1.02),oxidation);
 float u=UV.x*sign(UV2.y), station=UV.y;
 float footprint=clamp(fwidth(UV.x),0.008,12.0);
 float longitudinal=max(0.02,fwidth(station));
 int packed=int(round(abs(UV2.y)));
 bool low_volume=(packed&512)!=0;
 bool fork=(packed&1024)!=0;
 bool second_aux=(packed&2048)!=0;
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
 float repaired=0.0;
 float sealed=0.0;
 float meter_px=length(fwidth(world_xz));
 if(nf+nr>0){
   float lane_u=fract((u+span)/lane);
   float distance_to_track=min(abs(lane_u-0.25),abs(lane_u-0.75));
   float tire=1.0-smoothstep(0.005,0.165,distance_to_track);
   float apron=smoothstep(0.46,0.62,COLOR.r);
   road_wear=tire*apron*(1.0-smoothstep(span-0.5,span,abs(u)));
   base*=1.0-0.075*road_wear*(0.75+0.25*macro_luma);
   // Cut-in utility repairs run along the corridor. Shapes stay inside their
   // stable longitudinal cells, vanish into apron seams, and cost no extra maps,
   // decals, nodes, triangles or collision. Inset from outer shoulder and curb.
   vec2 slot=vec2((u+1.7)/3.4,(station+5.9)/17.2);
   vec2 key=floor(slot);
   float seed=finish_hash(key+vec2(41.7,27.9));
   float shape=finish_hash(key+vec2(52.1,11.4));
   vec2 loc=fract(slot)-vec2(0.50);
   loc.y+=0.19*(seed-0.5);
   loc.x+=loc.y*(shape-0.5)*0.29;
   vec2 size=vec2(0.20+0.16*shape,0.105+0.16*shape);
   float corner=0.04+0.085*shape;
   vec2 q=abs(loc)-size+vec2(corner);
   float sd=length(max(q,vec2(0.0)))+min(max(q.x,q.y),0.0)-corner;
   sd+=0.070*(grain_luma-0.50);
   float soft=max(0.017,meter_px*0.14);
   float patch_gate=step(0.79,seed)*apron*(1.0-smoothstep(span-0.46,span-0.12,abs(u)));
   patch_gate*=1.0-smoothstep(0.21,0.89,meter_px);
   repaired=(1.0-smoothstep(-soft,soft,sd))*patch_gate;
   sealed=max(0.0,1.0-abs(sd)/max(0.018,soft*1.3))*patch_gate;
   // Most fills fade toward the surrounding binder. Occasionally show
   // a fresher cut; no rubber-stamp black rectangles on every block.
   float age=shape*shape*shape;
   float contrast=mix(0.07,0.25,age)*(0.82+0.18*oxidation);
   base*=1.0-repaired*contrast*vec3(1.0,0.97,0.93);
   base*=1.0-sealed*mix(0.026,0.07,age);
 }
 float white=0.0, yellow=0.0;
 if((flags&1)!=0){
   white=stripe(u-span,0.075,footprint);
   if(fork){
     // Strong dotted auxiliary boundary, then two white lines and chevrons
     // when the painted gore opens. Both sit on the same drivable mesh.
     float gore=COLOR.g*32.0;
     float aux=COLOR.b*32.0;
     float transition=smoothstep(0.15,0.75,gore);
     float dot_phase=abs(mod(station+1.829,3.658)-1.829);
     float dot_line=mix(stripe(dot_phase,0.457,longitudinal),0.25,smoothstep(0.7,1.829,longitudinal));
     float long_phase=abs(mod(station+6.096,12.192)-6.096);
     float long_line=mix(stripe(long_phase,1.524,longitudinal),0.25,smoothstep(1.5,6.096,longitudinal));
     float aux_open=smoothstep(0.2,1.4,aux);
     float boundary=mix(1.0,mix(mix(long_line,dot_line,COLOR.a),1.0,transition),aux_open);
     white=stripe(u-span,mix(0.075,0.105,aux_open),footprint)*boundary;
     white=max(white,stripe(u-span-aux,0.075,footprint)*aux_open);
     white=max(white,stripe(u-span-gore,0.10,footprint)*transition);
     if(second_aux){
       // Signed gore boundary remains separate from a divider between two
       // auxiliary lanes. Stagger it by half a period from the first dotted line.
       float auxiliary_period=abs(mod(station,3.658)-1.829);
       float stagger=mix(stripe(auxiliary_period,0.457,longitudinal),0.25,smoothstep(0.7,1.829,longitudinal));
       white=max(white,stripe(u-span-0.5*(aux+gore),0.09,footprint)*
         mix(mix(long_line,stagger,COLOR.a),long_line,transition)*aux_open);
     }
     float across=u-span;
     float phase=abs(mod(station-abs(across-0.5*gore)+2.4,4.8)-2.4);
     float stay=smoothstep(0.2,0.48,across)*smoothstep(0.2,0.48,gore-across);
     white=max(white,stripe(phase,0.14,max(longitudinal,0.5*footprint))*stay*transition);
   }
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
 // Don't jitter stripe edges. Only pigment inside the analytic line breaks up.
 float micro_fade=1.0-smoothstep(0.026,0.13,meter_px);
 float abrasion=(1.0-smoothstep(0.42,0.57,grain_luma))*micro_fade;
 float wear=clamp(0.82+0.07*macro_luma-0.19*abrasion-0.13*repaired-0.10*sealed,0.48,0.88);
 ALBEDO=mix(mix(base,white_paint.rgb,white*wear),yellow_paint.rgb,yellow*wear);
 EMISSION=roc_pavement_emit(pavement_world,CAMERA_POSITION_WORLD,ALBEDO,OUTPUT_IS_SRGB);
 // Recover millimetre-scale light response from the filtered CC0 aggregate,
 // using view-space position derivatives (no tangent channel/textures needed).
 // Limit the slope at glancing angles where a small determinant is unstable.
 vec3 px=dFdx(VERTEX);
 vec3 py=dFdy(VERTEX);
 vec3 nx=cross(py,NORMAL);
 vec3 ny=cross(NORMAL,px);
 float area=dot(px,nx);
 float paint=max(white,yellow);
 float detail=1.0-smoothstep(0.07,0.23,meter_px);
 float bump=0.0013*detail*(1.0-0.65*paint);
 vec3 gradient=sign(area)*(dFdx(grain_luma)*nx+dFdy(grain_luma)*ny)*bump/max(abs(area),0.0000001);
 NORMAL=normalize(NORMAL-gradient/max(1.0,5.5*length(gradient)));
 ROUGHNESS=mix(0.91+0.045*(1.0-exposed)-0.040*road_wear-0.045*repaired,0.80,paint);
 SPECULAR=0.23;
}
