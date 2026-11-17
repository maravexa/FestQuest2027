shader_type sky;
// Arena's inexpensive, scene-clock sky. No TIME dependency, texture, light or extra viewport.
render_mode use_debanding;
uniform vec3 sky_top_color : source_color = vec3(0.3,0.5,0.9);
uniform vec3 sky_horizon_color : source_color = vec3(0.7,0.75,0.8);
uniform vec3 ground_color : source_color = vec3(0.2);
uniform vec3 sun_direction = vec3(0,1,0);
uniform vec3 sun_color : source_color = vec3(1,0.95,0.8);
uniform vec3 moon_direction = vec3(0,-1,0);
uniform float moon_brightness = 1.0;
uniform float star_intensity = 0.0;
uniform float cloud_amount = 0.5;
uniform float cloud_clock = 0.0;
uniform vec3 cloud_color : source_color = vec3(1);
uniform vec3 cloud_dark : source_color = vec3(0.5);
uniform float haze_strength = 0.0;
uniform vec3 haze_color : source_color = vec3(0.7);
uniform float black_sun : hint_range(0,1) = 0.0;
float hash(vec2 p) { p=fract(p*vec2(123.34,345.45)); p+=dot(p,p+34.345); return fract(p.x*p.y); }
float noise(vec2 p) {
 vec2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1)),f.x),f.y);
}
void sky() {
 vec3 dir=normalize(EYEDIR); float up=dir.y;
 float above=smoothstep(-0.02,0.04,up);
 vec3 col=mix(ground_color,mix(sky_horizon_color,sky_top_color,pow(max(up,0.0),0.4)),above);
 float sd=dot(dir,normalize(sun_direction));
 float disk=smoothstep(cos(0.035)-0.0003,cos(0.035)+0.0003,sd);
 float md=dot(dir,normalize(moon_direction));
 float moon=smoothstep(cos(0.033)-0.0003,cos(0.033)+0.0003,md);
 if (!AT_CUBEMAP_PASS && up>0.0) {
  if (star_intensity>0.001) {
   vec2 uv=dir.xz/(up+1.0)*100.0, cell=floor(uv);
   vec2 pos=vec2(hash(cell+5.1),hash(cell+9.3));
   float stars=step(0.965,hash(cell*1.7))*(1.0-smoothstep(0.015,0.09,distance(fract(uv),pos)));
   col+=vec3(stars*star_intensity);
  }
  if (cloud_amount>0.001 && up>0.03) {
   vec2 uv=dir.xz/max(up,0.12)*1.6+vec2(cloud_clock*0.006,cloud_clock*0.004);
   float n=noise(uv)*0.57+noise(uv*2.02)*0.29+noise(uv*4.08)*0.14;
   float cover=smoothstep(0.53,0.8,n)*smoothstep(0.03,0.25,up)*cloud_amount*1.6;
   // Keep the celestial disks readable through the thin clouds.
   cover*=1.0-max(disk,moon)*0.85;
   col=mix(col,mix(cloud_dark,cloud_color,smoothstep(0.5,0.85,n)),cover);
  }
 }
 col+=vec3(0.9,0.93,1.0)*moon_brightness*(moon+pow(max(md,0.0),350.0)*0.2);
 vec3 ordinary=col+sun_color*(disk*1.8+pow(max(sd,0.0),250.0)*0.4);
 // Authored pale sky + dark disk: artistic false infrared, not spectral simulation.
 vec3 pale=mix(vec3(0.70),vec3(0.88),1.0-max(up,0.0));
 vec3 experimental=mix(pale,col,0.16)+vec3(pow(max(sd,0.0),120.0)*0.14);
 experimental=mix(experimental,vec3(0.008),disk);
 col=mix(ordinary,experimental,black_sun);
 col=mix(col,haze_color,(1.0-smoothstep(-0.05,0.32,up))*haze_strength);
 COLOR=col;
}
