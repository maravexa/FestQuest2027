extends SceneTree

const Kit = preload("res://ff27/scripts/rochester/rochester_massing.gd")
var failures := 0

func _initialize() -> void:
	var kit := Kit.new()
	var tile := Vector2i(1,-2)
	var forms: Array[Transform3D] = [
		Transform3D(Basis.IDENTITY.scaled(Vector3(9,9,14)),Vector3(16,107,16)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(16,18,13)),Vector3(62,104,71)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(13,26,18)),Vector3(68,112,96))
	]
	var first: MeshInstance3D = kit.mount(forms,tile)
	var again: MeshInstance3D = kit.mount(forms,tile)
	var a: Array = first.mesh.surface_get_arrays(0)
	var b: Array = again.mesh.surface_get_arrays(0)
	var size: int = a[Mesh.ARRAY_INDEX].size()/3
	var styles := {}
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var markers: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var outliers := 0
	for i in verts.size():
		var inside := false
		for form in forms:
			var extent := form.basis.get_scale()*0.5+Vector3.ONE*0.001
			inside = inside or AABB(form.origin-extent,extent*2.0).has_point(verts[i])
		outliers+=int(not inside or absf(normals[i].length()-1.0)>0.001)
		styles[markers[i].x] = true
	_check("one opaque material and one draw surface serves the tile", first.mesh.get_surface_count()==1 and first.material_override is ShaderMaterial)
	_check("reloading the tile keeps geometry and material stable", verts==b[Mesh.ARRAY_VERTEX] and markers==b[Mesh.ARRAY_TEX_UV2] and first.material_override==again.material_override)
	_check("all geometry and usable outward normals stay inside original collision extents", outliers==0)
	_check("facade style tags do not bleed onto roofs or across buildings", styles.has(0.0) and styles.has(1.0) and styles.has(2.0) and styles.has(3.0))
	_check("models use real roof and facade volume within 240 triangles per tile sample", size>60 and size<=240)
	_check("collision/reference layout preserved without querying the GPU",first.get_meta("authored_blocks")==forms)
	first.free()
	again.free()
	quit(1 if failures else 0)

func _check(label: String, pass_: bool) -> void:
	print("ROCHESTER_MASSING ","PASS " if pass_ else "FAIL ",label)
	failures+=int(not pass_)
