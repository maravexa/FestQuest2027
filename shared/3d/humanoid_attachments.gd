## HumanoidAttachments — builds BoneAttachment3D mount points on a humanoid Skeleton3D so wearable
## equipment (and held props, VFX, etc.) follow the animated bones.
##
## The overworld's PlayerAvatar already names six attach points (RightHand / LeftHand / Head / Chest /
## Neck / Back) and parents equipment meshes onto them — but on the procedural placeholder body those
## were plain Node3Ds, so on a real animated GLB the gear didn't move with the skeleton (a known gap
## noted in PlayerAvatar). This component recreates those SAME six names as bone-followed mounts on
## the GLB's skeleton, so the existing EquipmentData/PlayerAvatar loadout code lights up on the real
## characters unchanged. Reusable by minigame units that want to, e.g., put a weapon in a unit's hand.
##
## Each logical attach is a BoneAttachment3D (which copies its bone's pose every frame) with a child
## Node3D carrying a per-attach OFFSET and named the attach name — so callers look up the offset node
## (e.g. find_child("RightHand")) and parent visuals there, while the BoneAttachment3D does the
## bone-following. Bones are resolved by name with candidates so non-Quaternius rigs work too.
##
## NOTE: the offset transforms below are conservative starting values. A held item's exact grip
## rotation/scale wants a quick editor pass per rig (the hand bone's rest orientation differs between
## packs); see docs/CHARACTER_ANIMATION.md. Plumbing is complete; visual fine-tuning is the follow-up.
class_name HumanoidAttachments
extends RefCounted

## attach name → { bones: [candidate bone names], offset: Transform3D }. The attach NAMES must match
## EquipmentData's `attach` values so PlayerAvatar.apply_loadout finds them.
const _MOUNTS: Dictionary = {
	&"RightHand": {
		"bones": ["Wrist.R", "hand.r", "mixamorig:righthand", "righthand", "wrist_r"],
		"offset": Transform3D(Basis(), Vector3(0.0, 0.0, 0.0)),
	},
	&"LeftHand": {
		"bones": ["Wrist.L", "hand.l", "mixamorig:lefthand", "lefthand", "wrist_l"],
		"offset": Transform3D(Basis(), Vector3(0.0, 0.0, 0.0)),
	},
	&"Head": {
		"bones": ["Head", "mixamorig:head", "head"],
		"offset": Transform3D(Basis(), Vector3(0.0, 0.0, 0.0)),
	},
	&"Chest": {
		"bones": ["Chest", "Spine2", "spine_02", "upperchest", "mixamorig:spine2"],
		"offset": Transform3D(Basis(), Vector3(0.0, 0.0, 0.0)),
	},
	&"Neck": {
		"bones": ["Neck", "mixamorig:neck", "neck"],
		"offset": Transform3D(Basis(), Vector3(0.0, 0.0, 0.0)),
	},
	&"Back": {
		# No dedicated back bone on the shared rig — ride the chest and push the mount backward.
		"bones": ["Chest", "Spine2", "spine_02", "mixamorig:spine2"],
		"offset": Transform3D(Basis(), Vector3(0.0, 0.05, 0.18)),
	},
}


## Builds the mount points under `skeleton` (skipping any already built, so it's safe to call again).
## Returns { attach_name: offset_Node3D } for the points it created/found. No-op returning {} when
## `skeleton` is null. Each offset node is named the attach name so callers can find_child() it.
static func build_mount_points(skeleton: Skeleton3D) -> Dictionary:
	var out: Dictionary = {}
	if skeleton == null:
		return out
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
		mount.transform = spec["offset"]
		ba.add_child(mount)
		out[attach_name] = mount
	return out


## First candidate bone present on `skeleton` (case-insensitive), or &"".
static func _resolve_bone(skeleton: Skeleton3D, candidates: Array) -> StringName:
	for cand: Variant in candidates:
		var needle: String = str(cand).to_lower()
		for i: int in range(skeleton.get_bone_count()):
			if skeleton.get_bone_name(i).to_lower() == needle:
				return StringName(skeleton.get_bone_name(i))
	return &""
