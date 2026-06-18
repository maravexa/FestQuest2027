## HumanoidHead — welds a separate face_v1 head onto an assembled body at the neck_seam_v1 contract
## (character Phase 3). The head is its own skinned mesh with its own face.* blendshapes; this reskins it onto
## the character's skeleton by bone name (so it animates with the neck/head bones), tags it so morphs route
## correctly (face.* → head only), and tags the body so body.* stay off the head.
##
## It does NOT clip the body itself: removing the body's built-in head is just hiding BodyRegion.HEAD, which
## the existing HumanoidOutfit / SkinnedMeshUtil.clip_by_region path already does — the neck_seam_v1 ring is
## the head/torso region boundary, so the body's head-region clip and the head's bottom ring meet there. The
## assembler folds BodyRegion.HEAD into the outfit hide mask when a head is welded. Seam CONTINUITY (matched
## ring positions/UVs, averaged normals, shared skin atlas, overlap collar) is baked by split_head.py, so the
## runtime weld is just attach + tag — no per-frame cost.
##
## Reusable + autoload-free. No-op (returns false) on a body with no skeleton (the procedural placeholder),
## or when no face_v1 head is available — the body then keeps its own built-in head, so it degrades cleanly.
class_name HumanoidHead
extends RefCounted

## Prefix on the welded head's nodes, distinct from cosmetics / outfit prefixes so it clears independently.
const HEAD_PREFIX: String = "CharHead_"


## Welds a head onto `model_root`'s skeleton. Source priority: a `builder` Callable(skel, prefix) ->
## Array[MeshInstance3D] (adds head meshes under the skeleton, returns them — used by the demo / headless),
## else the GLB at `head_path` (default CharacterStandard.FACE_V1_SCENE) reskinned by bone name. Tags the
## head meshes "face" and the body mesh "body" for morph routing. Returns true when a head was welded.
static func attach(model_root: Node3D, head_path: String = CharacterStandard.FACE_V1_SCENE, builder: Callable = Callable()) -> bool:
	if model_root == null:
		return false
	var skel: Skeleton3D = _find_skeleton(model_root)
	if skel == null:
		return false  # procedural body has no rig to skin a head onto.
	clear(model_root)

	var heads: Array[MeshInstance3D] = []
	if builder.is_valid():
		var built: Variant = builder.call(skel, HEAD_PREFIX)
		if built is Array:
			for m: Variant in (built as Array):
				if m is MeshInstance3D:
					heads.append(m)
	elif head_path != "" and (ResourceLoader.exists(head_path) or FileAccess.file_exists(head_path)):
		heads = HumanoidCosmetics.attach(skel, head_path, "face_v1", HEAD_PREFIX)

	if heads.is_empty():
		return false
	for mi: MeshInstance3D in heads:
		mi.set_meta(HumanoidBodyShape.MORPH_NS_META, "face")
	_tag_body(model_root, "body")
	return true


## Removes the welded head and clears the body's morph-namespace tag (so it takes all morphs again).
static func clear(model_root: Node3D) -> void:
	if model_root == null:
		return
	var skel: Skeleton3D = _find_skeleton(model_root)
	if skel != null:
		HumanoidCosmetics.clear(skel, HEAD_PREFIX)
	_tag_body(model_root, "")


## True when a face_v1 head is currently welded onto `model_root`.
static func is_welded(model_root: Node3D) -> bool:
	if model_root == null:
		return false
	for n: Node in model_root.find_children(HEAD_PREFIX + "*", "MeshInstance3D", true, false):
		return true
	return false


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## Tags (or untags, when ns == "") the body skin mesh — the one carrying the body_v1 region data — with the
## morph namespace, so body.* morphs apply to it and face.* don't.
static func _tag_body(model_root: Node3D, ns: String) -> void:
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if BodyRegionMap.has_region_data(mi.mesh):
			if ns == "":
				mi.remove_meta(HumanoidBodyShape.MORPH_NS_META)
			else:
				mi.set_meta(HumanoidBodyShape.MORPH_NS_META, ns)
			return


static func _find_skeleton(model_root: Node3D) -> Skeleton3D:
	var found: Array[Node] = model_root.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null
