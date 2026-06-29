## RockHarvestable — a clustered pile of faceted stone chunks. Chunks are scattered with seeded
## offsets around a centre; the generic outer-first ordering means the player chips away the
## exposed outer chunks before the inner ones. Each chunk drops STONE by default.
##
## This is also the base for ore veins / gem deposits: subclasses override `_classify_chunk` to
## turn some inner chunks into ore or gems (which the generic ordering naturally exposes last).
class_name RockHarvestable
extends HarvestableStructure

## Radius of the chunk cluster around the structure origin.
@export var cluster_radius: float = 0.55


func _generate_pieces(rng: RandomNumberGenerator, stage: int) -> Array[HarvestPieceData]:
	var pieces: Array[HarvestPieceData] = []
	var count: int = clampi(3 + stage, 3, 8)
	for i: int in count:
		var p: HarvestPieceData = HarvestPieceData.new()
		p.kind = HarvestPieceData.Kind.CHUNK
		p.mesh_index = rng.randi_range(0, RockMeshBuilder.VARIANT_COUNT - 1)
		# First chunk anchors the centre; the rest ring outward.
		var ang: float = rng.randf() * TAU
		var dist: float = 0.0 if i == 0 else rng.randf_range(cluster_radius * 0.3, cluster_radius)
		var off: Vector3 = Vector3(cos(ang) * dist, rng.randf_range(0.0, 0.3), sin(ang) * dist)
		p.local_position = off
		p.local_rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		p.local_scale = Vector3.ONE * rng.randf_range(0.7, 1.1)
		p.side = Vector3(off.x, 0.0, off.z).normalized()
		# Outer chunks (greater dist) get a higher order → harvested first.
		p.order = int(dist * 100.0)
		p.resource_type = _classify_chunk(dist, cluster_radius, rng)
		p.amount = 1
		pieces.append(p)
	return pieces


## VIRTUAL — what a chunk at `dist` from centre is made of. Plain rock yields STONE everywhere;
## ore/gem subclasses override to embed minerals in the inner chunks.
func _classify_chunk(_dist: float, _max_dist: float, _rng: RandomNumberGenerator) -> ResourceType.Type:
	return ResourceType.Type.STONE


func _build_prompt() -> String:
	return "[E] Mine Rock (%d left)" % get_remaining_pieces()


# Rocks are tough — they take the most hits. The default combat-destroy (harvest-all) applies; a
# pickaxe [E] is still the precise tool, but a sword/spell can also break them now.
func _combat_base_hp() -> int:
	return 12


func _combat_bar_height() -> float:
	return 1.2
