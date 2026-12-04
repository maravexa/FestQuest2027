## Bounded landmark art and walkable bridge. River/still-water queries belong
## to the shared Genesee component. Coordinates are Rochester UTM18N offsets.
extends RefCounted

const SHALE_SHADER = preload("res://ff27/scripts/rochester/rochester_falls_shale.gdshader")
const SHALE_SCAN = "res://ff27/assets/rochester_surfaces/falls_shale_color.webp"
const SHALE_NORMAL = "res://ff27/assets/rochester_surfaces/falls_shale_normal.webp"
const MINERAL_SCAN = "res://ff27/assets/rochester_surfaces/falls_siltstone_color.webp"
const COMPAT_GRAIN = preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const ROCK_ROWS := 7
const WATER_ROWS := 9
const FALL_SHADER = preload("res://ff27/scripts/rochester/rochester_high_falls.gdshader")
const UPPER := 148.05
const LOWER := 119.35
const TILE_M := 256.0
# Shared Genesee/NHD profile places the wetted approach at this band.
# +/-6m fades at the irregular banks never create dry-land waterfalls.
const WET_WEST := -49.0
const WET_EAST := 36.0
# Smoothed lip of the cliff from the isolated 3DEP window, not surveyed sections.
const LIP := [
	Vector2(-234,-951),Vector2(-211,-915),Vector2(-180,-916),Vector2(-150,-914),
	Vector2(-118,-915),Vector2(-90,-926),Vector2(-63,-939),Vector2(-37,-908),
	Vector2(-10,-902),Vector2(16,-911),Vector2(38,-938),Vector2(58,-953),
]
const WEST := Vector2(-314.69,-960.37)
const EAST := Vector2(-107.32,-1171.89)
const WEST_Y := 147.82
const EAST_Y := 151.32
const HEAD_M := 17.0
const TAIL_M := 17.8
const HALF := 4.65
const SPANS := 6
const REPLACED_IDS := ["437629065","442396037","437628722","437628589"]
const STONE := Color(0.48,0.44,0.39)
const STEEL := Color(0.22,0.31,0.34)
const WALK := Color(0.56,0.50,0.43)
const SHEET := Color(0.44,0.67,0.70,0.84)
var _steel_material: StandardMaterial3D
var _rock_material: ShaderMaterial
var _shading_quality: int = -1
var _mist_material: StandardMaterial3D
var _gorge := PackedVector2Array([
	Vector2(-318,-955),Vector2(-234,-913),Vector2(-114,-888),Vector2(42,-891),
	Vector2(66,-974),Vector2(59,-1046),Vector2(17,-1120),Vector2(-117,-1169),
	Vector2(-234,-1225),Vector2(-322,-1226),Vector2(-339,-1113),
])
var _fall_material: ShaderMaterial


static func lip_z_at(x: float) -> float:
	for i in range(1,LIP.size()):
		var a:Vector2=LIP[i-1]
		var b:Vector2=LIP[i]
		if x<=b.x:
			return lerpf(a.y,b.y,clampf(inverse_lerp(a.x,b.x,x),0.0,1.0))
	return LIP[-1].y


func crest_z_at(x:float)->float:
	return lip_z_at(x)


func replaces_road(row:Array)->bool:
	return row.size()>9 and str(row[7])=="Platt Street" and str(row[9]) in REPLACED_IDS


func high_falls_pier(point:Vector2,extent:Vector2=Vector2.ZERO)->bool:
	if point.x<WEST.x-9.0-extent.x or point.x>EAST.x+9.0+extent.x or point.y<EAST.y-9.0-extent.y or point.y>WEST.y+9.0+extent.y:
		return false
	var p:=Geometry2D.get_closest_point_to_segment(point,WEST,EAST)
	return p.distance_squared_to(point)<pow(HALF+3.0+extent.length(),2.0)


func reserves(point:Vector2,extent:Vector2=Vector2.ZERO)->bool:
	var in_crest:=point.x+extent.x>-237.0 and point.x-extent.x<62.0 \
		and absf(point.y-lip_z_at(point.x))<12.0+extent.y
	if in_crest or high_falls_pier(point,extent):
		return true
	if point.x< -340.0-extent.x or point.x>67.0+extent.x or point.y< -1227.0-extent.y or point.y> -887.0+extent.y:
		return false
	for at:Vector2 in [point,point-extent,point+extent,point+Vector2(extent.x,-extent.y),point+Vector2(-extent.x,extent.y)]:
		if Geometry2D.is_point_in_polygon(at,_gorge):
			return true
	return false


static func bridge_at(t:float)->Vector3:
	var xz:=WEST.lerp(EAST,t)
	var d:=WEST.distance_to(EAST)*t
	var len:=WEST.distance_to(EAST)
	var y:=lerpf(149.4,152.85,clampf(inverse_lerp(HEAD_M,len-TAIL_M,d),0.0,1.0))
	if d<HEAD_M:
		y=lerpf(WEST_Y,149.4,d/HEAD_M)
	elif d>len-TAIL_M:
		y=lerpf(152.85,EAST_Y,(d-len+TAIL_M)/TAIL_M)
	return Vector3(xz.x,y,xz.y)


func mount_tile(parent:Node3D,tile:Vector2i,terrain_at:Callable)->void:
	if tile.y==-4 and tile.x in [-1,0]:
		_mount_falls(parent,tile,terrain_at)
	if tile in [Vector2i(-2,-4),Vector2i(-1,-4),Vector2i(-1,-5)]:
		_mount_bridge(parent,tile,terrain_at)


func _origin(tile:Vector2i)->Vector3:
	return Vector3(tile.x*TILE_M,0,tile.y*TILE_M)


func _emit_quad(tool:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3,tint:Color)->void:
	var outward:=-(b-a).cross(c-a).normalized()
	var verts: Array[Vector3]=[a,b,c,a,c,d]
	if outward.dot(n)<0:
		outward=-outward
		verts=[a,c,b,a,d,c]
	tool.set_normal(outward)
	tool.set_color(tint)
	for p in verts:
		tool.add_vertex(p)


func _box(tool:SurfaceTool,a:Vector3,b:Vector3,width:float,depth:float,tint:Color)->void:
	var u:=a.direction_to(b)
	var s:=u.cross(Vector3.UP).normalized()
	if s.length_squared()<0.1:
		s=Vector3.RIGHT
	var v:=s.cross(u).normalized()
	s*=width*0.5
	v*=depth*0.5
	_emit_quad(tool,a-s-v,b-s-v,b+s-v,a+s-v,-v,tint)
	_emit_quad(tool,a-s+v,a+s+v,b+s+v,b-s+v,v,tint)
	_emit_quad(tool,a-s-v,a-s+v,b-s+v,b-s-v,-s,tint)
	_emit_quad(tool,a+s-v,b+s-v,b+s+v,a+s+v,s,tint)
	_emit_quad(tool,a-s-v,a+s-v,a+s+v,a-s+v,-u,tint)
	_emit_quad(tool,b-s-v,b-s+v,b+s+v,b+s-v,u,tint)


func _surface(parent:Node3D,tool:SurfaceTool,name_text:String,mat:Material)->MeshInstance3D:
	tool.index()
	var view:=MeshInstance3D.new()
	view.name=name_text
	view.mesh=tool.commit()
	view.material_override=mat
	view.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(view)
	return view


func _landmark_mat()->StandardMaterial3D:
	if _steel_material==null:
		_steel_material=StandardMaterial3D.new()
		_steel_material.vertex_color_use_as_albedo=true
		_steel_material.roughness=0.86
	return _steel_material



func _mount_falls(parent:Node3D,tile:Vector2i,terrain_at:Callable)->void:
	var shift:=_origin(tile)
	var starts:float=-234.0 if tile.x==-1 else 0.0
	var ends:float=0.0 if tile.x==-1 else 58.0
	var cuts:=PackedFloat32Array([starts,ends])
	for boundary:float in [WET_WEST,WET_EAST]:
		if boundary>starts and boundary<ends:
			cuts.append(boundary)
	for q:Vector2 in LIP:
		if q.x>starts and q.x<ends:
			cuts.append(q.x)
	for x in range(ceili(starts)+3,floori(ends),3):
		if not cuts.has(float(x)):
			cuts.append(x)
	cuts.sort()
	var stone:=SurfaceTool.new()
	var water:=SurfaceTool.new()
	var sublayer:=SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	water.begin(Mesh.PRIMITIVE_TRIANGLES)
	sublayer.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rock_rows: Array[Dictionary]=[]
	for x:float in cuts:
		rock_rows.append(_rock_column(x,terrain_at))
	for i in range(cuts.size()-1):
		var x0:float=cuts[i]
		var x1:float=cuts[i+1]
		for j in ROCK_ROWS:
			_emit_rock(stone,rock_rows[i],rock_rows[i+1],j,shift)
		if maxf(_wet(x0),_wet(x1))<0.04:
			continue
		for j in WATER_ROWS:
			var t0:=float(j)/WATER_ROWS
			var t1:=float(j+1)/WATER_ROWS
			_emit_water(water,x0,x1,t0,t1,shift,0.11,1.0)
			_emit_water(sublayer,x0,x1,t0,t1,shift,0.0,0.17)
	var cliff:=_surface(parent,stone,"RochesterHighFallsBedrock",_cliff_material())
	cliff.set_meta("source","USGS_3DEP_Local_Game_Fit")
	if _fall_material==null:
		_fall_material=ShaderMaterial.new()
		_fall_material.shader=FALL_SHADER
	# The actual shared Vampirates/ChunkManager surface material continues
	# the body color; the animated, closely offset sheet adds flow streaks.
	var body:=_surface(parent,sublayer,"RochesterHighFallsWaterBody",WaterSurface.material())
	body.visibility_range_end=700.0
	var sheet:=_surface(parent,water,"RochesterHighFallsCurtain",_fall_material)
	sheet.visibility_range_end=700.0
	sheet.set_meta("water_span_m",Vector2(LOWER,UPPER))
	refresh_quality()
	_mount_mist(parent,tile,terrain_at,body)


func _cliff_material()->ShaderMaterial:
	if _rock_material==null:
		_rock_material=ShaderMaterial.new()
		_rock_material.shader=SHALE_SHADER
		var slate:=load(SHALE_SCAN) as Texture2D if ResourceLoader.exists(SHALE_SCAN) else COMPAT_GRAIN
		var mineral:=load(MINERAL_SCAN) as Texture2D if ResourceLoader.exists(MINERAL_SCAN) else COMPAT_GRAIN
		var normal:=load(SHALE_NORMAL) as Texture2D if ResourceLoader.exists(SHALE_NORMAL) else null
		_rock_material.set_shader_parameter("slate_scan",slate)
		_rock_material.set_shader_parameter("slate_normal",normal)
		_rock_material.set_shader_parameter("mineral_scan",mineral)
	return _rock_material


func refresh_quality()->void:
	var quality:=VideoSettings.water_quality()
	if quality==_shading_quality:
		return
	_shading_quality=quality
	if _fall_material!=null:
		_fall_material.set_shader_parameter("detail_tier",quality)
	if _rock_material!=null:
		_rock_material.set_shader_parameter("detail_tier",quality)


func _rock_limits(x:float,terrain_at:Callable)->Vector3:
	var z:=lip_z_at(x)
	var foot:=clampf(float(terrain_at.call(Vector2(x,z-12.0)))-0.75,LOWER-0.5,UPPER-5.0)
	var top:=minf(UPPER-0.12,float(terrain_at.call(Vector2(x,z+13.0)))+0.1)
	return Vector3(z,top,foot)


func _rock(x:float,t:float,limits:Vector3)->Vector3:
	var y:=lerpf(limits.y,limits.z,t)
	var drop:=clampf(inverse_lerp(UPPER,LOWER,y),0.0,1.0)
	var ripple:=(sin(x*0.48+t*16.0)*0.33+sin(x*0.17)*0.36)*sin(PI*drop)
	# Preserve the water/rock clearance using absolute water height, not
	# the local strip fraction on a short, disconnected dry-bank shelf.
	return Vector3(x,y,limits.x+1.17-5.25*drop*drop+ripple)


func _rock_column(x:float,terrain_at:Callable)->Dictionary:
	var p:=PackedVector3Array()
	var n:=PackedVector3Array()
	var center:=_rock_limits(x,terrain_at)
	var west:=_rock_limits(x-0.65,terrain_at)
	var east:=_rock_limits(x+0.65,terrain_at)
	for i in range(ROCK_ROWS+1):
		var t:=float(i)/ROCK_ROWS
		p.append(_rock(x,t,center))
		var across:=_rock(x+0.65,t,east)-_rock(x-0.65,t,west)
		var downward:=_rock(x,minf(1.0,t+0.025),center)-_rock(x,maxf(0.0,t-0.025),center)
		var normal:=across.cross(downward).normalized()
		if normal.z>0.0:
			normal=-normal
		n.append(normal)
	return {"positions":p,"normals":n}


func _emit_rock(tool:SurfaceTool,a:Dictionary,b:Dictionary,j:int,shift:Vector3)->void:
	var ap:PackedVector3Array=a.positions
	var bp:PackedVector3Array=b.positions
	var an:PackedVector3Array=a.normals
	var bn:PackedVector3Array=b.normals
	var points:=[ap[j],bp[j],bp[j+1],ap[j+1]]
	var normals:=[an[j],bn[j],bn[j+1],an[j+1]]
	for i:int in [0,2,1,0,3,2]:
		var p:Vector3=points[i]
		var n:Vector3=normals[i]
		var wet:=0.86*_wet(p.x)+0.46*(1.0-smoothstep(LOWER+0.6,LOWER+4.4,p.y))
		var tangent:Vector3=Vector3.RIGHT.slide(n).normalized()
		tool.set_normal(n)
		tool.set_tangent(Plane(tangent,1.0))
		tool.set_color(Color(0.49+0.12*sin(p.y*0.49+p.x*0.075),0.51,0.48,clampf(wet,0.0,1.0)))
		tool.add_vertex(p-shift)


static func _wet(x:float)->float:
	var channel:=smoothstep(WET_WEST,WET_WEST+6.0,x)*(1.0-smoothstep(WET_EAST-5.0,WET_EAST,x))
	var rock_windows:=0.05+0.18*pow(absf(sin(x*0.116)),4.0)
	return clampf(channel*(1.0-rock_windows),0.0,1.0)


static func _water_point(x:float,t:float,offset:float)->Vector3:
	var y:=lerpf(UPPER,LOWER-0.12,t)
	var meters:=0.054*sin(x*0.61+t*3.2)+0.13*sin(x*0.23-t*2.4)
	var z:=lip_z_at(x)-0.68*t-t*t*(7.25+0.28*sin(x*0.34))-offset+meters*sin(PI*t)
	return Vector3(x,y,z)


func _emit_water(tool:SurfaceTool,x0:float,x1:float,t0:float,t1:float,shift:Vector3,
		offset:float,opacity:float)->void:
	for st:Vector2 in [Vector2(x0,t0),Vector2(x1,t1),Vector2(x1,t0),
			Vector2(x0,t0),Vector2(x0,t1),Vector2(x1,t1)]:
		var p:=_water_point(st.x,st.y,offset)
		var tangent:=_water_point(st.x+0.10,st.y,offset)-_water_point(st.x-0.10,st.y,offset)
		var down:=_water_point(st.x,st.y+0.004,offset)-_water_point(st.x,st.y-0.004,offset)
		var tint:=SHEET
		tint.a=_wet(st.x)*opacity*(0.78+0.22*smoothstep(0.04,0.65,st.y))
		tool.set_normal(tangent.cross(down).normalized())
		tool.set_tangent(Plane(tangent.normalized(),1.0))
		tool.set_color(tint)
		tool.set_uv(Vector2(st.x,(UPPER-p.y)))
		tool.add_vertex(p-shift)


func _mount_mist(parent:Node3D,tile:Vector2i,terrain_at:Callable,body:MeshInstance3D)->void:
	var group:=Node3D.new()
	group.name="RochesterGeneseeVampiratesFoam"
	parent.add_child(group)
	body.visible=_shading_quality>0
	var emitters:Array[CPUParticles3D]=[]
	var shift:=_origin(tile)
	var spots:=PackedFloat32Array([-36.0,-11.0]) if tile.x==-1 else PackedFloat32Array([12.0,24.0])
	for x in spots:
		var z:=lip_z_at(x)-11.4
		var vapor:=OceanFoamSpray.make_surface_spray()
		if _mist_material==null:
			_mist_material=vapor.material_override.duplicate()
			_mist_material.albedo_color=Color(0.96,0.98,1.0,0.38)
		vapor.material_override=_mist_material
		vapor.name="VampiratesFoam_%d"%int(x)
		vapor.position=Vector3(x,maxf(LOWER+0.18,float(terrain_at.call(Vector2(x,z)))+0.22),z)-shift
		vapor.amount=38
		vapor.preprocess=1.2
		vapor.lifetime=2.35
		vapor.emission_box_extents=Vector3(7.5,0.22,2.8)
		vapor.direction=Vector3(0,0.98,-0.22).normalized()
		vapor.spread=52.0
		vapor.gravity=Vector3(0,-1.25,0)
		vapor.scale_amount_min=1.2
		vapor.scale_amount_max=3.8
		vapor.initial_velocity_min=2.3
		vapor.initial_velocity_max=5.5
		vapor.visibility_range_end=245.0
		vapor.visibility_range_end_margin=22.0
		emitters.append(vapor)
		group.add_child(vapor)
	var timer:=Timer.new()
	timer.wait_time=0.45
	timer.autostart=true
	group.add_child(timer)
	timer.timeout.connect(func() -> void:
		var who:Node3D=MapContext.instance.player if MapContext.instance else null
		refresh_quality()
		var quality:=VideoSettings.water_quality()
		body.visible=quality>0
		for i in emitters.size():
			var emitter:=emitters[i]
			emitter.emitting=who!=null and quality>i and emitter.global_position.distance_squared_to(who.global_position)<245.0*245.0)
	group.set_meta("maximum_particles",76)


static func _bridge_cell(p:Vector3)->Vector2i:
	return Vector2i(floori(p.x/TILE_M),floori(p.z/TILE_M))


static func _bridge_cuts()->PackedFloat64Array:
	var len:=WEST.distance_to(EAST)
	var cuts:=PackedFloat64Array([0.0,HEAD_M/len,1.0-TAIL_M/len,1.0,
		inverse_lerp(WEST.x,EAST.x,-256.0),inverse_lerp(WEST.y,EAST.y,-1024.0)])
	for i in range(1,61):
		var t:=float(i)/61.0
		var duplicates:=false
		for old:float in cuts:
			if absf(t-old)<0.0001:
				duplicates=true
				break
		if not duplicates:
			cuts.append(t)
	cuts.sort()
	return cuts


func _mount_bridge(parent:Node3D,tile:Vector2i,terrain_at:Callable)->void:
	var shift:=_origin(tile)
	var across_2:=Vector2(-(EAST-WEST).y,(EAST-WEST).x).normalized()
	var across:=Vector3(across_2.x,0.0,across_2.y)
	var shell:=SurfaceTool.new()
	var floor_tool:=SurfaceTool.new()
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	floor_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body:=StaticBody3D.new()
	body.name="RochesterPontDeRennesWalk"
	body.add_to_group("rochester_pont_de_rennes")
	var len:=WEST.distance_to(EAST)
	var cuts:=_bridge_cuts()
	var posted:=0
	var guard_stops:=PackedVector3Array()
	var last:=Vector3.ZERO
	for i in range(cuts.size()-1):
		var t0:float=cuts[i]
		var t1:float=cuts[i+1]
		if _bridge_cell(bridge_at((t0+t1)*0.5))!=tile:
			continue
		var a:=bridge_at(t0)-shift
		var b:=bridge_at(t1)-shift
		if posted==0 or absf(t0*len-HEAD_M)<0.001 or absf((1.0-t0)*len-TAIL_M)<0.001:
			guard_stops.append(a)
		last=b
		posted+=1
		var w:=across*HALF
		_emit_quad(floor_tool,a-w,b-w,b+w,a+w,Vector3.UP,WALK)
		_box(shell,a-Vector3.UP*0.24,b-Vector3.UP*0.24,HALF*2.0,0.46,STONE)
		for s:float in [-1.0,1.0]:
			var side:=across*s
			var a_edge:=a+side*(HALF-0.16)
			var b_edge:=b+side*(HALF-0.16)
			_box(shell,a_edge+Vector3.UP*1.26,b_edge+Vector3.UP*1.26,0.16,0.12,STEEL)
			_box(shell,a_edge+Vector3.UP*0.47,b_edge+Vector3.UP*0.47,0.075,0.055,STEEL)
			_box(shell,a_edge,a_edge+Vector3.UP*1.28,0.13,0.13,STEEL)
			if t0*len>=HEAD_M-0.0001 and t1*len<=len-TAIL_M+0.0001:
				var top_a:=a+side*(HALF-0.68)-Vector3.UP*0.6
				var top_b:=b+side*(HALF-0.68)-Vector3.UP*0.6
				var base_a:=top_a-Vector3.UP*4.5
				var base_b:=top_b-Vector3.UP*4.5
				_box(shell,top_a,top_b,0.26,0.29,STEEL)
				_box(shell,base_a,base_b,0.26,0.29,STEEL)
				_box(shell,top_a,base_b,0.15,0.18,STEEL)
				_box(shell,base_a,top_b,0.13,0.14,STEEL.darkened(0.12))
	if posted==0:
		body.free()
		return
	_bury_landing_join(shell,floor_tool,tile,terrain_at,across,shift)
	parent.add_child(body)
	var top:=_surface(parent,floor_tool,"RochesterPontDeRennesDeck",_landmark_mat())
	var floor_shape:=top.mesh.create_trimesh_shape()
	floor_shape.backface_collision=false
	var deck_shape:=CollisionShape3D.new()
	deck_shape.shape=floor_shape
	body.add_child(deck_shape)
	guard_stops.append(last)
	for s:float in [-1.0,1.0]:
		var at:=across*s*(HALF-0.14)+Vector3.UP*0.65
		for j in range(guard_stops.size()-1):
			_collision_box(body,guard_stops[j]+at,guard_stops[j+1]+at,0.18,1.30)
	for i in range(1,SPANS):
		var d:=lerpf(HEAD_M,len-TAIL_M,float(i)/SPANS)
		var p:=bridge_at(d/len)
		if _bridge_cell(p)!=tile:
			continue
		var ground:=float(terrain_at.call(Vector2(p.x,p.z)))
		var foot:=Vector3(p.x,ground-0.60,p.z)-shift
		var crown:=p-Vector3.UP*4.7-shift
		_box(shell,foot,crown,6.2,2.9,STONE)
		_collision_box(body,foot,crown,6.2,2.9)
	for t:float in [5.0/len,1.0-5.0/len]:
		var mouth:=bridge_at(t)
		if _bridge_cell(mouth)!=tile:
			continue
		for across_d:float in [-3.9,-2.4,-0.9,0.9,2.4,3.9]:
			var p:=mouth+across*across_d-shift
			_box(shell,p,p+Vector3.UP*0.94,0.18,0.18,STEEL)
			_collision_box(body,p,p+Vector3.UP*0.94,0.18,0.18)
	var truss:=_surface(parent,shell,"RochesterPontDeRennesTruss",_landmark_mat())
	truss.set_meta("span_count",SPANS)
	truss.set_meta("purpose","pedestrian")


func _bury_landing_join(shell:SurfaceTool,floor_tool:SurfaceTool,tile:Vector2i,
		terrain_at:Callable,across:Vector3,shift:Vector3)->void:
	var along:=WEST.direction_to(EAST)
	for bank in 2:
		var tie:=bridge_at(float(bank))
		if _bridge_cell(tie)!=tile:
			continue
		var direction:=along*(-1.0 if bank==0 else 1.0)
		var begin2:=Vector2(tie.x,tie.z)+direction*4.5
		# The old junction mouth may be lower than its nominal GIS port.
		# Begin the tapered slab below the DRAPED street/terrain so there
		# is an overlapping walkable slope rather than a vertical step.
		var y:=minf(tie.y-0.15,float(terrain_at.call(begin2))-0.22)
		var start:=Vector3(begin2.x,y,begin2.y)-shift
		var end:=tie-shift
		var entrance:=across*(HALF*0.72)
		var w:=across*HALF
		_emit_quad(floor_tool,start-entrance,end-w,end+w,start+entrance,Vector3.UP,WALK)
		var low:=Vector3.UP*0.28
		_emit_quad(shell,start-entrance-low,end-w-low,end-w,start-entrance,-across,STONE)
		_emit_quad(shell,start+entrance,end+w,end+w-low,start+entrance-low,across,STONE)


static func _collision_box(body:StaticBody3D,a:Vector3,b:Vector3,width:float,depth:float)->void:
	var tangent:=a.direction_to(b)
	var right:=tangent.cross(Vector3.UP).normalized()
	if right.length_squared()<0.1:
		right=Vector3.RIGHT
	var up:=right.cross(tangent).normalized()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(a.distance_to(b),depth,width)
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	collider.transform=Transform3D(Basis(tangent,up,right),(a+b)*0.5)
	body.add_child(collider)
