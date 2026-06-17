## HumanoidBodyMask — hides the base body's skin where a worn outfit replaces it, so the body can't
## poke through (or z-fight) the cloth. This is the clean alternative to inflating the cloth outward by
## a magic constant: with no inner surface there, there is nothing to clip.
##
## Why a clip and not "hide the body mesh": the shared Universal Base bodies are a SINGLE skinned mesh
## whose one surface (material MI_Superhero_*) spans the WHOLE body — head, torso, arms, legs, feet (only
## the hair / eyes / eyebrows are separate meshes). A worn full outfit reconstructs everything BELOW the
## neck (and ships its own bare-skin for the hands), but NOT the face. So we can't just toggle the body
## invisible — we must drop only its below-neck triangles and keep the head. apply_clip() does exactly
## that by swapping the body skin's mesh for a neck-line-clipped copy (SkinnedMeshUtil.clip_below_y), and
## restore() swaps the original back. The original is stashed on the node as metadata; the clipped copy
## is cached per (mesh, neck line) so re-equips are free.
##
## The neck line is read from the rig itself (the neck bone's rest height), so it is SCALE-CORRECT on any
## character / custom body without a tuned metre constant — the failure mode of the old approach. This is
## the Tier-1 ("neck cutoff, now, zero new art") mechanism: it suppresses the whole below-neck body, which
## is what every shipped outfit (and the common full-outfit mod) needs. Per-region partial hiding (a
## sleeve-only mod) is a later UV-mask upgrade; OutfitDefinition.hides already carries the region data for
## it. Reusable / autoload-free — it takes a model root and an optional neck offset, nothing outfit-aware.
class_name HumanoidBodyMask
extends RefCounted

## Node metadata key holding a body skin's pristine (unclipped) mesh while it is clipped.
const _ORIG_META: StringName = &"_humanoid_body_orig_mesh"

## Neck-bone candidates across the supported rigs (UE-Mannequin / Quaternius), in preference order.
const _NECK_BONES: Array[String] = ["neck_01", "Neck", "neck_02", "spine_03", "Spine2"]

## Substrings (lowercased) identifying the BASE body skin material — never the outfit's own cloth
## (MI_Peasant / MI_Ranger) or its bare-skin surfaces (MI_Regular_*), which must NOT be clipped.
const _BODY_MAT_HINTS: Array[String] = ["superhero"]

## Cache: "<orig mesh instance id>:<neck millimetres>" → clipped ArrayMesh (shared, read-only).
static var _clip_cache: Dictionary = {}


## Clips the base body skin under `model_root` at its rig's neck line (+ `neck_offset` metres, + up).
## Idempotent (skips a skin already clipped) and a no-op when there's no rig / no neck bone / no base
## body skin (e.g. the procedural placeholder, or a non-base rig), so it is always safe to call.
static func apply_clip(model_root: Node3D, neck_offset: float = 0.0) -> void:
	if model_root == null:
		return
	var skel: Skeleton3D = _find_skeleton(model_root)
	if skel == null:
		return
	var neck_y: float = _neck_y(skel)
	if is_nan(neck_y):
		return  # couldn't resolve a neck line — leave the body intact rather than guess
	neck_y += neck_offset
	for mi: MeshInstance3D in _body_skins(model_root):
		if mi.has_meta(_ORIG_META):
			continue  # already clipped
		var orig: Mesh = mi.mesh
		if orig == null:
			continue
		var key: String = "%d:%d" % [orig.get_instance_id(), int(round(neck_y * 1000.0))]
		var clipped: ArrayMesh = _clip_cache.get(key, null)
		if clipped == null:
			clipped = SkinnedMeshUtil.clip_below_y(orig, neck_y)
			if clipped == null:
				continue  # couldn't safely clip this mesh — leave it whole
			_clip_cache[key] = clipped
		mi.set_meta(_ORIG_META, orig)
		mi.mesh = clipped


## Restores every body skin under `model_root` that apply_clip() previously clipped (swaps the stashed
## original mesh back). Safe / no-op when nothing is clipped. Per-instance, so it never touches another
## character built from the same shared body resource.
static func restore(model_root: Node3D) -> void:
	if model_root == null:
		return
	for mi: MeshInstance3D in _all_meshes(model_root):
		if mi.has_meta(_ORIG_META):
			mi.mesh = mi.get_meta(_ORIG_META)
			mi.remove_meta(_ORIG_META)


# ── Internal ────────────────────────────────────────────────────────────────────────────────────────

static func _find_skeleton(model_root: Node3D) -> Skeleton3D:
	var found: Array[Node] = model_root.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null


## The neck bone's rest height in skeleton (≈ mesh) space, or NAN when no neck bone resolves. Tries the
## named candidates first, then any bone whose name contains "neck".
static func _neck_y(skel: Skeleton3D) -> float:
	for cand: String in _NECK_BONES:
		var idx: int = skel.find_bone(cand)
		if idx != -1:
			return skel.get_bone_global_rest(idx).origin.y
	for i: int in range(skel.get_bone_count()):
		if skel.get_bone_name(i).to_lower().contains("neck"):
			return skel.get_bone_global_rest(i).origin.y
	return NAN


## The base body skin MeshInstance3Ds under `model_root` (pristine mesh material matches a body hint).
## Reads surface_get_material (the imported material), not the tint override, so it is name-stable.
static func _body_skins(model_root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for mi: MeshInstance3D in _all_meshes(model_root):
		if mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.mesh.surface_get_material(s)
			if mat == null:
				continue
			var name_l: String = str(mat.resource_name).to_lower()
			var matched: bool = false
			for hint: String in _BODY_MAT_HINTS:
				if name_l.contains(hint):
					matched = true
					break
			if matched:
				out.append(mi)
				break
	return out


static func _all_meshes(model_root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out
