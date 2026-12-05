## On first Rochester entry, present initial tile material families on
## separate frames under the opaque veil. Renderers can compile on first draw;
## adding a cold tile's asphalt, ground, windows, foliage and marks together
## otherwise makes one large driver stall even with a budgeted CPU builder.
extends RefCounted

var _presented: Dictionary = {}


func collect(root: Node) -> Dictionary:
	var batches := {}
	_collect_meshes(root,batches)
	return batches


func _collect_meshes(parent: Node, batches: Dictionary) -> void:
	for child: Node in parent.get_children():
		if child is GeometryInstance3D and child.visible:
			var key := _visual_key(child)
			if not _presented.has(key):
				child.hide()
				var group: Array = batches.get_or_add(key,[])
				# Continue can replace equipped meshes before their draw batch.
				group.append(weakref(child))
		_collect_meshes(child,batches)


func present(batches: Dictionary,tree: SceneTree,root: Node) -> void:
	for key: String in batches:
		if not is_instance_valid(root) or not root.is_inside_tree():
			return
		for candidate: WeakRef in batches[key]:
			var mesh := candidate.get_ref() as GeometryInstance3D
			if mesh != null:
				mesh.show()
		_presented[key] = true
		# Advance after one ordinary frame. No render sync/barrier: a renderer
		# which supports background compilation can continue to do so.
		await tree.process_frame


func _visual_key(node: GeometryInstance3D) -> String:
	var mode := str(node.get_class())
	if node is GPUParticles3D:
		return mode + "/" + str(node.process_material.resource_path if node.process_material else "")
	if node.material_override != null:
		return mode + "/" + _mat_key(node.material_override)
	var mesh: Mesh
	if node is MeshInstance3D:
		mesh = node.mesh
	elif node is MultiMeshInstance3D and node.multimesh != null:
		mesh = node.multimesh.mesh
	var keys: PackedStringArray = []
	if mesh != null:
		for i in mesh.get_surface_count():
			var material := (node as MeshInstance3D).get_active_material(i) if node is MeshInstance3D else mesh.surface_get_material(i)
			var key := _mat_key(material)
			if not keys.has(key):
				keys.append(key)
	return mode + "/" + ",".join(keys)


func _mat_key(material: Material) -> String:
	if material is ShaderMaterial and material.shader != null:
		return str(material.shader.get_instance_id())
	if material is BaseMaterial3D:
		# Per-instance pigment isn't a shader variant. Keep separate the
		# material features that can change first-draw shader specialization.
		return "%d:%d:%d:%d:%d:%d:%d" % [
			material.shading_mode,material.transparency,material.cull_mode,
			int(material.vertex_color_use_as_albedo),int(material.normal_enabled),
			int(material.emission_enabled),int(material.albedo_texture!=null)]
	return "default"
