## Preserves the last displayed ragdoll pose while an already retargeted
## get-up clip takes over the same bones. No duplicated mesh or persistent IK.
extends SkeletonModifier3D

var weight := 1.0
var _bones: Array[int] = []
var _landed_world: Dictionary = {}


func prepare(landed: Dictionary) -> void:
	_landed_world=landed
	for id: int in landed:
		_bones.append(id)
	_bones.sort() # Skeleton parents precede their children.


func _process_modification_with_delta(_dt: float) -> void:
	var rig:=get_skeleton()
	if rig==null or weight<=0.0:
		return
	var inv:=rig.global_transform.affine_inverse()
	# Capture all incoming clip-space targets before overriding any parent.
	var targets:Array[Transform3D]=[]
	for id: int in _bones:
		targets.append(rig.get_bone_global_pose(id))
	for i: int in _bones.size():
		var id:=_bones[i]
		var clip:=targets[i]
		var fallen:Transform3D=inv*_landed_world[id]
		var rotation:=clip.basis.orthonormalized().get_rotation_quaternion().slerp(
			fallen.basis.orthonormalized().get_rotation_quaternion(),weight)
		var pose:=Transform3D(Basis(rotation).scaled_local(clip.basis.get_scale()),
			clip.origin.lerp(fallen.origin,weight))
		rig.set_bone_global_pose(id,pose)
