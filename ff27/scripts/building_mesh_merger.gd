## BuildingMeshMerger — bakes a BuildingDefinition's pieces into ONE optimised node: a single ArrayMesh
## (one surface per distinct material, every piece's transform baked into the vertices) plus a compound
## collider (one box per piece, from its AABB). So a hand-built fort of 80 props spawns as a single
## MeshInstance3D + StaticBody3D — not 80 nodes — keeping the Compatibility renderer's draw calls down.
##
## The merge reuses the VegetationMeshBaker.append_from pattern. The bake (mesh + shapes + bounds) is
## cached per building_id, so every spawned copy shares the same resources (cheap memory + zero re-bake).
class_name BuildingMeshMerger
extends RefCounted

## building_id -> { "mesh": ArrayMesh, "shapes": Array[{shape, xform}], "bounds": AABB }
static var _cache: Dictionary = {}


## A fresh spawnable node for `def` (Node3D → Mesh + Body), built from the cached bake. The caller seats
## it, scales/culls it and applies shadows (ChunkManager / IslandStructures do this). Null if no geometry.
static func instance(def: BuildingDefinition) -> Node3D:
	if def == null:
		return null
	var baked: Dictionary = _baked(def)
	if baked.is_empty():
		return null
	var root: Node3D = Node3D.new()
	root.name = "Building_%s" % String(def.building_id)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = baked["mesh"]
	mi.add_to_group(ProfilerGroups.BUILDINGS)
	root.add_child(mi)
	var shapes: Array = baked["shapes"]
	if not shapes.is_empty():
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "Body"
		body.collision_layer = 1   # terrain layer — the player collides with / walks the structure
		body.collision_mask = 0
		for s: Dictionary in shapes:
			var cs: CollisionShape3D = CollisionShape3D.new()
			cs.shape = s["shape"]
			cs.transform = s["xform"]
			body.add_child(cs)
		root.add_child(body)
	return root


## The local-space bounds of `def`'s baked geometry (for seating + culling). Computes the bake if needed.
static func bounds_of(def: BuildingDefinition) -> AABB:
	var baked: Dictionary = _baked(def)
	return baked["bounds"] if not baked.is_empty() else AABB()


static func clear_cache() -> void:
	_cache.clear()


# ── Bake ────────────────────────────────────────────────────────────────────────────

static func _baked(def: BuildingDefinition) -> Dictionary:
	if _cache.has(def.building_id):
		return _cache[def.building_id]
	# Instantiate every piece into a holder at its structure-local transform, so we can read each one's
	# baked mesh surfaces + AABB before merging.
	var holder: Node3D = Node3D.new()
	var pairs: Array = []
	var shapes: Array = []
	var bounds: AABB = AABB()
	var has_bounds: bool = false
	for piece: BuildPlacement in def.pieces:
		if piece == null:
			continue
		var inst: Node3D = SceneAssetRegistry.instantiate_dressed(piece.asset_id, piece.scale_mult)
		if inst == null:
			continue
		# Catalogue scale is already on inst; lay the piece at its structure-local position/rotation.
		inst.position = piece.position
		inst.rotation = piece.rotation
		holder.add_child(inst)
		pairs.append_array(_collect_surface_pairs(inst))
		# Compound collision: one box per piece from its (inst-local) AABB, placed by the piece transform.
		var local_aabb: AABB = ModelMeshBuilder.merged_aabb(inst)
		if local_aabb.size.x > 0.0 or local_aabb.size.y > 0.0 or local_aabb.size.z > 0.0:
			var box: BoxShape3D = BoxShape3D.new()
			box.size = local_aabb.size
			shapes.append({
				"shape": box,
				"xform": inst.transform * Transform3D(Basis(), local_aabb.position + local_aabb.size * 0.5),
			})
			var world_aabb: AABB = inst.transform * local_aabb
			bounds = world_aabb if not has_bounds else bounds.merge(world_aabb)
			has_bounds = true
	var mesh: ArrayMesh = _merge(pairs) if not pairs.is_empty() else null
	holder.free()
	if mesh == null:
		_cache[def.building_id] = {}
		return {}
	var baked: Dictionary = {"mesh": mesh, "shapes": shapes, "bounds": bounds}
	_cache[def.building_id] = baked
	return baked


# ── Merge helpers (mirror VegetationMeshBaker) ────────────────────────────────────────

## Every (mesh, surface) under `root`, transformed into root's PARENT frame (so root's own transform —
## the piece's structure-local position/rotation/scale — is baked in), with the effective material.
static func _collect_surface_pairs(root: Node3D) -> Array:
	var pairs: Array = []
	for mi: MeshInstance3D in _collect_meshes(root):
		if mi.mesh == null:
			continue
		var xform: Transform3D = root.transform * _relative_xform(root, mi)
		for s: int in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(s)
			pairs.append({"mesh": mi.mesh, "surf": s, "xform": xform, "material": mat})
	return pairs


## Merge surfaces into one ArrayMesh: one output surface per distinct material, vertices baked by each
## surface's transform, materials preserved.
static func _merge(pairs: Array) -> ArrayMesh:
	var by_mat: Dictionary = {}
	var order: Array = []
	for p: Dictionary in pairs:
		var m: Variant = p["material"]
		if not by_mat.has(m):
			by_mat[m] = []
			order.append(m)
		(by_mat[m] as Array).append(p)
	var arr: ArrayMesh = ArrayMesh.new()
	for m: Variant in order:
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p: Dictionary in by_mat[m]:
			st.append_from(p["mesh"], int(p["surf"]), p["xform"])
		# commit() only APPENDS a surface when the tool has geometry — an all-degenerate group adds
		# none. Bind the material to the surface that was actually added (via the pre-commit count) so
		# a skipped group never drifts every later surface's material index off by one.
		var added_at: int = arr.get_surface_count()
		arr = st.commit(arr)
		if m != null and arr.get_surface_count() > added_at:
			arr.surface_set_material(added_at, m as Material)
	return arr


static func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c: Node in node.get_children():
		out.append_array(_collect_meshes(c))
	return out


## Transform mapping `descendant`'s local space into `root`'s (accumulating up to, not including, root).
static func _relative_xform(root: Node3D, descendant: Node3D) -> Transform3D:
	var x: Transform3D = Transform3D.IDENTITY
	var n: Node3D = descendant
	while n != null and n != root:
		x = n.transform * x
		n = n.get_parent() as Node3D
	return x
