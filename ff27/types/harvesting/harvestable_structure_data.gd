## HarvestableStructureData — the generated, in-memory description of one harvestable object:
## the seed it was built from, its growth stage, an optional tree state, and the ordered list
## of pieces. This is what HarvestableStructure builds its visuals from.
##
## Save discipline (CLAUDE.md invariant for this system): only `seed`, `growth_stage`,
## `tree_state` and the per-piece `harvested` flags are persisted — never the generated
## geometry/transforms/amounts. `serialize()` emits exactly that minimal dictionary;
## `deserialize()` reads the flags back onto an already-regenerated piece array. Because
## generation is pure in (seed, growth_stage), the regenerated array lines up index-for-index
## with the saved flags.
class_name HarvestableStructureData
extends Resource

@export var structure_seed: int = 0
@export var growth_stage: int = 0
## Subtype-specific state (TreeHarvestable.TreeState); 0 for structures with no states.
@export var tree_state: int = 0
@export var pieces: Array[HarvestPieceData] = []


## The minimal, save-safe snapshot. Geometry is intentionally absent — it regenerates.
func serialize() -> Dictionary:
	var flags: Array[bool] = []
	flags.resize(pieces.size())
	for i: int in pieces.size():
		flags[i] = pieces[i].harvested
	return {
		"seed": structure_seed,
		"growth_stage": growth_stage,
		"tree_state": tree_state,
		"harvested": flags,
	}


## Applies a saved snapshot onto THIS (already-regenerated) structure. Tolerant of a flag
## array that is shorter/longer than the current piece list (clamps to the overlap), so a
## content change that alters piece counts degrades gracefully instead of crashing.
func deserialize(snapshot: Dictionary) -> void:
	structure_seed = int(snapshot.get("seed", structure_seed))
	growth_stage = int(snapshot.get("growth_stage", growth_stage))
	tree_state = int(snapshot.get("tree_state", tree_state))
	var flags: Array = snapshot.get("harvested", [])
	for i: int in mini(flags.size(), pieces.size()):
		pieces[i].harvested = bool(flags[i])
