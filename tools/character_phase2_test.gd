## character_phase2_test.gd — headless unit tests for the Phase 2 auto-fit clothing pipeline.
##
## Covers the pure, scene-free logic: SkinnedMeshUtil.clip_by_region (region hiding + blendshape preservation
## + inward skin offset), OutfitItem slot/hide/layer metadata, and IClothingAutofit.baked_channels. The
## attach/animate parts need a live scene (the demo scene exercises those); these are the parts a headless run
## can verify. Run:
##   godot --headless -s res://tools/character_phase2_test.gd
## Exit 0 = all pass, 1 = a failure. Output routes through DebugLog ([CHARSTD]).
extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	DebugLog.character("[CHARSTD] ───────── Character Phase 2 tests ─────────")
	_test_clip_drops_hidden_keeps_boundary()
	_test_clip_preserves_blendshapes_with_offset()
	_test_clip_bails_without_region_data()
	_test_clip_bails_on_none_mask()
	_test_outfit_metadata()
	_test_baked_channels()
	DebugLog.character("[CHARSTD] ───────── RESULT: %s (%d failures) ─────────" % [
		("PASS" if _failures == 0 else "FAIL"), _failures])
	quit(0 if _failures == 0 else 1)


# ── Region clip ─────────────────────────────────────────────────────────────────────────────────────

## Builds a 6-vertex / 2-triangle mesh: tri A (verts 0,1,2) all TORSO; tri B (verts 3,4,5) = torso+arms+arms.
## A "weight" blendshape offsets every vertex +0.5 in Z. Region index in the R channel (idx/255).
func _make_region_mesh() -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0),
		Vector3(2, 0, 0), Vector3(3, 0, 0), Vector3(2, 1, 0),
	])
	var normals := PackedVector3Array()
	for i: int in range(6):
		normals.append(Vector3(0, 0, 1))
	var torso: float = float(BodyRegionMap.REGION_INDEX[&"torso"]) / 255.0
	var arms: float = float(BodyRegionMap.REGION_INDEX[&"arms"]) / 255.0
	var colors := PackedColorArray([
		Color(torso, 0, 0), Color(torso, 0, 0), Color(torso, 0, 0),
		Color(torso, 0, 0), Color(arms, 0, 0), Color(arms, 0, 0),
	])
	var idx := PackedInt32Array([0, 1, 2, 3, 4, 5])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx

	var blend_verts := PackedVector3Array()
	for v: Vector3 in verts:
		blend_verts.append(v + Vector3(0, 0, 0.5))
	var blend: Array = []
	blend.resize(Mesh.ARRAY_MAX)
	blend[Mesh.ARRAY_VERTEX] = blend_verts
	blend[Mesh.ARRAY_NORMAL] = normals

	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	mesh.add_blend_shape("weight")
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [blend])
	return mesh


func _test_clip_drops_hidden_keeps_boundary() -> void:
	var clipped: ArrayMesh = SkinnedMeshUtil.clip_by_region(_make_region_mesh(), BodyRegion.TORSO, 0.0)
	var ok: bool = clipped != null
	if ok:
		var arrays: Array = clipped.surface_get_arrays(0)
		var new_idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		# Tri A (all torso) dropped; tri B (boundary) kept → exactly 3 indices, the {3,4,5} triangle.
		ok = new_idx.size() == 3 and 3 in new_idx and 4 in new_idx and 5 in new_idx
	_assert(ok, "clip_by_region drops fully-hidden tris, keeps boundary tris")


func _test_clip_preserves_blendshapes_with_offset() -> void:
	var off: float = 0.01
	var clipped: ArrayMesh = SkinnedMeshUtil.clip_by_region(_make_region_mesh(), BodyRegion.TORSO, off)
	var ok: bool = clipped != null and clipped.get_blend_shape_count() == 1
	ok = ok and clipped.get_blend_shape_name(0) == &"weight"
	if ok:
		var base: PackedVector3Array = clipped.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var bshape: PackedVector3Array = clipped.surface_get_blend_shape_arrays(0)[0][Mesh.ARRAY_VERTEX]
		# Vertex 3 is TORSO (hidden) but kept (boundary) → pushed inward by off along -Z, in base AND shape.
		ok = ok and _approx(base[3].z, -off) and _approx(bshape[3].z, 0.5 - off)
		# Vertex 4 is ARMS (visible) → untouched; its shape delta (+0.5 Z) intact.
		ok = ok and _approx(base[4].z, 0.0) and _approx(bshape[4].z, 0.5)
	_assert(ok, "clip_by_region preserves blendshapes + applies inward offset to base & shape alike")


func _test_clip_bails_without_region_data() -> void:
	# A mesh with no ARRAY_COLOR → clip returns null (caller keeps the body whole).
	var verts := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_assert(SkinnedMeshUtil.clip_by_region(mesh, BodyRegion.TORSO, 0.0) == null,
		"clip_by_region bails (null) on a mesh without region colour")


func _test_clip_bails_on_none_mask() -> void:
	_assert(SkinnedMeshUtil.clip_by_region(_make_region_mesh(), BodyRegion.NONE, 0.0) == null,
		"clip_by_region is a no-op (null) for an empty hide mask")


# ── OutfitItem metadata ─────────────────────────────────────────────────────────────────────────────

func _test_outfit_metadata() -> void:
	var jacket := OutfitItem.new()
	jacket.occupied_slots = [&"body", &"arms"]
	jacket.hide_mask = BodyRegion.TORSO | BodyRegion.ARMS
	var shirt := OutfitItem.new()
	shirt.occupied_slots = [&"body"]
	var gloves := OutfitItem.new()
	gloves.occupied_slots = [&"hands"]
	var ok: bool = (
		jacket.conflicts_with(shirt)          # share the body slot
		and not jacket.conflicts_with(gloves) # disjoint
		and jacket.draw_layer() == maxi(SlotRegistry.layer_of(&"body"), SlotRegistry.layer_of(&"arms"))
		and (jacket.occupancy_mask() & shirt.occupancy_mask()) != 0
	)
	_assert(ok, "OutfitItem occupancy / conflict / draw_layer")


func _test_baked_channels() -> void:
	# A cloth mesh carrying a "weight" blendshape reports body.weight as a driven channel.
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var blend: Array = []
	blend.resize(Mesh.ARRAY_MAX)
	blend[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	var mesh := ArrayMesh.new()
	mesh.add_blend_shape("weight")
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [blend])
	var ch: Array[StringName] = IClothingAutofit.baked_channels(mesh)
	_assert(ch.has(&"body.weight") and ch.size() == 1, "IClothingAutofit.baked_channels maps blendshapes → channels")


# ── Harness ───────────────────────────────────────────────────────────────────────────────────────

func _assert(cond: bool, label: String) -> void:
	if cond:
		DebugLog.character("[CHARSTD]   PASS  %s" % label)
	else:
		_failures += 1
		DebugLog.character("[CHARSTD]   FAIL  %s" % label)


func _approx(a: float, b: float) -> bool:
	return absf(a - b) < 0.0001
