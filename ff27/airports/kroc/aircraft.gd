extends Node3D

## Original regional-jet silhouette. Forward is -Z; ground is y = 0.
var gear := Node3D.new()


func build(accent: Color) -> void:
	var shell := Color("#e7ebed")
	var dark := Color("#233742")
	_ellipsoid(self,Vector3(0,2.8,0),Vector3(2.9,3.2,27.0),shell)
	_ellipsoid(self,Vector3(0,3.45,-9.4),Vector3(2.35,1.25,6.0),dark)
	for sign_x in [-1.0,1.0]:
		var s := float(sign_x)
		_fin([Vector3(0,2.6,-2),Vector3(12.2*s,2.7,4.7),Vector3(12.1*s,2.7,6.0),Vector3(0,2.6,3.3)],shell)
		_fin([Vector3(0,3.8,8),Vector3(4.8*s,4.1,11.4),Vector3(4.5*s,4.1,12.1),Vector3(0,3.8,10.6)],accent)
		_ellipsoid(self,Vector3(4.2*s,1.95,0.8),Vector3(1.45,1.5,3.75),accent)
		_ellipsoid(self,Vector3(4.2*s,1.95,-0.65),Vector3(1.19,1.2,0.7),dark)
		_ellipsoid(gear,Vector3(1.7*s,0.64,1.5),Vector3(0.56,1.18,1.18),dark)
	_fin([Vector3(0,3.6,6.8),Vector3(0,7.4,10.4),Vector3(0,7.4,11.8),Vector3(0,3.7,11.9)],accent)
	_ellipsoid(gear,Vector3(0,0.62,-8.5),Vector3(0.48,1.12,1.12),dark)
	add_child(gear)


func _ellipsoid(parent: Node3D, point: Vector3, size: Vector3, color: Color) -> void:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 12
	mesh.rings = 6
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = point
	part.scale = size
	part.material_override = _material(color)
	parent.add_child(part)


func _fin(vertices: PackedVector3Array, color: Color) -> void:
	var face := SurfaceTool.new()
	face.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in [0,1,2,0,2,3]:
		face.add_vertex(vertices[index])
	face.generate_normals()
	var part := MeshInstance3D.new()
	part.mesh = face.commit()
	part.material_override = _material(color)
	add_child(part)


func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat
