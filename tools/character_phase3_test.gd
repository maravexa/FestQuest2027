## character_phase3_test.gd — headless unit tests for the Phase 3 head/face split + portrait pipeline.
##
## Covers: the frozen face_v1 / neck_seam_v1 version contracts, MorphRegistry namespace helpers, the
## per-mesh morph ROUTING in HumanoidBodyShape (face.* → head, body.* → body), and the NeckSeam ring
## comparator + rig-derived seam plane. The portrait viewport itself needs a render target; these are the
## scene-light parts a headless run can verify. Run:
##   godot --headless -s res://tools/character_phase3_test.gd
## Exit 0 = all pass, 1 = a failure. Output routes through DebugLog ([CHARSTD]).
extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	DebugLog.character("[CHARSTD] ───────── Character Phase 3 tests ─────────")
	_test_versions()
	_test_namespaces()
	_test_seam_rings_match()
	_test_seam_y_from_rig()
	_test_morph_routing()
	DebugLog.character("[CHARSTD] ───────── RESULT: %s (%d failures) ─────────" % [
		("PASS" if _failures == 0 else "FAIL"), _failures])
	quit(0 if _failures == 0 else 1)


func _test_versions() -> void:
	var ok: bool = (
		CharacterStandard.is_current_face_version(CharacterStandard.FACE_VERSION)
		and CharacterStandard.is_current_neck_seam_version(CharacterStandard.NECK_SEAM_VERSION)
		and not CharacterStandard.is_current_face_version(&"face_v2")
	)
	_assert(ok, "CharacterStandard face_v1 / neck_seam_v1 version checks")


func _test_namespaces() -> void:
	var ok: bool = (
		MorphRegistry.namespace_of(&"body.weight") == "body"
		and MorphRegistry.namespace_of(&"face.nose_length") == "face"
		and MorphRegistry.namespace_of_blend_shape("nose_length") == "face"
		and MorphRegistry.namespace_of_blend_shape("weight") == "body"
		and MorphRegistry.namespace_of_blend_shape("not_a_shape") == ""
	)
	_assert(ok, "MorphRegistry namespace_of / namespace_of_blend_shape")


func _test_seam_rings_match() -> void:
	var a_pos := PackedVector3Array([Vector3(0, 1, 0), Vector3(0.1, 1, 0), Vector3(0.2, 1, 0)])
	var a_uv := PackedVector2Array([Vector2(0, 0.5), Vector2(0.1, 0.5), Vector2(0.2, 0.5)])
	# A matching ring (within tolerance) welds; a perturbed one does not.
	var b_pos := a_pos.duplicate()
	var match_ok: Dictionary = NeckSeam.rings_match(a_pos, b_pos, a_uv, a_uv)
	var c_pos := a_pos.duplicate()
	c_pos[1] = c_pos[1] + Vector3(0.05, 0, 0)  # 5cm off — well past POS_EPSILON
	var mismatch: Dictionary = NeckSeam.rings_match(a_pos, c_pos, a_uv, a_uv)
	_assert(bool(match_ok["ok"]) and not bool(mismatch["ok"]),
		"NeckSeam.rings_match accepts identical rings, rejects a displaced one")


func _test_seam_y_from_rig() -> void:
	var skel := Skeleton3D.new()
	skel.add_bone("Neck")
	skel.add_bone("Head")
	skel.set_bone_parent(1, 0)
	skel.set_bone_rest(0, Transform3D(Basis(), Vector3(0, 1.5, 0)))   # neck at 1.5m
	skel.set_bone_rest(1, Transform3D(Basis(), Vector3(0, 0.12, 0)))  # head 12cm above neck → global 1.62
	var y: float = NeckSeam.seam_y(skel)
	skel.free()
	_assert(_approx(y, 1.62), "NeckSeam.seam_y resolves the neck/head boundary from the rig")


func _test_morph_routing() -> void:
	var model_root := Node3D.new()
	var skel := Skeleton3D.new()
	skel.add_bone("Head")
	model_root.add_child(skel)
	var head_mesh := _mesh_node("Head", "face")
	var body_mesh := _mesh_node("Body", "body")
	model_root.add_child(head_mesh)
	model_root.add_child(body_mesh)
	root.add_child(model_root)

	# Drive both a face.* and a body.* channel to full.
	HumanoidBodyShape.attach(model_root, {"morphs": {&"face.nose_length": 1.0, &"body.weight": 1.0}})

	var ok: bool = (
		_approx(_bs(head_mesh, "nose_length"), 1.0)   # head got the face morph
		and _approx(_bs(head_mesh, "weight"), 0.0)    # … but NOT the body morph
		and _approx(_bs(body_mesh, "weight"), 1.0)    # body got the body morph
		and _approx(_bs(body_mesh, "nose_length"), 0.0)  # … but NOT the face morph
	)
	model_root.queue_free()
	_assert(ok, "HumanoidBodyShape routes face.* → head mesh, body.* → body mesh")


# ── Helpers ───────────────────────────────────────────────────────────────────────────────────────

## A MeshInstance3D with "nose_length" + "weight" blendshapes, tagged with morph namespace `ns`.
func _mesh_node(name: String, ns: String) -> MeshInstance3D:
	var verts := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var blend: Array = []
	blend.resize(Mesh.ARRAY_MAX)
	blend[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_blend_shape("nose_length")
	mesh.add_blend_shape("weight")
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [blend, blend])
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.set_meta(HumanoidBodyShape.MORPH_NS_META, ns)
	return mi


func _bs(mi: MeshInstance3D, shape: String) -> float:
	var idx: int = mi.find_blend_shape_by_name(shape)
	return mi.get_blend_shape_value(idx) if idx != -1 else -9.0


func _assert(cond: bool, label: String) -> void:
	if cond:
		DebugLog.character("[CHARSTD]   PASS  %s" % label)
	else:
		_failures += 1
		DebugLog.character("[CHARSTD]   FAIL  %s" % label)


func _approx(a: float, b: float) -> bool:
	return absf(a - b) < 0.0001
