## OreVeinHarvestable — a rock cluster whose inner chunks are ore (or, with `gem_mode`, gems).
## Geometry and harvest flow are identical to RockHarvestable; only chunk classification differs,
## so this is the same script with one override plus a boolean — there is NO separate GemDeposit
## class (gems are just `gem_mode = true`, mirroring how RockMeshBuilder parameterises gem_cut).
##
## Because the base orders outer chunks first, the stone shell is chipped away before the mineral
## core is reached — matching "harvesting eventually exposes the gem/ore chunks".
class_name OreVeinHarvestable
extends RockHarvestable

@export_group("Mineral")
## false → ore vein (copper/iron/gold). true → gem deposit (ruby/sapphire/emerald).
@export var gem_mode: bool = false
## Fraction of the cluster radius, measured from the centre, that counts as the mineral core.
@export var core_fraction: float = 0.5

const ORE_TYPES: Array[ResourceType.Type] = [
	ResourceType.Type.COPPER_ORE,
	ResourceType.Type.IRON_ORE,
	ResourceType.Type.GOLD_ORE,
]
const GEM_TYPES: Array[ResourceType.Type] = [
	ResourceType.Type.RUBY,
	ResourceType.Type.SAPPHIRE,
	ResourceType.Type.EMERALD,
]


func _classify_chunk(dist: float, max_dist: float, rng: RandomNumberGenerator) -> ResourceType.Type:
	# Outer shell is plain stone; the inner core carries the mineral.
	if dist > max_dist * core_fraction:
		return ResourceType.Type.STONE
	var pool: Array[ResourceType.Type] = GEM_TYPES if gem_mode else ORE_TYPES
	return pool[rng.randi_range(0, pool.size() - 1)]


func _build_prompt() -> String:
	if gem_mode:
		return "[E] Extract Gem (%d left)" % get_remaining_pieces()
	return "[E] Mine Vein (%d left)" % get_remaining_pieces()
