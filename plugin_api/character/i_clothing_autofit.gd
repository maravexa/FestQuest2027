## IClothingAutofit — PHASE 2 INTERFACE STUB (clothing auto-fit). NOT IMPLEMENTED in Phase 0.
##
## This is the frozen seam the clothing auto-fit solver will implement. It is declared now so OutfitItem's
## `fit_mode = AUTOFIT` path and CharacterAssembler have a stable type to bind to, and so the contract
## (inputs/outputs) is fixed before any implementation exists. Do NOT add logic here in Phase 0.
##
## The job, when built: given an OutfitItem authored against the body_v1 NEUTRAL shape and a target body
## whose body.* morphs are resolved, deform the garment so it conforms to the morphed body (shrink-wrap /
## radial-basis / cage deform), then hide the base-body regions per OutfitItem.hide_mask. SHIPS_MORPHS
## garments skip this entirely (they carry their own blendshapes); AUTOFIT garments require it.
##
## TODO(phase2): implement a concrete ClothingAutofit (e.g. nearest-surface projection onto the morphed
## body) and register it with CharacterAssembler's equip path. Until then, AUTOFIT garments fall back to
## their neutral mesh (visibly loose on a heavily-morphed body) — acceptable, since no AUTOFIT content
## ships in Phase 0.
class_name IClothingAutofit
extends RefCounted


## Fit `item`'s meshes to `target_body` (whose morphs are already applied), returning the fitted mesh
## instances parented under the body's skeleton. STUB: returns [] and warns. Implementors override.
func fit(_item: OutfitItem, _target_body: Node3D) -> Array:
	push_warning("IClothingAutofit.fit: Phase-2 stub — clothing auto-fit is not implemented yet.")
	return []


## True when this solver can fit `item` (e.g. its target_body_version matches). STUB: false.
func can_fit(_item: OutfitItem) -> bool:
	return false
