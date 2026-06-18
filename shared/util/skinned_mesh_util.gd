## SkinnedMeshUtil — small, autoload-free helpers that rebuild a (skinned) ArrayMesh while preserving
## every vertex channel — bone indices, weights, UVs, normals/tangents and blend shapes — so the result
## still skins to the same bones. Used by:
##   • HumanoidBodyMask — drops the below-neck triangles of the base body skin (the worn outfit replaces
##     that surface), by filtering the INDEX buffer only (all vertices kept, so blend shapes stay valid).
##   • HumanoidOutfit (character Phase 2) — drops the triangles of the body's COVERED regions per an
##     OutfitItem.hide_mask (clip_by_region), reading the body_v1 per-vertex region vertex-colour, and
##     applies a tunable inward skin offset at the cloth boundary so tight cloth wins the z-fight.
##   • HumanoidCosmetics — applies an opt-in per-outfit fit nudge (uniform scale + offset) to a worn
##     garment authored at slightly the wrong proportions, by transforming the vertex positions.
##
## Both build a NEW mesh and never mutate the shared imported resource. The round-trip uses
## surface_get_arrays / add_surface_from_arrays with the surface's own format, the documented way to
## reconstruct a mesh, so the 8-bone-weights flag and friends survive. No Godot binary here (see
## CLAUDE.md), so this is hand-traced: it is deliberately conservative and bails (returns null) on any
## layout it can't safely reproduce, letting the caller fall back to the original mesh.
class_name SkinnedMeshUtil
extends RefCounted


## Returns a copy of `mesh` with every triangle whose three vertices are ALL strictly below `min_y`
## removed (i.e. it KEEPS any triangle reaching `min_y` or above). For the base body this drops the
## torso / arms / legs / feet while keeping the head + neck down to the collar line. Returns null when
## there's nothing to do safely (no mesh, no surfaces, a non-indexed surface, or an empty result) so the
## caller leaves the body intact. `min_y` is in the mesh's local space (= the rig's space for these
## imports).
static func clip_below_y(mesh: Mesh, min_y: float) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var out := ArrayMesh.new()
	if mesh is ArrayMesh:
		out.blend_shape_mode = (mesh as ArrayMesh).blend_shape_mode
	for bs: int in range(mesh.get_blend_shape_count()):
		out.add_blend_shape(mesh.get_blend_shape_name(bs))
	for s: int in range(mesh.get_surface_count()):
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return null
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: Variant = arrays[Mesh.ARRAY_INDEX]
		if not (idx is PackedInt32Array):
			# Non-indexed (triangle soup): not handled — keep the body whole rather than risk it.
			return null
		var src_idx: PackedInt32Array = idx
		var new_idx := PackedInt32Array()
		var i: int = 0
		while i + 2 < src_idx.size():
			var a: int = src_idx[i]
			var b: int = src_idx[i + 1]
			var c: int = src_idx[i + 2]
			if verts[a].y >= min_y or verts[b].y >= min_y or verts[c].y >= min_y:
				new_idx.append(a)
				new_idx.append(b)
				new_idx.append(c)
			i += 3
		if new_idx.is_empty():
			continue  # whole surface below the cut — drop it
		arrays[Mesh.ARRAY_INDEX] = new_idx
		var blends: Array = mesh.surface_get_blend_shape_arrays(s)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, blends, {}, mesh.surface_get_format(s))
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
	return out if out.get_surface_count() > 0 else null


## Returns a copy of `mesh` with the triangles of HIDDEN body regions removed, per `hide_mask` (a BodyRegion
## bitmask) tested against the body_v1 per-vertex region vertex-colour (see BodyRegionMap). A triangle is
## dropped only when ALL three of its vertices are in a hidden region, so boundary triangles survive (no
## holes at a region seam). For those surviving boundary triangles, each HIDDEN-region vertex is pushed
## inward along its normal by `skin_offset` metres (applied to the base AND every blend-shape array so the
## morph deltas stay valid), shrinking the skin just under the cloth edge so tight cloth wins the z-fight.
##
## All vertices are kept (only the index buffer is filtered + select positions nudged), so blend shapes stay
## valid. Returns null — leaving the body whole — when there's nothing to hide (mask NONE), the mesh has no
## per-vertex region colour to read, or a surface can't be safely reproduced. Build a NEW mesh; never mutate
## the shared import.
static func clip_by_region(mesh: Mesh, hide_mask: int, skin_offset: float = 0.0) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0 or hide_mask == BodyRegion.NONE:
		return null
	var out := ArrayMesh.new()
	if mesh is ArrayMesh:
		out.blend_shape_mode = (mesh as ArrayMesh).blend_shape_mode
	for bs: int in range(mesh.get_blend_shape_count()):
		out.add_blend_shape(mesh.get_blend_shape_name(bs))
	var changed_any: bool = false  # at least one surface actually had region data we acted on
	for s: int in range(mesh.get_surface_count()):
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return null
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: Variant = arrays[Mesh.ARRAY_INDEX]
		var colors: Variant = arrays[Mesh.ARRAY_COLOR]
		var blends: Array = mesh.surface_get_blend_shape_arrays(s)
		# No usable region colour on this surface: copy it through untouched (keep the body whole there).
		if not (idx is PackedInt32Array) or not (colors is PackedColorArray) or (colors as PackedColorArray).size() != verts.size():
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, blends, {}, mesh.surface_get_format(s))
			out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
			continue
		var region_colors: PackedColorArray = colors
		# Per-vertex hidden flag from the baked region index.
		var hidden := PackedByteArray()
		hidden.resize(verts.size())
		for v: int in range(verts.size()):
			var bit: int = BodyRegionMap.body_region_for_index(BodyRegionMap.index_from_color(region_colors[v]))
			hidden[v] = 1 if (bit & hide_mask) != 0 else 0
		# Drop triangles whose three vertices are ALL hidden; keep the rest.
		var src_idx: PackedInt32Array = idx
		var new_idx := PackedInt32Array()
		var i: int = 0
		while i + 2 < src_idx.size():
			var a: int = src_idx[i]
			var b: int = src_idx[i + 1]
			var c: int = src_idx[i + 2]
			if not (hidden[a] == 1 and hidden[b] == 1 and hidden[c] == 1):
				new_idx.append(a)
				new_idx.append(b)
				new_idx.append(c)
			i += 3
		changed_any = true
		if new_idx.is_empty():
			continue  # the whole surface is hidden — drop it
		arrays[Mesh.ARRAY_INDEX] = new_idx
		# Inward skin offset on the surviving hidden (boundary) vertices, mirrored into every blend shape so
		# the relative morph deltas are preserved.
		var normals: Variant = arrays[Mesh.ARRAY_NORMAL]
		if skin_offset > 0.0 and normals is PackedVector3Array and (normals as PackedVector3Array).size() == verts.size():
			var nrm: PackedVector3Array = normals
			arrays[Mesh.ARRAY_VERTEX] = _offset_hidden(verts, nrm, hidden, skin_offset)
			for bi: int in range(blends.size()):
				var bshape: Array = blends[bi]  # reference — mutating it updates blends[bi] in place
				var bsv: Variant = bshape[Mesh.ARRAY_VERTEX]
				if bsv is PackedVector3Array and (bsv as PackedVector3Array).size() == verts.size():
					bshape[Mesh.ARRAY_VERTEX] = _offset_hidden(bsv, nrm, hidden, skin_offset)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, blends, {}, mesh.surface_get_format(s))
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
	if not changed_any or out.get_surface_count() == 0:
		return null
	return out


## A copy of `src` positions with every hidden vertex pushed inward (−normal * offset). Shared by the base
## and each blend-shape array (same delta) so morph deltas are preserved.
static func _offset_hidden(src: PackedVector3Array, normals: PackedVector3Array, hidden: PackedByteArray, offset: float) -> PackedVector3Array:
	var moved: PackedVector3Array = src.duplicate()
	for v: int in range(moved.size()):
		if v < hidden.size() and hidden[v] == 1:
			moved[v] = moved[v] - normals[v] * offset
	return moved


## Returns a copy of `mesh` with every vertex uniformly scaled by `uniform_scale` then translated by
## `offset` (in the mesh's local space). Used for an opt-in per-outfit fit nudge. Returns null for a
## no-op (scale 1 + zero offset) and — to stay safe without an editor — for any mesh carrying blend
## shapes (scaling those deltas correctly is mode-dependent), so the caller keeps the original mesh.
static func transformed(mesh: Mesh, uniform_scale: float, offset: Vector3) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	if is_equal_approx(uniform_scale, 1.0) and offset == Vector3.ZERO:
		return null
	if mesh.get_blend_shape_count() > 0:
		push_warning("SkinnedMeshUtil.transformed: skipping fit on a blend-shaped mesh.")
		return null
	var out := ArrayMesh.new()
	for s: int in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var moved := PackedVector3Array()
		moved.resize(verts.size())
		for j: int in range(verts.size()):
			moved[j] = verts[j] * uniform_scale + offset
		arrays[Mesh.ARRAY_VERTEX] = moved
		# Uniform scale + translation leaves normals/tangents directions unchanged, so they pass through.
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arrays, [], {}, mesh.surface_get_format(s))
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
	return out if out.get_surface_count() > 0 else null
