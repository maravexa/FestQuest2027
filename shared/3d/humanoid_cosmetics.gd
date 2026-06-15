## HumanoidCosmetics — attaches skinned cosmetic meshes (hair, eyebrows, …) onto a humanoid
## Skeleton3D so they deform with the animated bones, exactly like the body mesh.
##
## The Quaternius "Universal Base Characters" cosmetic pack ships each hairstyle / eyebrow as its own
## GLTF, skinned to a copy of the UE-Mannequin rig (the "Rigged to Head Bone" variant). We can't just
## instance that GLTF and drop it on the character — it would carry its OWN skeleton and sit frozen in
## rest pose while the character's head moves. Instead `attach()` lifts the cosmetic's MeshInstance3D
## out, rebuilds its Skin so each bind resolves by BONE NAME (`Skin.add_named_bind`), and reparents it
## under the TARGET skeleton with `skeleton = ".."`. Because both meshes use the same rig with the same
## bone names and bind pose, the cosmetic then skins to the character's own bones and follows the head.
## (This is the cosmetic counterpart of HumanoidAnimator's name-based bone-track retarget.)
##
## Reusable and autoload-free. Cosmetic nodes are named with COSMETIC_PREFIX so `clear()` can strip a
## previous loadout before re-applying. If a cosmetic GLTF turns out NOT to be skinned (no Skin /
## Skeleton3D), `attach()` falls back to parenting the raw mesh under the skeleton's "Head"
## BoneAttachment3D mount built by HumanoidAttachments, so it still rides the head bone.
class_name HumanoidCosmetics
extends RefCounted

## Prefix on every node this creates, so clear() can find and free them generically.
const COSMETIC_PREFIX: String = "Cosmetic_"


## Removes every cosmetic node previously attached to `skeleton` (direct children whose name begins with
## `prefix`) and any cosmetic parented to its "Head" mount fallback. `prefix` defaults to COSMETIC_PREFIX
## (hair / brows); callers can pass a different namespace (e.g. worn-outfit parts) so independent sets
## clear without disturbing each other. Safe on null / a skeleton with no cosmetics. Frees immediately
## (not queue_free) so a re-attach in the same frame doesn't collide with still-pending nodes.
static func clear(skeleton: Skeleton3D, prefix: String = COSMETIC_PREFIX) -> void:
	if skeleton == null:
		return
	for child: Node in skeleton.get_children():
		if child.name.begins_with(prefix):
			skeleton.remove_child(child)
			child.free()
	# Fallback path parents under the Head mount — clear those too.
	var head_mount: Node = skeleton.find_child("Head", true, false)
	if head_mount != null:
		for child: Node in head_mount.get_children():
			if child.name.begins_with(prefix):
				head_mount.remove_child(child)
				child.free()


## Attaches the cosmetic GLTF at `scene_path` onto `skeleton`, reskinned to its bones, naming the
## created node(s) "<prefix><label>". `prefix` defaults to COSMETIC_PREFIX; pass a different namespace
## (matched by clear()) to keep an independent set, e.g. worn outfit parts vs hair. Returns the
## MeshInstance3Ds it added (so the caller can tint them). No-op returning [] when the skeleton is null
## or the path doesn't load to a scene. Safe for any skinned GLTF authored to the shared rig (hair,
## eyebrows, modular outfit parts), since the rebind resolves binds by BONE NAME.
static func attach(skeleton: Skeleton3D, scene_path: String, label: String, prefix: String = COSMETIC_PREFIX) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if skeleton == null or scene_path == "":
		return out
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		push_warning("HumanoidCosmetics: '%s' is not a loadable scene." % scene_path)
		return out
	var inst: Node = packed.instantiate()
	var src_skel: Skeleton3D = _first_of_type(inst, "Skeleton3D") as Skeleton3D
	var meshes: Array[Node] = inst.find_children("*", "MeshInstance3D", true, false)
	var idx: int = 0
	for m: Node in meshes:
		var src_mi: MeshInstance3D = m as MeshInstance3D
		if src_mi == null or src_mi.mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "%s%s%s" % [prefix, label, ("" if idx == 0 else str(idx))]
		mi.mesh = src_mi.mesh
		var rebound: Skin = _rebind_skin_by_name(src_mi.skin, src_skel)
		if rebound != null:
			# Skinned cosmetic: parent under the skeleton with skeleton = ".." and identity transform,
			# exactly how the glTF importer parents the body mesh, so the named binds drive it.
			mi.skin = rebound
			mi.transform = Transform3D.IDENTITY
			skeleton.add_child(mi)
			mi.skeleton = NodePath("..")
		else:
			# Not skinned (or no source skeleton): ride the Head bone mount as a rigid attachment.
			var head_mount: Node = skeleton.find_child("Head", true, false)
			if head_mount == null:
				mi.free()
				continue
			mi.transform = src_mi.transform
			head_mount.add_child(mi)
		out.append(mi)
		idx += 1
	inst.queue_free()
	return out


## Builds a name-bound Skin equivalent to `src_skin` whose binds resolve by bone NAME against any
## skeleton sharing those names. Returns null when there's nothing to reskin (no skin, or no source
## skeleton to read bone names from) so the caller can fall back to a rigid mount.
static func _rebind_skin_by_name(src_skin: Skin, src_skel: Skeleton3D) -> Skin:
	if src_skin == null or src_skel == null:
		return null
	var skin := Skin.new()
	var added: int = 0
	for i: int in range(src_skin.get_bind_count()):
		var pose: Transform3D = src_skin.get_bind_pose(i)
		var bone_name: StringName = src_skin.get_bind_name(i)
		if bone_name == &"":
			# glTF skins usually bind by index — resolve the name through the source skeleton.
			var bidx: int = src_skin.get_bind_bone(i)
			if bidx >= 0 and bidx < src_skel.get_bone_count():
				bone_name = StringName(src_skel.get_bone_name(bidx))
		if bone_name == &"":
			continue
		skin.add_named_bind(String(bone_name), pose)
		added += 1
	if added == 0:
		return null
	return skin


## First descendant of `root` of the given class (e.g. "Skeleton3D"), or null.
static func _first_of_type(root: Node, type_name: String) -> Node:
	var found: Array[Node] = root.find_children("*", type_name, true, false)
	if found.is_empty():
		return null
	return found[0]
