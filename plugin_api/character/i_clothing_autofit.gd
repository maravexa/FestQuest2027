## IClothingAutofit — the clothing auto-fit CONTRACT (character Phase 2: IMPLEMENTED, but import-time).
##
## The Phase-0 stub imagined a runtime shrink-wrap solver. Phase 2 resolves the morph-vs-modding tension a
## better way: the wrap + bake happens ONCE at IMPORT time (tools/blender/autofit_outfit.py), producing cloth
## blendshapes named to the same MorphRegistry ids as the body. At RUNTIME there is therefore NO wrap to run —
## the garment is just a skinned mesh with morph-id blendshapes, and HumanoidBodyShape drives body + cloth
## from one weight set (see HumanoidOutfit + CharacterAssembler.equip). This is faster, deterministic, and
## works for plain modder meshes.
##
## So this interface is now a thin DESCRIPTOR / validator rather than a runtime solver:
##   • can_fit(item)         — is this garment compatible with the current body standard?
##   • baked_channels(mesh)  — which MorphRegistry channels a cloth mesh actually carries blendshapes for
##                             (the runtime drives exactly these by name-match).
## The heavy lifting lives in the Blender tool (author/import) and HumanoidOutfit (equip). Kept as an
## interface so alternative fitters (e.g. a future runtime cage deform for non-bakeable cloth) can implement
## the same shape without changing callers.
class_name IClothingAutofit
extends RefCounted


## True when `item` can be auto-fit/worn against the build's current body standard. AUTOFIT and SHIPS_MORPHS
## both require the garment to target the current body version (its blendshapes were baked/authored for it).
func can_fit(item: OutfitItem) -> bool:
	return item != null and item.fits_current_body()


## The MorphRegistry channel ids a cloth `mesh` carries blendshapes for (by name-match against the registry).
## This is what the runtime drives in lockstep with the body; a garment missing a channel simply won't
## follow that morph (acceptable — e.g. rigid boots ignore `body.weight`).
static func baked_channels(mesh: Mesh) -> Array[StringName]:
	var out: Array[StringName] = []
	if mesh == null:
		return out
	var names: Dictionary = {}
	for i: int in range(mesh.get_blend_shape_count()):
		names[mesh.get_blend_shape_name(i)] = true
	for id: StringName in MorphRegistry.ids():
		if names.has(MorphRegistry.blend_shape_name(id)):
			out.append(id)
	return out
