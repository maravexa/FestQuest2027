## Shared near/far metric fixture prototypes. The lens center is (0, height,
## -reach); +Z faces the back of the curb. All lobes have explicit smooth
## normals; hard edges intentionally have separate rings.
extends RefCounted

const CAST := Color(0.37,0.41,0.43)
const TRIM := Color(0.18,0.22,0.24)
const HARDWARE := Color(0.57,0.60,0.62)
const FOOT_RADIUS_M := 0.27
const FOOT := Color(0.53,0.51,0.47)
const BODY := Color(0.39,0.45,0.47)


static func prototype(height: float, reach: float, far: bool, lens_material: Material) -> Array[ArrayMesh]:
	var body := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.vertex_color_is_srgb = true
	metal.roughness = 0.62
	metal.metallic = 0.30
	body.set_material(metal)
	var sides := 8 if far else 20
	var ring := func(y: float, rx: float, rz: float) -> Vector3: return Vector3(y, rx, rz)
	# Foundation slab extends beneath the nominal walk (including crossfall).
	_lathe(body, Vector3.ZERO, [ring.call(-0.40,FOOT_RADIUS_M,FOOT_RADIUS_M),ring.call(0.12,FOOT_RADIUS_M,FOOT_RADIUS_M),ring.call(0.15,0.24,0.24)], sides, FOOT)
	_lathe(body, Vector3.ZERO, [ring.call(0.14,0.224,0.224),ring.call(0.195,0.224,0.224),ring.call(0.23,0.18,0.18),
		ring.call(0.35,0.155,0.155),ring.call(0.40,0.127,0.127),ring.call(height-0.98,0.078,0.078),
		ring.call(height-0.94,0.069,0.069),ring.call(height-0.93,0.0,0.0)],sides,CAST)
	# Gently swept continuous tapered arm: no visible 90° elbow or hanging cube.
	var path := PackedVector3Array()
	var n := 4 if far else 16
	for i in range(n+1):
		var t := float(i)/n
		path.append(Vector3(0,height-1.49+1.63*(1.0-pow(1.0-t,2.2)),-reach*t))
	_tube(body,path,0.084,0.048,6 if far else 12,CAST)
	if not far:
		for i in 4:
			var a := TAU*(0.125+float(i)/4)
			_lathe(body,Vector3(cos(a)*0.178,0,sin(a)*0.178),
				[Vector3(0.19,0.027,0.027),Vector3(0.223,0.027,0.027),Vector3(0.223,0,0)],6,HARDWARE)
		# Mast access cover, lip, bolted outreach collar.
		_lathe(body,Vector3(0,0,0.109),[Vector3(0.52,0.054,0.012),Vector3(0.76,0.054,0.012),Vector3(0.78,0,0)],12,TRIM)
		for y: float in [height-1.55,height-1.41]:
			_lathe(body,Vector3.ZERO,[Vector3(y,0.089,0.089),Vector3(y+0.036,0.089,0.089)],sides,HARDWARE)
	# Flattened cobrahead: crown, gasket lip and recessed optical bowl.
	var head := Vector3(0,height,-reach)
	_lathe(body,head,[Vector3(0.012,0.205,0.395),Vector3(0.061,0.253,0.472),
		Vector3(0.125,0.252,0.471),Vector3(0.178,0.207,0.415),Vector3(0.218,0.1,0.30),
		Vector3(0.23,0.0,0.0)],sides,BODY)
	_lathe(body,head,[Vector3(0.004,0.207,0.396),Vector3(0.026,0.232,0.438)],sides,TRIM)
	var optical := SurfaceTool.new()
	optical.begin(Mesh.PRIMITIVE_TRIANGLES)
	optical.set_material(lens_material)
	_lathe(optical,head,[Vector3(-0.048,0.0,0.0),Vector3(-0.045,0.13,0.24),
		Vector3(-0.020,0.185,0.35),Vector3(0.013,0.205,0.395)],sides,Color.WHITE)
	body.index()
	optical.index()
	return [body.commit(),optical.commit()]


static func _lathe(st: SurfaceTool, center: Vector3, levels: Array, count: int, color: Color) -> void:
	for j in range(1,levels.size()):
		var bot: Vector3 = levels[j-1]
		var top: Vector3 = levels[j]
		for i in count:
			var a := TAU*float(i)/count
			var b := TAU*float(i+1)/count
			var p := center+Vector3(cos(a)*bot.y,bot.x,sin(a)*bot.z)
			var q := center+Vector3(cos(b)*bot.y,bot.x,sin(b)*bot.z)
			var r := center+Vector3(cos(a)*top.y,top.x,sin(a)*top.z)
			var s := center+Vector3(cos(b)*top.y,top.x,sin(b)*top.z)
			var rx := maxf((bot.y+top.y)/2.0,0.001)
			var rz := maxf((bot.z+top.z)/2.0,0.001)
			var vertical := (bot.y-top.y)*rz*cos(a)*cos(a)+(bot.z-top.z)*rx*sin(a)*sin(a)
			var na := Vector3(cos(a)*rz*(top.x-bot.x),vertical,sin(a)*rx*(top.x-bot.x)).normalized()
			vertical = (bot.y-top.y)*rz*cos(b)*cos(b)+(bot.z-top.z)*rx*sin(b)*sin(b)
			var nb := Vector3(cos(b)*rz*(top.x-bot.x),vertical,sin(b)*rx*(top.x-bot.x)).normalized()
			if bot.y > 0.0:
				_vertex(st,p,na,color); _vertex(st,q,nb,color); _vertex(st,r,na,color)
			if top.y > 0.0:
				_vertex(st,q,nb,color); _vertex(st,s,nb,color); _vertex(st,r,na,color)


static func _tube(st: SurfaceTool, path: PackedVector3Array, r0: float, r1: float, sides: int, color: Color) -> void:
	var pts := PackedVector3Array()
	var normals := PackedVector3Array()
	for j in path.size():
		var tangent := (path[mini(j+1,path.size()-1)]-path[maxi(j-1,0)]).normalized()
		var up := Vector3.RIGHT.cross(tangent).normalized()
		for i in sides:
			var a := TAU*float(i)/sides
			var normal := Vector3.RIGHT*cos(a)+up*sin(a)
			normals.append(normal)
			pts.append(path[j]+normal*lerpf(r0,r1,float(j)/(path.size()-1)))
	for j in range(path.size()-1):
		for i in sides:
			var k := j*sides+i
			var l := j*sides+((i+1)%sides)
			for idx in [k,l,k+sides,l,l+sides,k+sides]:
				_vertex(st,pts[idx],normals[idx],color)


static func _vertex(st: SurfaceTool, p: Vector3, n: Vector3, c: Color) -> void:
	st.set_normal(n)
	st.set_color(c)
	st.add_vertex(p)
