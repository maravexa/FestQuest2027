## Optional 3D construction, separated from pure card stat profiles.
extends RefCounted

static func build(card: CardDefinition, shape_override: int = -1) -> Dictionary:
	var model: Node3D = UnitModelFactory.build(card, shape_override)
	if model != null:
		model.rotation.y += PI
	var animator: HumanoidAnimator = null
	if model != null:
		animator = HumanoidAnimator.attach(model)
	return {"model": model, "animator": animator}
