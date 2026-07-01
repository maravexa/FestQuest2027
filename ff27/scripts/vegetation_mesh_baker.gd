## VegetationMeshBaker — turns a VegetationSpecies stage GLB into a single Mesh for MultiMesh.mesh
## (Phase 2, inert). Nothing in the live pipeline calls this.
##
## A GLB dressed by ModelMeshBuilder.dress() can be one MeshInstance3D or several (nested, multi-
## surface). MultiMesh wants ONE mesh, so we either grab the single mesh directly (when its baked
## transform is identity) or merge every surface into one ArrayMesh via SurfaceTool, baking each
## node's transform into the vertices and keeping one output surface per source material.
##
## Sizing parity: we fit to `model_height` exactly as dress() does — ModelMeshBuilder.build_fitted()
## is reused so the dormant mesh matches the dressed look. `base_scale` is NOT baked in; it is applied
## per-instance by the pool (mirroring WorldBuilder._spawn_vegetation's inst.scale).
##
## Runtime extraction is fine; results are cached by (species_id, stage) in-memory. A disk bake plus
## the .tres/.remap export-manifest concern (see VEGETATION_SCHEMA_MAPPING.md §7) is a LATER
## optimisation — noted, not implemented.
class_name VegetationMeshBaker
extends RefCounted

## key "species_id|stage" -> Mesh (may be null; a null is cached too, so a bad GLB is not retried).
static var _cache: Dictionary = {}


## Single Mesh for (species, stage), fitted to model_height. stage < 0 → mature (last) stage.
## Returns null with a push_warning on any problem — never crashes.
static func bake(species: VegetationSpecies, stage: int = -1) -> Mesh:
	if species == null:
		push_warning("VegetationMeshBaker: null species")
		return null
	# Aquatic plants (reeds / cattails) carry no GLB — their mesh is the procedural blade fan from
	# AquaticMeshBuilder, sourced by kind (Phase 4d). Cached there; returned directly for MultiMesh.mesh.
	if species.aquatic_kind != &"":
		return AquaticMeshBuilder.mesh_for(species.aquatic_kind)
	var idx: int = _resolve_stage(species, stage)
	if idx < 0:
		push_warning("VegetationMeshBaker: species '%s' has empty stage_meshes" % species.id)
		return null
	var key: String = "%s|%d" % [String(species.id), idx]
	if _cache.has(key):
		return _cache[key]
	var mesh: Mesh = _bake_path(String(species.stage_meshes[idx]), species.model_height)
	_cache[key] = mesh
	return mesh


## Reports the source decomposition without committing a merge, for the notes/harness:
## { "ok": bool, "mesh_instances": int, "surfaces": int, "needs_merge": bool }.
static func inspect(species: VegetationSpecies, stage: int = -1) -> Dictionary:
	var out: Dictionary = {"ok": false, "mesh_instances": 0, "surfaces": 0, "needs_merge": false}
	if species == null:
		return out
	var idx: int = _resolve_stage(species, stage)
	if idx < 0:
		return out
	var fitted: Node3D = ModelMeshBuilder.build_fitted(String(species.stage_meshes[idx]), species.model_height, 0.0, 1.0)
	if fitted == null:
		return out
	var pairs: Array = _collect_surface_pairs(fitted)
	var mis: Dictionary = {}
	for p: Dictionary in pairs:
		mis[p.source] = true
	out.ok = not pairs.is_empty()
	out.mesh_instances = mis.size()
	out.surfaces = pairs.size()
	out.needs_merge = pairs.size() > 1 or (pairs.size() == 1 and not _is_identity(pairs[0].xform))
	fitted.free()
	return out


static func clear_cache() -> void:
	_cache.clear()


# ── internals ──────────────────────────────────────────────────────────────────

static func _resolve_stage(species: VegetationSpecies, stage: int) -> int:
	if species.stage_meshes.is_empty():
		return -1
	if stage < 0:
		return species.stage_meshes.size() - 1  # mature = last authored stage
	return clampi(stage, 0, species.stage_meshes.size() - 1)


static func _bake_path(path: String, model_height: float) -> Mesh:
	if path == "":
		push_warning("VegetationMeshBaker: empty GLB path")
		return null
	# Reuse dress()'s exact fit so the dormant mesh matches the dressed node (model_scale=1, no base_scale).
	var fitted: Node3D = ModelMeshBuilder.build_fitted(path, model_height, 0.0, 1.0)
	if fitted == null:
		push_warning("VegetationMeshBaker: could not load/fit GLB '%s'" % path)
		return null
	var pairs: Array = _collect_surface_pairs(fitted)
	var result: Mesh = null
	if pairs.is_empty():
		push_warning("VegetationMeshBaker: GLB '%s' produced no mesh surfaces" % path)
	elif pairs.size() == 1 and _is_identity(pairs[0].xform):
		result = pairs[0].mesh  # single surface at identity → grab directly, no merge
	else:
		result = _merge(pairs)
	fitted.free()
	return result


## Every (mesh, surface) under `root`, with the transform that bakes it into root's parent frame
## (so the fit scale on `root` is included) and the effective material.
static func _collect_surface_pairs(root: Node3D) -> Array:
	var pairs: Array = []
	for mi: MeshInstance3D in _collect_meshes(root):
		if mi.mesh == null:
			continue
		var xform: Transform3D = root.transform * _relative_xform(root, mi)
		for s: int in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(s)  # honours overrides, falls back to surface material
			pairs.append({"mesh": mi.mesh, "surf": s, "xform": xform, "material": mat, "source": mi})
	return pairs


## Merge surfaces into one ArrayMesh: one output surface per distinct material, vertices baked by
## each surface's transform, materials preserved.
static func _merge(pairs: Array) -> Mesh:
	var by_mat: Dictionary = {}
	var order: Array = []
	for p: Dictionary in pairs:
		var m: Variant = p.material
		if not by_mat.has(m):
			by_mat[m] = []
			order.append(m)
		(by_mat[m] as Array).append(p)
	var arr: ArrayMesh = ArrayMesh.new()
	for m: Variant in order:
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p: Dictionary in by_mat[m]:
			st.append_from(p.mesh, int(p.surf), p.xform)
		# commit() only APPENDS a surface when the tool has geometry — an all-degenerate group adds
		# none. Bind the material to the surface that was actually added (via the pre-commit count) so
		# a skipped group never drifts every later surface's material index off by one.
		var added_at: int = arr.get_surface_count()
		arr = st.commit(arr)
		if m != null and arr.get_surface_count() > added_at:
			arr.surface_set_material(added_at, m as Material)
	return arr


## All MeshInstance3D descendants of `node` (mirrors ModelMeshBuilder._collect_meshes).
static func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c: Node in node.get_children():
		out.append_array(_collect_meshes(c))
	return out


## Transform mapping `descendant`'s local space into `root`'s, accumulating up to (not including)
## root (mirrors ModelMeshBuilder._relative_xform).
static func _relative_xform(root: Node3D, descendant: Node3D) -> Transform3D:
	var x: Transform3D = Transform3D.IDENTITY
	var n: Node3D = descendant
	while n != null and n != root:
		x = n.transform * x
		n = n.get_parent() as Node3D
	return x


static func _is_identity(x: Transform3D) -> bool:
	return x.is_equal_approx(Transform3D.IDENTITY)
