## BodyRegionMap — the contract for body_v1's per-vertex REGION segmentation that Phase 2's SlotRegistry
## hide masks will consume. Phase 1 only TAGS the regions (the Blender export bakes them); this file decodes
## the tag. NO hiding behavior is implemented yet — that is Phase 2.
##
## How regions are carried in body_v1.glb (see tools/blender/export_body_v1.py):
##   • a "region" vertex COLOR attribute (COLOR_0): R channel = region_index / 255 (G/B unused),
##   • plus "region.<name>" vertex groups in the source .blend (not exported to glTF; for authoring).
## Godot imports the colour attribute as ARRAY_COLOR, so the region of any vertex is decodable at runtime.
##
## The region indices are ADDITIVE-ONLY and map onto the existing BodyRegion bitflag vocabulary (so the
## whole outfit stack speaks one language). A region index is a small int; BodyRegion is a bitmask — keep
## them distinct (index = which region a vertex is; mask = which regions an outfit hides).
class_name BodyRegionMap

## region name (StringName) → stable region INDEX (the value baked into the vertex colour R channel).
## Mirrors REGION_INDEX in tools/blender/export_body_v1.py. Additive-only: never renumber.
const REGION_INDEX: Dictionary = {
	&"head": 0,
	&"torso": 1,
	&"arms": 2,
	&"hands": 3,
	&"legs": 4,
	&"feet": 5,
}

## region INDEX → the matching BodyRegion bit (so a Phase-2 hide mask can test a vertex's region directly).
const INDEX_TO_BODYREGION: Dictionary = {
	0: BodyRegion.HEAD,
	1: BodyRegion.TORSO,
	2: BodyRegion.ARMS,
	3: BodyRegion.HANDS,
	4: BodyRegion.LEGS,
	5: BodyRegion.FEET,
}

## The vertex colour attribute name the export writes the region index into.
const REGION_COLOR_ATTRIBUTE: String = "region"

## Quantisation: the export stores index/255 in the R channel; decode reverses it.
const _COLOR_SCALE: float = 255.0


## Decodes a region index from a baked vertex colour (R channel * 255, rounded). Returns -1 when the colour
## is out of the known range.
static func index_from_color(c: Color) -> int:
	var idx: int = int(round(c.r * _COLOR_SCALE))
	return idx if INDEX_TO_BODYREGION.has(idx) else -1


## The BodyRegion bit for a region index (BodyRegion.NONE when unknown).
static func body_region_for_index(idx: int) -> int:
	return int(INDEX_TO_BODYREGION.get(idx, BodyRegion.NONE))


## True when a mesh appears to carry the region segmentation (an imported ARRAY_COLOR on surface 0). A
## thin probe so Phase 2 can detect a correctly-tagged body_v1 vs an untagged placeholder. Does NOT modify
## anything — region tagging is data-only this phase.
static func has_region_data(mesh: Mesh) -> bool:
	if mesh == null or mesh.get_surface_count() == 0:
		return false
	var arrays: Array = mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_COLOR:
		return false
	var colors: Variant = arrays[Mesh.ARRAY_COLOR]
	return colors is PackedColorArray and not (colors as PackedColorArray).is_empty()
