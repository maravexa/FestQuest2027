## HarvestPieceData — one removable chunk of a HarvestableStructure (a single twig, branch,
## trunk segment, rock chunk, …). A structure is just an ordered Array of these. The piece
## owns everything needed to (a) render itself as a shared, cached mesh at a local transform,
## (b) decide which resource and how much it drops, and (c) participate in tree fell/break and
## outer-first ordering logic.
##
## All geometry is selected — never generated per piece — via `kind` + `mesh_index` into
## HarvestMeshLibrary, so a whole map shares a handful of meshes. Pieces are produced
## deterministically from a structure seed, so they are not authored as .tres; this class is
## the in-memory shape the generator fills in.
class_name HarvestPieceData
extends Resource


## Which family of mesh this piece renders as. Drives mesh selection in HarvestMeshLibrary
## and the tree phase machine (branches trimmed before trunk segments).
enum Kind {
	GENERIC,        ## fallback small blob
	TRUNK_SEGMENT,  ## a stacked log segment of a tree trunk
	BRANCH,         ## a tree branch (snaps off on fell, trimmed by hand)
	BLOB,           ## a bush twig blob
	CHUNK,          ## a rock / ore / gem cluster chunk
}

@export_group("Drop")
@export var resource_type: ResourceType.Type = ResourceType.Type.TWIG
@export var amount: int = 1

@export_group("Visual")
@export var kind: Kind = Kind.GENERIC
## Variant selector into HarvestMeshLibrary (e.g. which of the 3 cached rock meshes).
@export var mesh_index: int = 0
## Local transform of the rendered mesh, relative to the structure's Pieces container.
@export var local_position: Vector3 = Vector3.ZERO
@export var local_rotation: Vector3 = Vector3.ZERO  ## euler, radians
@export var local_scale: Vector3 = Vector3.ONE

@export_group("Logic")
## True once removed. Persisted; everything else regenerates from the seed.
@export var harvested: bool = false
## Outward horizontal direction this piece points, used by the tree fall-impact test.
@export var side: Vector3 = Vector3.ZERO
## Harvest priority — the generic loop removes the highest `order` first (outer/top chunks
## before inner/lower ones; branches above logs).
@export var order: int = 0


## The piece's local transform, assembled from its offset/rotation/scale.
func local_transform() -> Transform3D:
	return Transform3D(Basis.from_euler(local_rotation).scaled(local_scale), local_position)
