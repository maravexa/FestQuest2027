## Street-name blades. Never generate regulatory or limit signs from street
## class. Labels are rendered double-sided at fixed world size, not billboards.
extends RefCounted


static func make_post(blades: Array, lamp_mount: bool = false) -> Node3D:
	var root := Node3D.new()
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.62,0.66,0.67)
	steel.metallic = 0.58
	steel.roughness = 0.55
	if not lamp_mount:
		# Stop the round post below the lower blade. Its radius is greater than
		# the blade thickness; extending it through the metal occludes the letters.
		var bottom_y := minf(blades[0][1],blades[1][1])-0.16
		var top_y := maxf(blades[0][1],blades[1][1])-0.16
		_tube(root,0.053,0.057,bottom_y+0.24,(bottom_y-0.24)/2.0,steel)
		var gap := top_y-(bottom_y+0.32)
		if gap > 0.0:
			_tube(root,0.055,0.055,gap,bottom_y+0.32+gap/2.0,steel)
	var face := StandardMaterial3D.new()
	face.vertex_color_use_as_albedo = true
	face.vertex_color_is_srgb = true
	face.roughness = 0.42
	for item: Array in blades:
		var blade := Node3D.new()
		root.add_child(blade)
		blade.position.y = item[1]
		blade.rotation.y = item[2]
		var label := Label3D.new()
		label.text = str(item[0])
		label.font_size = 80
		label.pixel_size = 0.003
		label.outline_size = 0
		label.modulate = Color(0.99,1,0.96)
		label.shaded = true
		label.double_sided = false
		label.visibility_range_end = 85
		label.position.z = 0.028
		blade.add_child(label)
		var back := label.duplicate() as Label3D
		back.rotation.y = PI
		back.position.z = -label.position.z
		blade.add_child(back)
		var w := ThemeDB.fallback_font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.font_size).x*label.pixel_size+0.18
		# Offset both faces and their backing plate together; the mast
		# stays beside the lettering rather than occluding the center.
		if lamp_mount:
			var along := float(item[3]) if item.size()>3 else 1.0
			var off := along*(w*0.5+0.18)
			label.position.x = off
			back.position.x = off
			_bracket(blade,along,steel)
		var mesh := MeshInstance3D.new()
		mesh.mesh = _plate(w,0.32,face)
		mesh.position.x = label.position.x
		mesh.visibility_range_end = 200
		blade.add_child(mesh)
		if not lamp_mount:
			_tube(root,0.074,0.074,0.08,blade.position.y-0.168,steel)
		else:
			_tube(root,0.13,0.13,0.065,blade.position.y,steel)
	return root


static func _bracket(parent: Node3D, side: float, material: Material) -> void:
	var steel := BoxMesh.new()
	steel.size=Vector3(0.24,0.075,0.045)
	steel.material=material
	var p := MeshInstance3D.new()
	p.mesh=steel
	p.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position.x=side*0.15
	p.visibility_range_end=105.0
	parent.add_child(p)


static func _tube(parent: Node3D, top: float, bottom: float, length_m: float, y: float, mat: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = length_m
	mesh.radial_segments = 16
	mesh.rings = 1
	mesh.material = mat
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.position.y = y
	inst.visibility_range_end = 200
	parent.add_child(inst)


static func _plate(width: float, height: float, mat: Material) -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(mat)
	# Four rings per side: formed aluminum edge, green margin, reflective border,
	# green letter field. Contiguous strips avoid z-fighting even at grazing angles.
	for sign_face: float in [-1.0,1.0]:
		var rings := []
		for inset: float in [0.0,0.005,0.013,0.022]:
			var h := height/2-inset
			var w := width/2-inset
			var r := 0.052-inset
			var ring := PackedVector3Array()
			for corner in 4:
				var a := PI*0.5*corner
				var x := w-r if corner in [0,3] else -w+r
				var y := h-r if corner in [0,1] else -h+r
				for i in 5:
					var t := a+PI*0.5*i/4
					ring.append(Vector3(x+r*cos(t),y+r*sin(t),sign_face*(0.018 if inset == 0.0 else 0.023)))
			rings.append(ring)
		var green := Color(0.055,0.29,0.20)
		for j in 3:
			for i in rings[j].size():
				var k: int = (i+1)%rings[j].size()
				var color: Color = [Color(0.65,0.68,0.66),green,Color(0.90,0.94,0.88)][j]
				_tri(s,rings[j][i],rings[j][k],rings[j+1][i],sign_face,color)
				_tri(s,rings[j][k],rings[j+1][k],rings[j+1][i],sign_face,color)
		for i in rings[3].size():
			_tri(s,Vector3(0,0,sign_face*0.023),rings[3][i],rings[3][(i+1)%rings[3].size()],sign_face,green)
		# Folded edge between faces.
		if sign_face > 0:
			var silver := Color(0.53,0.57,0.57)
			for i in rings[0].size():
				var a: Vector3 = rings[0][i]
				var b: Vector3 = rings[0][(i+1)%rings[0].size()]
				var dz := Vector3(0,0,-0.036)
				var n := Vector3(b.y-a.y,a.x-b.x,0).normalized()
				for p: Vector3 in [a,b,b+dz,a,b+dz,a+dz]:
					s.set_normal(n); s.set_color(silver); s.add_vertex(p)
	s.index()
	return s.commit()


static func _tri(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, side: float, color: Color) -> void:
	for p: Vector3 in ([a,c,b] if side > 0 else [a,b,c]):
		s.set_normal(Vector3(0,0,side)); s.set_color(color); s.add_vertex(p)


## Posted-speed signage only. Caller must resolve mph to a pinned observed
## source fact and provide the sign's actual incoming road axis.
static func make_speed_post(mph:int,yaw:float)->Node3D:
	var pole:=Node3D.new()
	pole.rotation.y=yaw
	var aluminum:=StandardMaterial3D.new()
	aluminum.albedo_color=Color(0.54,0.57,0.56)
	aluminum.roughness=0.85
	_tube(pole,0.036,0.047,2.42,1.04,aluminum)
	_speed_panel(pole,Vector3(0.66,0.77,0.05),Vector3(0.0,2.25,0.045),Color(0.13,0.14,0.12))
	_speed_panel(pole,Vector3(0.61,0.72,0.024),Vector3(0.0,2.25,0.074),Color(0.91,0.90,0.86))
	for i in 2:
		var text:=Label3D.new()
		text.text="SPEED\nLIMIT" if i==0 else str(mph)
		text.font_size=52 if i==0 else 104
		text.pixel_size=0.0032
		text.line_spacing=-8.0
		text.outline_size=0
		text.shaded=true
		text.modulate=Color(0.07,0.08,0.06)
		text.position=Vector3(0.0,2.42 if i==0 else 2.08,0.095)
		text.visibility_range_end=95.0
		pole.add_child(text)
	return pole


static func _speed_panel(parent:Node3D,size_:Vector3,p:Vector3,color:Color)->void:
	var material:=StandardMaterial3D.new()
	material.albedo_color=color
	material.roughness=0.59
	var board:=BoxMesh.new()
	board.size=size_
	board.material=material
	var face:=MeshInstance3D.new()
	face.mesh=board
	face.position=p
	face.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(face)
