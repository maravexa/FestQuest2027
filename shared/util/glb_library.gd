## GlbLibrary — a project-wide index of the 3D model assets (.glb / .gltf) for tooling.
##
## Backs the shared 3D Object Editor (shared/ui/object_editor). One place: (1) scans res:// for every
## model file and groups it by asset category; (2) builds a once-per-session index of which files carry
## animation clips and on which rig (so the editor can offer rig-compatible animations for a selected
## object); and (3) describes a LIVE model instance's structure + scene-cost (mesh / surface / triangle
## counts measured against the per-prop budget in CLAUDE.md), which is the "meta data + game data" the
## editor's detail pane shows.
##
## Pure static helpers, no scene-tree / autoload dependencies, and self-contained within shared/ — it
## deliberately does NOT reach into ff27/ (e.g. ModelMeshBuilder), so the invariant "delete ff27/ and
## the shared layers still work" holds. The rig-match scoring and per-GLB clip/bone parse are delegated
## to HumanoidAnimator (also in shared/3d) so that logic lives in exactly one place.
##
## Cost: scan_models() is a cheap directory walk. animation_sources() instantiates each candidate once
## (through HumanoidAnimator's cached parse) and is memoised for the session — a one-time dev-tool cost,
## not a per-frame one. Intended for in-editor / dev use (it relies on a readable res:// asset tree).
class_name GlbLibrary
extends RefCounted

## res:// root(s) the model scan walks, and directory names pruned from that walk (the engine import
## cache and the VCS dir hold nothing loadable for us). The loose-gltf base-character export folders
## under ff27/assets/characters/ are NOT pruned — they hold riggable .gltf the editor should list.
const SCAN_ROOTS: Array[String] = ["res://"]
const PRUNE_DIRS: Array[String] = [".godot", ".git", ".import"]
## File extensions treated as 3D model assets.
const MODEL_EXTS: Array[String] = ["glb", "gltf"]

## CLAUDE.md "one prop scene" budget — surfaced in the detail pane so a prototyper sees at a glance
## whether a model sits inside the integrated-GPU budget. Characters / buildings legitimately exceed it
## (they are heroes, not scattered props), so it is shown as a reference line, not a hard pass/fail.
const PROP_BUDGET_MESHES: int = 8
const PROP_BUDGET_TRIANGLES: int = 1500

# Session caches (static — the asset tree does not change at runtime).
static var _models_cache: Array[Dictionary] = []
static var _anim_sources_cache: Array[Dictionary] = []
static var _anim_sources_built: bool = false


# ── Model file index (cheap directory walk) ─────────────────────────────────────────────────────

## Every model file under SCAN_ROOTS as { "path": res://…, "name": file stem, "category": asset folder,
## "ext": "glb"/"gltf" }, sorted by category then natural name. No GLB is loaded here, so this is cheap;
## the result is cached for the session.
static func scan_models() -> Array[Dictionary]:
	if not _models_cache.is_empty():
		return _models_cache
	var out: Array[Dictionary] = []
	for root: String in SCAN_ROOTS:
		_scan_dir(root, out)
	out.sort_custom(_cmp_models)
	_models_cache = out
	return out


## Model sort: by category, then natural-case-insensitive name within a category.
static func _cmp_models(a: Dictionary, b: Dictionary) -> bool:
	if a["category"] == b["category"]:
		return String(a["name"]).naturalnocasecmp_to(String(b["name"])) < 0
	return String(a["category"]) < String(b["category"])


## Sort by natural-case-insensitive name.
static func _cmp_by_name(a: Dictionary, b: Dictionary) -> bool:
	return String(a["name"]).naturalnocasecmp_to(String(b["name"])) < 0


## The distinct categories present in the model index, sorted — for the editor's category filter.
static func categories() -> PackedStringArray:
	var seen: Dictionary = {}
	for m: Dictionary in scan_models():
		seen[m["category"]] = true
	var cats: Array = seen.keys()
	cats.sort()
	var out := PackedStringArray()
	for c: Variant in cats:
		out.append(String(c))
	return out


# ── Animation-source index (lazy, one-time GLB load per candidate) ───────────────────────────────

## Every model file that carries at least one baked animation clip, as
## { "path", "name", "category", "bones": PackedStringArray, "clips": Array[{name,length}] } sorted by
## name. This is "all animations in the project". Built once (instantiating each candidate through
## HumanoidAnimator's cached parse) and memoised; the editor then filters this list per selected object
## by HumanoidAnimator.rig_match_fraction(). Heavy on first call — show a status hint before invoking.
static func animation_sources() -> Array[Dictionary]:
	if _anim_sources_built:
		return _anim_sources_cache
	var out: Array[Dictionary] = []
	for m: Dictionary in scan_models():
		var info: Dictionary = HumanoidAnimator.inspect_glb(String(m["path"]))
		if info.is_empty():
			continue
		out.append({
			"path": m["path"], "name": m["name"], "category": m["category"],
			"bones": info["bones"], "clips": info["clips"],
		})
	out.sort_custom(_cmp_by_name)
	_anim_sources_cache = out
	_anim_sources_built = true
	return out


## True once animation_sources() has run, so the editor can decide whether opening the dropdown will
## trigger the one-time scan (and show an "indexing…" hint first).
static func anim_index_ready() -> bool:
	return _anim_sources_built


# ── Live-instance description (detail pane "meta data + game data") ──────────────────────────────

## Structural + scene-cost metadata for an already-instanced model `root` (measured from the live nodes,
## at native scale, so the numbers are the model's real costs regardless of any display framing the
## viewer applies). Returns a dictionary the editor formats into the detail pane:
##   mesh_count, surface_count, triangle_count, material_names (Array[String]), node_count,
##   aabb (AABB, root-local), has_skeleton, bone_count, bone_names (PackedStringArray),
##   animation_clips (Array[{name,length}]).
static func describe_model(root: Node3D) -> Dictionary:
	var meshes: Array[MeshInstance3D] = collect_meshes(root)
	var surfaces: int = 0
	var tris: int = 0
	var mat_names: Dictionary = {}  # used as an ordered-ish set (insertion order preserved)
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		var sc: int = mi.mesh.get_surface_count()
		surfaces += sc
		tris += _mesh_triangles(mi.mesh)
		for s: int in sc:
			var mat: Material = mi.get_active_material(s)
			var nm: String = "" if mat == null else mat.resource_name
			if nm != "" and not mat_names.has(nm):
				mat_names[nm] = true
	var skel: Skeleton3D = _first_node(root, "Skeleton3D") as Skeleton3D
	var bone_names := PackedStringArray()
	if skel != null:
		for i: int in skel.get_bone_count():
			bone_names.append(skel.get_bone_name(i))
	var player: AnimationPlayer = _first_node(root, "AnimationPlayer") as AnimationPlayer
	var clips: Array[Dictionary] = []
	if player != null:
		for cn: String in player.get_animation_list():
			var a: Animation = player.get_animation(cn)
			clips.append({"name": cn, "length": a.length if a != null else 0.0})
	var mat_list: Array[String] = []
	for k: Variant in mat_names:
		mat_list.append(String(k))
	return {
		"mesh_count": meshes.size(),
		"surface_count": surfaces,
		"triangle_count": tris,
		"material_names": mat_list,
		"node_count": _count_nodes(root),
		"aabb": merged_aabb(root),
		"has_skeleton": skel != null,
		"bone_count": bone_names.size(),
		"bone_names": bone_names,
		"animation_clips": clips,
	}


## A friendly one-word guess at a rig family from its bone names, for the detail pane / dropdown
## status — so a prototyper can tell a humanoid from a quadruped at a glance. Heuristic only.
static func rig_family(bone_names: PackedStringArray) -> String:
	var names_set: Dictionary = {}
	for b: String in bone_names:
		names_set[b] = true
	if names_set.has("Hips") and names_set.has("Chest"):
		return "humanoid (Quaternius)"
	if names_set.has("pelvis") and (names_set.has("spine_01") or names_set.has("spine_02")):
		return "humanoid (UE-mannequin)"
	if names_set.has("FrontUpperLeg.L") or names_set.has("BackUpperLeg.L"):
		return "quadruped"
	if bone_names.size() > 0:
		return "rigged (%d bones)" % bone_names.size()
	return "static"


## Merged AABB of all MeshInstance3D descendants of `root`, in root-local space (so the editor can frame
## the camera and report extents). Mirrors the fit math reused across the 3D previews.
static func merged_aabb(root: Node3D) -> AABB:
	var bounds: AABB = AABB()
	var have: bool = false
	for mi: MeshInstance3D in collect_meshes(root):
		if mi.mesh == null:
			continue
		var local: AABB = _relative_xform(root, mi) * mi.get_aabb()
		if have:
			bounds = bounds.merge(local)
		else:
			bounds = local
			have = true
	return bounds


## Every MeshInstance3D at or below `node`.
static func collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for c: Node in node.get_children():
		out.append_array(collect_meshes(c))
	return out


# ── Internals ─────────────────────────────────────────────────────────────────────────────────

## Recursively appends every model file under `dir_path` to `out`. Prunes PRUNE_DIRS. Silent on a
## directory it cannot open (a stripped / absent path), matching the project's fallback-safe loading.
static func _scan_dir(dir_path: String, out: Array[Dictionary]) -> void:
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var entry: String = d.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = d.get_next()
			continue
		var full: String = dir_path.path_join(entry)
		if d.current_is_dir():
			if not PRUNE_DIRS.has(entry):
				_scan_dir(full, out)
		else:
			var ext: String = entry.get_extension().to_lower()
			if MODEL_EXTS.has(ext):
				out.append({
					"path": full,
					"name": entry.get_basename(),
					"category": _category_for(full),
					"ext": ext,
				})
		entry = d.get_next()
	d.list_dir_end()


## The asset category for a model path: the folder just inside an "assets/" dir (characters, creatures,
## gear, props, terrain, …), else the top-level layer folder (e.g. "empire_icon" for assets directly
## under it). Groups deep sub-trees (the base-character exports) under their nearest asset folder.
static func _category_for(path: String) -> String:
	var rel: String = path.trim_prefix("res://")
	var parts: PackedStringArray = rel.split("/")
	var ai: int = -1
	for i: int in parts.size():
		if parts[i] == "assets":
			ai = i
			break
	# A subfolder exists between "assets/" and the file → that subfolder is the category.
	if ai >= 0 and ai + 1 < parts.size() - 1:
		return parts[ai + 1]
	return parts[0] if parts.size() > 0 else "other"


## Triangle count of a Mesh, summed over surfaces: indexed surfaces by index count, else vertex count.
static func _mesh_triangles(mesh: Mesh) -> int:
	var total: int = 0
	for s: int in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		if arr.is_empty():
			continue
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			total += (idx as PackedInt32Array).size() / 3
		else:
			var verts: Variant = arr[Mesh.ARRAY_VERTEX]
			if verts is PackedVector3Array:
				total += (verts as PackedVector3Array).size() / 3
	return total


## First descendant of `root` of the given class name (depth-first), or null. owned=false so it reaches
## into an instanced .glb subtree whose nodes are not owned by `root`.
static func _first_node(root: Node, type_name: String) -> Node:
	var found: Array[Node] = root.find_children("*", type_name, true, false)
	return null if found.is_empty() else found[0]


## Total node count under (and including) `root`.
static func _count_nodes(root: Node) -> int:
	var n: int = 1
	for c: Node in root.get_children():
		n += _count_nodes(c)
	return n


## Transform mapping `descendant`'s local space into `root`'s, accumulating up to (not including) root.
static func _relative_xform(root: Node3D, descendant: Node3D) -> Transform3D:
	var x: Transform3D = Transform3D.IDENTITY
	var n: Node3D = descendant
	while n != null and n != root:
		x = n.transform * x
		n = n.get_parent() as Node3D
	return x
