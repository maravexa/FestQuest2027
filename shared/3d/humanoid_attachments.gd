## HumanoidAttachments — builds BoneAttachment3D mount points on a humanoid Skeleton3D so wearable
## equipment (and held props, VFX, etc.) follow the animated bones.
##
## The overworld's PlayerAvatar already names six attach points (RightHand / LeftHand / Head / Chest /
## Neck / Back) and parents equipment meshes onto them — but on the procedural placeholder body those
## were plain Node3Ds, so on a real animated GLB the gear didn't move with the skeleton. This component
## recreates those SAME six names as bone-followed mounts on the GLB's skeleton, so the existing
## EquipmentData/PlayerAvatar loadout code lights up on the real characters unchanged. Reusable by
## minigame units that want to, e.g., put a weapon in a unit's hand.
##
## Each logical attach is a BoneAttachment3D (which copies its bone's pose every frame) with a child
## Node3D that carries the attach name and a transform doing two things: (1) it CANCELS the bone's rest
## orientation so the mount's axes line up with MODEL space — the same -Z-forward / +Y-up frame the
## equipment meshes are authored in (and the procedural humanoid uses) — and (2) it offsets the gear in
## that model space. So a helmet authored facing model -Z faces the model's FRONT on any rig, and a
## quiver offset toward model +Z sits on the BACK, no matter how that rig happens to orient its head /
## spine bones. (Without this, the UE-Mannequin head bone's local -Z points to the model's back, so the
## helmet visor faced backwards and the quiver landed on the chest.) Bones are resolved by name with
## candidates so the Quaternius rig (Wrist.R / Neck / Chest), the UE-Mannequin Universal Base rig
## (hand_r / neck_01 / spine_0n) and Mixamo (mixamorig:*) all work.
##
## NOTE: the model-space OFFSETS below are conservative starting values; a held item's exact grip
## position/scale still wants a quick per-rig editor pass (see docs/CHARACTER_ANIMATION.md). The
## ORIENTATION, however, is now derived from the rest pose at runtime, so gear is no longer mis-facing.
class_name HumanoidAttachments
extends RefCounted

## attach name → { bones: [candidate bone names], offset: Vector3 in MODEL space (-Z = the model's
## front, +Y = up) }. The attach NAMES must match EquipmentData's `attach` values so
## PlayerAvatar.apply_loadout finds them.
const _MOUNTS: Dictionary = {
	&"RightHand": {
		"bones": ["Wrist.R", "hand.r", "hand_r", "mixamorig:righthand", "righthand", "wrist_r"],
		"offset": Vector3(0.0, 0.0, 0.0),
	},
	&"LeftHand": {
		"bones": ["Wrist.L", "hand.l", "hand_l", "mixamorig:lefthand", "lefthand", "wrist_l"],
		"offset": Vector3(0.0, 0.0, 0.0),
	},
	&"Head": {
		"bones": ["Head", "mixamorig:head", "head"],
		# The head bone sits at the base of the skull — lift the helmet up onto the head.
		"offset": Vector3(0.0, 0.10, 0.0),
	},
	&"Chest": {
		"bones": ["Chest", "Spine2", "spine_02", "upperchest", "mixamorig:spine2"],
		"offset": Vector3(0.0, 0.0, 0.0),
	},
	&"Neck": {
		"bones": ["Neck", "neck_01", "neck_02", "mixamorig:neck", "neck"],
		"offset": Vector3(0.0, -0.03, 0.0),
	},
	&"Back": {
		# No dedicated back bone on the shared rigs — ride the upper spine and push the mount up and
		# toward the model's back (+Z in model space) so the quiver slings across the shoulders.
		"bones": ["spine_03", "Chest", "Spine2", "spine_02", "mixamorig:spine2"],
		"offset": Vector3(0.0, 0.10, 0.14),
	},
}


## Builds the mount points under `skeleton` (skipping any already built, so it's safe to call again).
## Returns { attach_name: offset_Node3D } for the points it created/found. No-op returning {} when
## `skeleton` is null. Each offset node is named the attach name so callers can find_child() it.
##
## `model_root` is the node the equipment meshes are authored relative to (the PlayerAvatar model
## root). It anchors orientation: each mount is aligned to that frame so gear faces the model's front
## regardless of the rig's bone orientations. When omitted, skeleton space is assumed equal to model
## space (identity), which preserves the raw bone-rest orientation.
static func build_mount_points(skeleton: Skeleton3D, model_root: Node3D = null) -> Dictionary:
	var out: Dictionary = {}
	if skeleton == null:
		return out
	# Orientation of the skeleton relative to the model root, so mounts can be aligned to MODEL space
	# (the frame the equipment is authored in) rather than each bone's arbitrary rest orientation.
	var skel_basis: Basis = Basis()
	if model_root != null:
		skel_basis = (model_root.global_transform.affine_inverse() * skeleton.global_transform).basis.orthonormalized()
	for attach_name: StringName in _MOUNTS:
		# Reuse an existing offset node if this was already built on this skeleton.
		var existing: Node = skeleton.find_child(String(attach_name), true, false)
		if existing is Node3D:
			out[attach_name] = existing
			continue
		var spec: Dictionary = _MOUNTS[attach_name]
		var bone: StringName = _resolve_bone(skeleton, spec["bones"])
		if bone == &"":
			continue
		var ba := BoneAttachment3D.new()
		ba.name = "%s_bone" % String(attach_name)
		skeleton.add_child(ba)
		# Set bone_name AFTER parenting so the attachment binds to the bone index on its parent skeleton.
		ba.bone_name = bone
		var mount := Node3D.new()
		mount.name = String(attach_name)
		mount.transform = _mount_transform(skeleton, skeleton.find_bone(bone), skel_basis, spec["offset"])
		ba.add_child(mount)
		out[attach_name] = mount
	return out


## The mount's local transform: orients its child equipment to MODEL space at rest (cancelling the
## bone's rest orientation) and offsets it by `offset` in MODEL space. The mount is a child of a
## BoneAttachment3D whose frame, at rest, is the bone's global REST pose in skeleton space — so
## `skel_basis * rest_basis` is that frame in model space, and its inverse rotates the equipment back
## onto the model axes the meshes were authored for. The offset is pre-rotated by that inverse so it
## lands as a plain model-space displacement from the bone (`align * offset`, since the mount's parent
## re-applies `skel_basis * rest_basis`).
static func _mount_transform(skeleton: Skeleton3D, bone_idx: int, skel_basis: Basis, offset: Vector3) -> Transform3D:
	if bone_idx < 0:
		return Transform3D(Basis(), offset)
	var rest_basis: Basis = skeleton.get_bone_global_rest(bone_idx).basis
	var align: Basis = (skel_basis * rest_basis).orthonormalized().inverse()
	return Transform3D(align, align * offset)


## First candidate bone present on `skeleton` (case-insensitive), or &"".
static func _resolve_bone(skeleton: Skeleton3D, candidates: Array) -> StringName:
	for cand: Variant in candidates:
		var needle: String = str(cand).to_lower()
		for i: int in range(skeleton.get_bone_count()):
			if skeleton.get_bone_name(i).to_lower() == needle:
				return StringName(skeleton.get_bone_name(i))
	return &""
