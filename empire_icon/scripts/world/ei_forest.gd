## EIForest — a MultiMesh batcher for the wood-resource trees. A map scatters 1,500–1,750 trees from
## a small set (~3–4) of shared Quaternius GLBs; rendered as individual nodes each tree is several
## draw calls (trunk + foliage surfaces), so the forest alone blew the Compatibility-renderer
## draw-call budget (≥3,000 calls before any units). This collapses the whole forest to one
## MultiMeshInstance3D per (tree GLB → sub-mesh) — typically ~4–8 draw calls total, independent of
## tree count or camera distance, so no distance cull (and thus no pop-in) is needed.
##
## Two-phase, matching EIWorld's threaded-plan → main-thread-instantiate flow:
##   1. build_from_plan(plan) — tally trees per GLB, extract each GLB's sub-meshes once, and presize
##      one MultiMesh per sub-mesh to its exact instance count (all slots start hidden).
##   2. add_tree(scene_path, xform) — REMEMBER that tree's world transform (its slot stays hidden),
##      return a handle.
## Trees start HIDDEN and are revealed by the fog of war: reveal(handle) writes the stored transform into
## the MultiMesh once the cell is explored, so trees don't show through unexplored fog (and stay as a
## sticky map-memory snapshot once seen). Depletion calls remove(handle), which collapses that tree's
## instances back to a zero transform (no buffer resize / re-index — trees only ever deplete during a
## match, never spawn).
class_name EIForest
extends Node3D

## A zero basis + zero origin collapses an instance to a point, so it renders no fragments. Used for
## not-yet-written slots and for depleted trees. Constant so it's shared, not rebuilt per call.
const HIDDEN := Transform3D(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)

## scene_path: String → group dict {submeshes:Array, mmis:Array[MultiMeshInstance3D], cursor:int,
## capacity:int, fallback:bool}. A `fallback` group is one whose GLB couldn't be loaded or had no
## meshes — add_tree returns an empty handle for it so the caller builds its own per-node tree.
var _groups: Dictionary = {}


## Tally the WOOD/tree entries per GLB and build a presized MultiMesh group for each. Safe to call
## once, before the scatter is instantiated. Non-tree entries are ignored.
func build_from_plan(plan: Array) -> void:
	var counts: Dictionary = {}
	for entry: Dictionary in plan:
		var visual: Dictionary = entry.get("visual", {})
		if not bool(visual.get("tree", false)):
			continue
		var path: String = String(visual.get("tree_scene", ""))
		if path.is_empty():
			continue
		counts[path] = int(counts.get(path, 0)) + 1
	for path: String in counts:
		_build_group(path, int(counts[path]))


## Register one tree's visual in the batched forest. `xform` is the tree's world transform (position,
## y-rotation, yield-scaled size). Returns a handle {path, idx} to pass to reveal()/remove(), or an empty
## dict if this GLB isn't batched (caller should build its own per-node tree instead).
##
## The tree starts HIDDEN: its world transform is stored but not written into the MultiMesh until the fog
## of war reveals the cell (see reveal()). So trees are invisible in unexplored fog and pop in — as a
## sticky map-memory snapshot — only once explored.
func add_tree(scene_path: String, xform: Transform3D) -> Dictionary:
	var group: Dictionary = _groups.get(scene_path, {})
	if group.is_empty() or bool(group.get("fallback", false)):
		return {}
	var idx: int = int(group["cursor"])
	if idx >= int(group["capacity"]):
		return {}  # plan/instantiate count drifted — fall back rather than overflow the buffer
	group["cursor"] = idx + 1
	(group["xforms"] as Array)[idx] = xform  # remembered; written into the MultiMesh on reveal()
	return {"path": scene_path, "idx": idx}


## Reveal a tree the fog of war has now explored: write its stored world transform into every sub-mesh
## instance so it draws. Sticky — once revealed it stays (explored is sticky map memory). Safe with an
## empty handle / an unbatched group / an out-of-range slot.
func reveal(handle: Dictionary) -> void:
	if handle.is_empty():
		return
	var group: Dictionary = _groups.get(String(handle.get("path", "")), {})
	if group.is_empty() or bool(group.get("fallback", false)):
		return
	var idx: int = int(handle.get("idx", -1))
	if idx < 0 or idx >= int(group["capacity"]):
		return
	var xform: Variant = (group["xforms"] as Array)[idx]
	if not (xform is Transform3D):
		return
	var submeshes: Array = group["submeshes"]
	var mmis: Array = group["mmis"]
	for i: int in range(submeshes.size()):
		var local: Transform3D = submeshes[i]["xform"]
		(mmis[i] as MultiMeshInstance3D).multimesh.set_instance_transform(idx, (xform as Transform3D) * local)


## Hide a depleted tree's instances (collapse to a zero transform). Safe with an empty handle.
func remove(handle: Dictionary) -> void:
	if handle.is_empty():
		return
	var group: Dictionary = _groups.get(String(handle.get("path", "")), {})
	if group.is_empty():
		return
	var idx: int = int(handle.get("idx", -1))
	if idx < 0 or idx >= int(group["capacity"]):
		return
	for mmi: MultiMeshInstance3D in group["mmis"]:
		mmi.multimesh.set_instance_transform(idx, HIDDEN)


# ---------------------------------------------------------------------------

## Load a GLB once, extract its sub-meshes, and create one presized MultiMesh per sub-mesh. On any
## failure (missing scene / no meshes) the group is flagged `fallback` so add_tree declines it.
func _build_group(scene_path: String, count: int) -> void:
	# `xforms` holds each tree's world transform (written by add_tree, applied to the MultiMesh on reveal).
	var group: Dictionary = {"submeshes": [], "mmis": [], "cursor": 0, "capacity": count, "fallback": true, "xforms": []}
	_groups[scene_path] = group
	if count <= 0 or not ResourceLoader.exists(scene_path):
		return
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		return
	var temp: Node3D = packed.instantiate() as Node3D
	if temp == null:
		return
	var submeshes: Array = _collect_submeshes(temp)
	temp.free()  # meshes/materials we captured are shared resources and outlive the temp node
	if submeshes.is_empty():
		return
	var mmis: Array = []
	for sm: Dictionary in submeshes:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sm["mesh"]
		mm.instance_count = count
		# Start every slot hidden; reveal() writes a tree's transform when the fog of war explores it
		# (and the tail stays hidden if the instantiate count comes in under plan).
		for i: int in range(count):
			mm.set_instance_transform(i, HIDDEN)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if sm["mat"] != null:
			mmi.material_override = sm["mat"]
		add_child(mmi)
		mmis.append(mmi)
	group["submeshes"] = submeshes
	group["mmis"] = mmis
	(group["xforms"] as Array).resize(count)  # per-tree world transform, set by add_tree, applied on reveal
	group["fallback"] = false


## Walk a freshly instantiated GLB and collect every MeshInstance3D as {mesh, xform, mat}, where
## `xform` is the mesh's transform relative to the GLB root EXCLUDING the root's own transform (the
## per-tree world transform supplied to add_tree replaces it — mirroring the old per-node code, which
## overwrote the instanced root's transform with its scale + rotation).
func _collect_submeshes(root: Node3D) -> Array:
	var out: Array = []
	if root is MeshInstance3D and (root as MeshInstance3D).mesh != null:
		out.append({"mesh": (root as MeshInstance3D).mesh, "xform": Transform3D.IDENTITY,
			"mat": (root as MeshInstance3D).material_override})
	for child: Node in root.get_children():
		_walk_submeshes(child, Transform3D.IDENTITY, out)
	return out


func _walk_submeshes(node: Node, accum: Transform3D, out: Array) -> void:
	var xf: Transform3D = accum
	if node is Node3D:
		xf = accum * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append({"mesh": (node as MeshInstance3D).mesh, "xform": xf,
			"mat": (node as MeshInstance3D).material_override})
	for child: Node in node.get_children():
		_walk_submeshes(child, xf, out)
