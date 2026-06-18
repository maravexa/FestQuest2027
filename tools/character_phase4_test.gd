## character_phase4_test.gd — headless unit tests for the Phase 4 tattoo pipeline.
##
## Covers the pure, scene-light logic: TattooBaker stamping / blend modes / seam dilation / caching /
## per-profile resolution, TattooPainter UV raycast (occlusion) + symmetry mirror + undo, and the
## TattooDesign .tres round-trip baking pixel-identically. The skin shader compositing needs a render target;
## these are the parts a headless run can verify. Run:
##   godot --headless -s res://tools/character_phase4_test.gd
## Exit 0 = all pass. Output routes through DebugLog ([CHARSTD]).
extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	DebugLog.character("[CHARSTD] ───────── Character Phase 4 tests ─────────")
	_test_empty_bake_transparent()
	_test_dab_opaque_centre()
	_test_blend_erase()
	_test_seam_dilation()
	_test_bake_cache()
	_test_resolution_for_profile()
	_test_resolve_uv_and_occlusion()
	_test_symmetry_mirror()
	_test_undo()
	_test_tres_roundtrip_pixel_identical()
	DebugLog.character("[CHARSTD] ───────── RESULT: %s (%d failures) ─────────" % [
		("PASS" if _failures == 0 else "FAIL"), _failures])
	quit(0 if _failures == 0 else 1)


# ── TattooBaker ───────────────────────────────────────────────────────────────────────────────────

func _dab_design(uv: Vector2, size: float, color: Color, blend: int = TattooDesign.BlendMode.NORMAL, brush: StringName = TattooDesign.BRUSH_PEN) -> TattooDesign:
	var d := TattooDesign.new()
	d.add_stroke(brush, PackedVector2Array([uv]), size, color, 0, blend)
	return d


func _test_empty_bake_transparent() -> void:
	var img: Image = TattooBaker.bake(TattooDesign.new(), 32).get_image()
	_assert(img.get_pixel(16, 16).a == 0.0, "empty design bakes fully transparent")


func _test_dab_opaque_centre() -> void:
	var d := _dab_design(Vector2(0.5, 0.5), 0.15, Color(1, 0, 0, 1))
	var img: Image = TattooBaker.bake(d, 64).get_image()
	var centre: Color = img.get_pixel(32, 32)
	var corner: Color = img.get_pixel(0, 0)
	_assert(centre.a > 0.9 and centre.r > 0.9 and corner.a == 0.0,
		"a pen dab is opaque red at its centre, transparent far away")


func _test_blend_erase() -> void:
	# Paint black, then ERASE over the same spot → alpha drops there.
	var d := TattooDesign.new()
	d.add_stroke(TattooDesign.BRUSH_PEN, PackedVector2Array([Vector2(0.5, 0.5)]), 0.15, Color(0, 0, 0, 1), 0, TattooDesign.BlendMode.NORMAL)
	d.add_stroke(TattooDesign.BRUSH_PEN, PackedVector2Array([Vector2(0.5, 0.5)]), 0.15, Color(0, 0, 0, 1), 1, TattooDesign.BlendMode.ERASE)
	var img: Image = TattooBaker.bake(d, 64).get_image()
	_assert(img.get_pixel(32, 32).a < 0.1, "ERASE blend mode reduces alpha where it paints")


func _test_seam_dilation() -> void:
	# A dab whose footprint reaches radius r_px = 0.15*64 = 9.6; with a 1px dilation ring it bleeds to ~10.6.
	var d := _dab_design(Vector2(0.5, 0.5), 0.15, Color(0, 1, 0, 1))
	var img: Image = TattooBaker.bake(d, 64).get_image()
	# (42,32) is 10px right of centre — just OUTSIDE the footprint (9.6) but INSIDE the dilation ring.
	var bled: Color = img.get_pixel(42, 32)
	_assert(bled.a > 0.0, "seam dilation bleeds ink past the footprint edge (no seam gap)")


func _test_bake_cache() -> void:
	TattooBaker.clear_cache()
	var d := _dab_design(Vector2(0.5, 0.5), 0.1, Color.BLUE)
	var a: ImageTexture = TattooBaker.bake(d, 64)
	var b: ImageTexture = TattooBaker.bake(d, 64)
	_assert(a == b, "bake is cached by (design, resolution) — same texture instance returned")


func _test_resolution_for_profile() -> void:
	_assert(TattooBaker.resolution_for_profile(false) == TattooBaker.NATIVE_RESOLUTION
		and TattooBaker.resolution_for_profile(true) == TattooBaker.RETRO_RESOLUTION,
		"resolution_for_profile: native high, retro low")


# ── TattooPainter ─────────────────────────────────────────────────────────────────────────────────

## A quad (2 tris) on the z=`z` plane spanning [-1,1] in x/y, UVs mapping the corners to the unit square.
func _quad(z: float) -> MeshInstance3D:
	var verts := PackedVector3Array([
		Vector3(-1, -1, z), Vector3(1, -1, z), Vector3(1, 1, z), Vector3(-1, 1, z),
	])
	var uvs := PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	var idx := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	return mi


func _test_resolve_uv_and_occlusion() -> void:
	var model := Node3D.new()
	model.add_child(_quad(0.0))    # near quad
	model.add_child(_quad(-2.0))   # far quad (should be occluded)
	root.add_child(model)
	# Ray straight down -Z through the centre.
	var hit: Dictionary = TattooPainter.resolve_uv(model, Vector3(0, 0, 5), Vector3(0, 0, -1))
	var ok: bool = (
		bool(hit.get("hit", false))
		and _approx(hit["uv"].x, 0.5) and _approx(hit["uv"].y, 0.5)
		and _approx(hit["distance"], 5.0)  # hit the NEAR quad (z=0), not the far one (z=-2 → dist 7)
	)
	model.queue_free()
	_assert(ok, "resolve_uv returns the centre UV and the NEAREST hit (far side occluded)")


func _test_symmetry_mirror() -> void:
	var m: PackedVector2Array = TattooPainter._mirror(PackedVector2Array([Vector2(0.3, 0.4)]), TattooPainter.SymmetryAxis.AXIS_U)
	_assert(_approx(m[0].x, 0.7) and _approx(m[0].y, 0.4), "symmetry mirrors u → 1-u across the UV axis")


func _test_undo() -> void:
	var d := TattooDesign.new()
	var p := TattooPainter.new()
	p.begin_paint(d, Node3D.new())
	p.symmetry = TattooPainter.SymmetryAxis.OFF
	p._commit_stroke(PackedVector2Array([Vector2(0.5, 0.5)]))
	var after_one: int = d.strokes.size()
	p.symmetry = TattooPainter.SymmetryAxis.AXIS_U
	p._commit_stroke(PackedVector2Array([Vector2(0.4, 0.5)]))
	var after_sym: int = d.strokes.size()
	p.undo()  # removes the 2 symmetric strokes
	var after_undo: int = d.strokes.size()
	p.free()
	_assert(after_one == 1 and after_sym == 3 and after_undo == 1,
		"undo pops the last commit (1 stroke, or 2 with symmetry)")


# ── Round-trip ────────────────────────────────────────────────────────────────────────────────────

func _test_tres_roundtrip_pixel_identical() -> void:
	var d := TattooDesign.new()
	d.add_stroke(TattooDesign.BRUSH_MARKER, PackedVector2Array([Vector2(0.3, 0.3), Vector2(0.6, 0.7)]), 0.08, Color(0.2, 0.4, 0.9, 0.8), 0, TattooDesign.BlendMode.NORMAL)
	d.add_stroke(TattooDesign.BRUSH_PEN, PackedVector2Array([Vector2(0.5, 0.5)]), 0.05, Color(1, 1, 1, 1), 1, TattooDesign.BlendMode.NORMAL)
	var path: String = "user://tt_roundtrip_test.tres"
	ResourceSaver.save(d, path)
	var loaded: TattooDesign = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as TattooDesign
	TattooBaker.clear_cache()
	var a: PackedByteArray = TattooBaker.bake(d, 64).get_image().get_data()
	var b: PackedByteArray = TattooBaker.bake(loaded, 64).get_image().get_data()
	_assert(loaded != null and a == b, "TattooDesign saves to .tres and reloads pixel-identically")


# ── Harness ───────────────────────────────────────────────────────────────────────────────────────

func _assert(cond: bool, label: String) -> void:
	if cond:
		DebugLog.character("[CHARSTD]   PASS  %s" % label)
	else:
		_failures += 1
		DebugLog.character("[CHARSTD]   FAIL  %s" % label)


func _approx(a: float, b: float) -> bool:
	return absf(a - b) < 0.001
