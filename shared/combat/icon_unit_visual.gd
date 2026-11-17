## Optional 3D construction, separated from pure card stat profiles.
extends RefCounted

static func build(card: CardDefinition, shape_override: int = -1, arena := false) -> Dictionary:
	var model: Node3D = UnitModelFactory.build_arena(card) if arena else UnitModelFactory.build(card, shape_override)
	if model != null:
		model.rotation.y += PI
	var animator: HumanoidAnimator = null
	if model != null:
		animator = HumanoidAnimator.attach(model)
	var mounts: Dictionary = {}
	if animator != null and animator.get_skeleton() != null:
		mounts = HumanoidAttachments.build_mount_points(animator.get_skeleton(), model)
	return {"model": model, "animator": animator, "mounts": mounts}
