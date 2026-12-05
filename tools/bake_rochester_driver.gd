## Offline native-renderer tool. Snapshots the real Creator body's seated pose,
## combines skin/hair/clothes into one coloured surface and simplifies the index
## stream. Never bakes at runtime or stores anything in a player profile.
extends Node3D

const View = preload("res://ff27/scripts/rochester/rochester_character_view.gd")
const TARGET_TRIANGLES := 4600
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


func _ready() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var output := OS.get_environment("FQ_DRIVER_BAKE_OUTPUT")
	if not output.begins_with("/tmp/") or not output.ends_with(".res") or DisplayServer.get_name() == "headless":
		push_error("Use a native renderer and FQ_DRIVER_BAKE_OUTPUT=/tmp/...res.")
		get_tree().quit(2)
		return
	var model := View.new()
	add_child(model)
	if not model.build_from_creator(0) or not model.set_driver_pose():
		push_error("Creator view has no valid seat animation.")
		get_tree().quit(1)
		return
	var skel := model.find_children("*","Skeleton3D",true,false)[0] as Skeleton3D
	skel.force_update_all_bone_transforms()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var hips := skel.find_bone("pelvis")
	if hips < 0:
		push_error("The Creator skeleton is missing its pelvis reference.")
		get_tree().quit(1)
		return
	var pivot := skel.to_global(skel.get_bone_global_pose(hips).origin)
	for node: Node in model.find_children("*","MeshInstance3D",true,false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		_append_mesh(mesh,pivot)
	if _indices.is_empty():
		push_error("Empty seated mesh.")
		get_tree().quit(1)
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.87
	var import_mesh := ImporterMesh.new()
	import_mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},mat,"MakeHuman seated driver")
	import_mesh.generate_lods(25.0,60.0,[])
	var chosen := _indices
	var best_error := INF
	for i in import_mesh.get_surface_lod_count(0):
		var lod := import_mesh.get_surface_lod_indices(0,i)
		var triangles := lod.size()/3.0
		var delta := absf(TARGET_TRIANGLES-triangles)
		if triangles > 1400 and triangles <= TARGET_TRIANGLES*1.35 and delta < best_error:
			best_error=delta
			chosen=lod
	arrays[Mesh.ARRAY_INDEX] = chosen
	var resource := ArrayMesh.new()
	resource.resource_name = "Rochester seated driver • MakeHuman body_v1"
	resource.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	resource.surface_set_material(0,mat)
	resource.set_meta(&"creator_asset",&"makehuman")
	resource.set_meta(&"source_gait",&"sit")
	resource.set_meta(&"seat_anchor",&"pelvis")
	print("FQ_DRIVER vertices=",_vertices.size()," triangles=",chosen.size()/3.0,
		" raw=",_indices.size()/3.0," bounds=",resource.get_aabb())
	var saved := ResourceSaver.save(resource,output,ResourceSaver.FLAG_COMPRESS)
	get_tree().quit(0 if saved == OK else 1)


func _append_mesh(mi: MeshInstance3D, pivot: Vector3) -> void:
	var source := mi.mesh
	# Skeleton baking ignores morph targets. Flatten the look first and keep the
	# skeleton bind data on the resulting mesh for the second snapshot.
	if mi.get_blend_shape_count()>0:
		var mixed := mi.bake_mesh_from_current_blend_shape_mix()
		if mixed != null:
			mi.mesh=mixed
	var baked: Mesh = mi.bake_mesh_from_current_skeleton_pose() if mi.skin!=null else mi.mesh
	mi.mesh=source
	if baked==null:
		return
	var xf := mi.global_transform
	xf.origin -= pivot
	var nm := xf.basis.inverse().transposed()
	for surface in baked.get_surface_count():
		var arrays := baked.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if index.is_empty() or verts.is_empty() or normals.size()!=verts.size():
			continue
		var original_name: String = (source as ArrayMesh).surface_get_name(surface) if source is ArrayMesh else ""
		var color := _material_color(mi.name,original_name)
		var remap: Dictionary = {}
		for i in range(0,index.size()-2,3):
			var ix := Vector3i(index[i],index[i+1],index[i+2])
			var a := xf*verts[ix.x]
			var b := xf*verts[ix.y]
			var c := xf*verts[ix.z]
			# Drop geometry fully below the seat or forward under the dash.
			if maxf(a.y,maxf(b.y,c.y)) < -0.20 or maxf(a.z,maxf(b.z,c.z)) < -0.62:
				continue
			for j in range(3):
				var old := ix[j]
				if not remap.has(old):
					remap[old]=_vertices.size()
					_vertices.append(xf*verts[old])
					_normals.append((nm*normals[old]).normalized())
					_colors.append(color)
				_indices.append(remap[old])


func _material_color(node_name: StringName, surface_name: String) -> Color:
	if String(node_name).begins_with(HumanoidOutfit.OUTFIT_PREFIX):
		return Color("#475667") if String(node_name).contains("t_shirt") else Color("#333942")
	if String(node_name).begins_with(HumanoidCosmetics.COSMETIC_PREFIX):
		return Color("#30251c")
	if surface_name.to_lower().contains("eye"):
		return Color("#a39988")
	if surface_name.to_lower().contains("teeth"):
		return Color("#ded2bc")
	return Color("#b98363")
