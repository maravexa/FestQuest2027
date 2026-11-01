extends Node2D
## Bounded native geometry: a core with orbiting motes, or a core-free branched bolt.
var style := 1
var length := 100.0
var radius := 1.0
var color := Color.WHITE
var duration := 0.5
var travel_duration := 0.25
var age := 0.0
var count := 24
var _bolt := PackedVector2Array()
var _branches: Array[PackedVector2Array] = []
var _tick := -1
var centered := false
var parameters := {}
var persistent := false
var _reserved := 0
static var active_motes := 0
const GLOBAL_MOTE_CAP := 1024
func _exit_tree() -> void:
 active_motes=maxi(0,active_motes-_reserved)
 _reserved=0
func orbit_point(index: int, at_age: float) -> Vector2:
 var paired := int(parameters.get("beam_orbit_pattern",0))==1
 var t:=float(floori(index/2.0))/maxf(1.0,ceilf(count/2.0)-1.0) if paired else float(index)/maxf(1.0,count-1.0)
 var direction: float=1.0 if int(parameters.get("beam_flow",0))==1 else -1.0 if int(parameters.get("beam_flow",0))==2 else 0.0
 if direction!=0.0:t=fposmod(t+direction*at_age*float(parameters.get("beam_flow_velocity",60.0))/length,1.0)
 var angle:=at_age*(18.0 if style==2 else 10.0)+index*2.39996
 if int(parameters.get("beam_orbit_pattern",0))==1:angle=t*TAU*4.0+at_age*4.0+PI*(index%2)
 return Vector2(t*length,sin(angle)*(5.0 if style==2 else 7.0)*radius)

static var _flame_mesh: ArrayMesh
var _flames: MultiMesh

func configure(path_style: int, distance: float, scale_factor: float, tint: Color, seconds: float, tier: int, options: Dictionary = {}) -> void:
 parameters=preload("res://shared/vfx/beam_parameters.gd").read(options)
 style=path_style;length=maxf(1.0,distance);radius=maxf(0.25,scale_factor);color=tint;duration=maxf(0.08,seconds)
 count=clampi(int(length / (8.0 if style==2 else 14.0)),8,64 if tier>=3 else 32 if tier>=2 else 16)
 if style==5:count=32 if tier>=3 else 16 if tier>=2 else 8
 active_motes=maxi(0,active_motes-_reserved)
 var cap:=96 if tier>=3 else 48 if tier>=2 else 24
 count=mini(clampi(roundi(count*float(parameters.beam_density)),1,cap),maxi(0,GLOBAL_MOTE_CAP-active_motes))
 _reserved=count;active_motes+=count
 if style==4:_refresh_bolt(0)
 if style==2:_prepare_flames()
 queue_redraw()

func restart() -> void:
 age=0.0;visible=true;set_process(true)
 if style==4:_refresh_bolt(0)

func _process(delta: float) -> void:
 age+=delta
 if age>=duration and not persistent:visible=false;set_process(false);return
 var tick:=int(age*24.0)
 if style==4 and tick!=_tick:_refresh_bolt(tick)
 queue_redraw()

func _refresh_bolt(tick: int) -> void:
 _tick=tick;_bolt.clear();_branches.clear()
 var segments:=clampi(int(length/18.0),6,28)
 for i in segments+1:
  var t:=float(i)/segments
  var jitter:=sin(float(i*73+tick*31))*minf(length*0.055,14.0*radius)*sin(PI*t)
  _bolt.append(Vector2(t*length,jitter))
 for i in 2:
  var index:=clampi(segments*(i+1)/3,1,segments-1)
  var start:=_bolt[index];var sign_value:float=-1.0 if i==0 else 1.0
  _branches.append(PackedVector2Array([start,start+Vector2(length*.065,sign_value*12.0*radius),start+Vector2(length*.12,sign_value*8.0*radius),start+Vector2(length*.17,sign_value*22.0*radius)]))

func _draw() -> void:
 if centered:draw_set_transform(Vector2(-length*.5,0))
 var alpha:=1.0 if persistent else clampf((duration-age)/maxf(.04,duration*.25),0.0,1.0)
 if style==5:
  if count==0:return
  var progress:=clampf(age/duration,0.0,1.0)
  var motes:=PackedVector2Array()
  for i in count:
   var angle:=i*2.39996
   var distance:=progress*(18.0+float((i*17)%31))*radius
   var at:=Vector2(cos(angle),sin(angle))*distance
   motes.append(at-Vector2(1.2,0)*radius);motes.append(at+Vector2(1.2,0)*radius)
  var size:float=2.0*(1.0-progress*.8)*radius
  draw_multiline(motes,Color(color,alpha*(1.0-progress)*.16),size*5.0,true)
  draw_multiline(motes,Color(color,alpha*(1.0-progress)),size*2.0,true)
  return
 if style==6:
  var tip:=length if persistent else length*clampf(age/maxf(.01,travel_duration),0.0,1.0)
  var tail:=maxf(0.0,tip-26.0*radius)
  draw_line(Vector2(tail,0),Vector2(tip,0),Color(color,alpha),2.5*radius,true)
  draw_polyline(PackedVector2Array([Vector2(tip-8*radius,-5*radius),Vector2(tip,0),Vector2(tip-8*radius,5*radius)]),Color(color,alpha),2.5*radius,true)
  return
 if style==4:
  _stroke(_bolt,alpha)
  for branch in _branches:_stroke(branch,alpha*.65)
  return
 var end:=Vector2(length,0)
 if bool(parameters.get("beam_core_visible",true)):
  draw_line(Vector2.ZERO,end,Color(color,alpha*.10),12.0*radius,true)
  draw_line(Vector2.ZERO,end,Color(color,alpha*.35),6.0*radius,true)
  draw_line(Vector2.ZERO,end,Color(color.lightened(.45),alpha),2.4*radius,true)
 var near:=PackedVector2Array()
 var far:=PackedVector2Array()
 for i in count:
  var t:=float(i)/maxf(1.0,count-1.0)
  var angle:=age*(18.0 if style==2 else 10.0)+i*2.39996
  var orbit:=sin(angle)*(5.0 if style==2 else 7.0)*radius
  var at:=orbit_point(i,age)
  var front:=.55+.45*cos(angle)
  if style==2:
   var h:float=(8.0+front*7.0)*radius
   var w:float=(3.5+front*1.7)*radius
   var lean:float=sin(angle*.7)*w
   _flames.set_instance_transform_2d(i,Transform2D(Vector2(w,0),Vector2(-lean,h),at))
   _flames.set_instance_color(i,Color(color.lightened(.15+front*.35),alpha*(.5+front*.45)))
   near.append(at-Vector2(1.2,0)*radius);near.append(at+Vector2(1.2,0)*radius)
  elif style==3:
   var a:=at-Vector2(4,0)*radius;var b:=at+Vector2(0,3)*radius
   var c:=at+Vector2(3,-2)*radius;var d:=at+Vector2(7,1)*radius
   near.append_array(PackedVector2Array([a,b,b,c,c,d]))
  elif cos(angle)>=0:
   near.append(at-Vector2(1.2,0)*radius);near.append(at+Vector2(1.2,0)*radius)
  else:
   far.append(at-Vector2(1.2,0)*radius);far.append(at+Vector2(1.2,0)*radius)
 if style==2 and not near.is_empty():
  draw_multiline(near,Color(color,alpha*.12),11.0*radius,true)
  draw_multimesh(_flames,null)
 elif style==3 and not near.is_empty():
  draw_multiline(near,Color(color,alpha*.15),3.2*radius,true)
  draw_multiline(near,Color(color.lightened(.4),alpha*.85),1.3*radius,true)
 else:
  if not far.is_empty():
   draw_multiline(far,Color(color,alpha*.08),6.0*radius,true)
   draw_multiline(far,Color(color,alpha*.45),3.0*radius,true)
  if not near.is_empty():
   draw_multiline(near,Color(color,alpha*.16),8.0*radius,true)
   draw_multiline(near,Color(color,alpha),4.4*radius,true)

func _prepare_flames() -> void:
 if _flame_mesh==null:
  var polygon:=PackedVector2Array([Vector2(-1,.2),Vector2(-.8,-.25),Vector2(-.3,-.65),Vector2(.2,-1),Vector2(.55,-.5),Vector2(1,-.12),Vector2(.7,.3)])
  var vertices:=PackedVector3Array()
  for point in polygon:vertices.append(Vector3(point.x,point.y,0))
  var arrays:Array=[];arrays.resize(Mesh.ARRAY_MAX)
  arrays[Mesh.ARRAY_VERTEX]=vertices;arrays[Mesh.ARRAY_INDEX]=Geometry2D.triangulate_polygon(polygon)
  _flame_mesh=ArrayMesh.new();_flame_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
 _flames=MultiMesh.new();_flames.transform_format=MultiMesh.TRANSFORM_2D
 _flames.use_colors=true;_flames.mesh=_flame_mesh;_flames.instance_count=count

func _stroke(points: PackedVector2Array, alpha: float) -> void:
 draw_polyline(points,Color(color,alpha*.12),9.0*radius,true)
 draw_polyline(points,Color(color,alpha*.5),4.0*radius,true)
 draw_polyline(points,Color(color.lightened(.5),alpha),1.6*radius,true)
