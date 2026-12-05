## Godot packaging stage for the offline Blender mesh bake.
## godot --headless --script tools/pack_rochester_traffic_lods.gd -- INPUT.json OUTPUT.scn
extends SceneTree

const Lamps = preload("res://ff27/scripts/rochester/rochester_traffic_lamps.gdshader")


func _initialize()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=2:
		quit(2)
		return
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not raw is Dictionary or raw.size()!=8:
		quit(2)
		return
	var root:=Node3D.new()
	root.name="SpectralTrafficGeometry"
	for label:String in raw:
		var data:Dictionary=raw[label]
		var point:=PackedVector3Array()
		var normal:=PackedVector3Array()
		var colors:=PackedColorArray()
		for i:int in range(0,data.vertices.size(),3):
			point.append(Vector3(data.vertices[i],data.vertices[i+1],data.vertices[i+2]))
			normal.append(Vector3(data.normals[i],data.normals[i+1],data.normals[i+2]))
			colors.append(Color(data.colors[i],data.colors[i+1],data.colors[i+2]))
		var arrays:=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=point
		arrays[Mesh.ARRAY_NORMAL]=normal
		arrays[Mesh.ARRAY_COLOR]=colors
		arrays[Mesh.ARRAY_INDEX]=PackedInt32Array(data.indices)
		var mesh:=ArrayMesh.new()
		mesh.resource_name=label
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(0,_material(label))
		var item:=MeshInstance3D.new()
		item.name=label
		item.mesh=mesh
		root.add_child(item)
		item.owner=root
	var pack:=PackedScene.new()
	var status:=pack.pack(root)
	if status==OK:
		status=ResourceSaver.save(pack,args[1],ResourceSaver.FLAG_COMPRESS)
	root.free()
	print("Spectral traffic pose asset status: ",status)
	quit(0 if status==OK else 1)


func _material(label:String)->Material:
	if label.ends_with("Lamps"):
		var emissive:=ShaderMaterial.new()
		emissive.shader=Lamps
		return emissive
	var standard:=StandardMaterial3D.new()
	standard.vertex_color_use_as_albedo=true
	if label.ends_with("Paint"):
		standard.metallic=0.32
		standard.roughness=0.32
		standard.clearcoat_enabled=true
		standard.clearcoat=0.42
	elif label.ends_with("Glazing"):
		standard.albedo_color=Color(0.34,0.48,0.59,0.29)
		standard.vertex_color_use_as_albedo=false
		standard.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		standard.roughness=0.19
		standard.cull_mode=BaseMaterial3D.CULL_DISABLED
	else:
		standard.roughness=0.72
	return standard
