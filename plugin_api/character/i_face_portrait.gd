## IFacePortrait — PHASE 3 INTERFACE STUB (head/face split + portrait viewport). NOT IMPLEMENTED in Phase 0.
##
## Frozen seam for the portrait renderer. Declared now because the PORTRAIT INVARIANT is frozen in Phase 0:
## CharacterDefinition.portrait_inputs() guarantees a head-and-shoulders portrait is reconstructible from
## `face` (a face.* MorphSet) + `skin` ALONE — no body, no equipment, no skeletal scale. This interface is
## the consumer of that pair. Do NOT add logic here in Phase 0.
##
## The job, when built: render a tightly-framed head using ONLY portrait_inputs() — instantiate a head-only
## (or full body, head-framed) body_v1, apply the face.* morphs + skin, frame a portrait camera in a small
## SubViewport, and return the texture for UI (dialogue, party roster, card frames). The face/body split in
## the data model exists precisely so this never has to assemble the whole character.
##
## TODO(phase3): implement FacePortrait (SubViewport + head-framed camera) consuming
## CharacterDefinition.portrait_inputs(); add a head-only body_v1 variant or a head bone-cull for speed.
class_name IFacePortrait
extends RefCounted


## Render a portrait from a definition's `portrait_inputs()` ({ "face": MorphSet, "skin": Dictionary }).
## STUB: returns null and warns. Implementors override.
func render_portrait(_portrait_inputs: Dictionary, _size: Vector2i = Vector2i(256, 256)) -> Texture2D:
	push_warning("IFacePortrait.render_portrait: Phase-3 stub — portrait viewport is not implemented yet.")
	return null
