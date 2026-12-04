// Deterministic meter-space patterns. No TIME, UV seams or per-pixel RNG.
float finish_hash(vec2 cell) {
 vec3 p=fract(cell.xyx*vec3(0.1031,0.1030,0.0973));
 p+=dot(p,p.yxz+33.33);
 return fract((p.x+p.y)*p.z);
}

float finish_field(vec2 p) {
 vec2 k=floor(p);
 vec2 f=fract(p);
 f=f*f*(3.0-2.0*f);
 return mix(mix(finish_hash(k),finish_hash(k+vec2(1.0,0.0)),f.x),
  mix(finish_hash(k+vec2(0.0,1.0)),finish_hash(k+vec2(1.0,1.0)),f.x),f.y);
}

vec2 finish_rotate(vec2 p) {
 return vec2(dot(p,vec2(0.83,0.5578)),dot(p,vec2(-0.5578,0.83)));
}
