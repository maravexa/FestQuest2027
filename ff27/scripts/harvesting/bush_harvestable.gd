## BushHarvestable — the simplest piece-based structure: a cluster of twig blobs whose count is
## driven by growth stage (0 = removed, 1 = tiny … 4 = large → 4 twigs). Each harvest removes one
## blob and drops a twig (occasionally a stick). All the lifecycle (generation, harvest, save, LOD)
## comes from HarvestableStructure; this subclass only describes the pieces.
class_name BushHarvestable
extends HarvestableStructure


func _ready() -> void:
	# Bushes are foliage — attribute their cost to the Vegetation panel category.
	profiler_group = ProfilerGroups.VEGETATION
	super._ready()


func _generate_pieces(rng: RandomNumberGenerator, stage: int) -> Array[HarvestPieceData]:
	var pieces: Array[HarvestPieceData] = []
	var count: int = clampi(stage, 0, 6)  # stage 4 → 4 twigs, per the design
	for i: int in count:
		var p: HarvestPieceData = HarvestPieceData.new()
		p.kind = HarvestPieceData.Kind.BLOB
		var ang: float = (TAU * float(i) / float(maxi(count, 1))) + rng.randf_range(-0.4, 0.4)
		var dist: float = rng.randf_range(0.1, 0.35)
		p.local_position = Vector3(cos(ang) * dist, rng.randf_range(0.15, 0.5), sin(ang) * dist)
		p.local_rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		p.local_scale = Vector3.ONE * rng.randf_range(0.7, 1.2)
		# Most blobs are twigs; the odd one is a sturdier stick.
		p.resource_type = ResourceType.Type.STICK if rng.randf() < 0.25 else ResourceType.Type.TWIG
		p.amount = 1
		p.order = i
		pieces.append(p)
	return pieces


func _build_prompt() -> String:
	return "[E] Harvest Twig (%d left)" % get_remaining_pieces()


# Bushes are soft — a couple of hits clears one. The default combat-destroy (harvest-all) applies.
func _combat_base_hp() -> int:
	return 3


func _combat_bar_height() -> float:
	return 1.3
