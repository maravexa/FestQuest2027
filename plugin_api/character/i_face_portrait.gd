## IFacePortrait — the portrait CONTRACT (character Phase 3: IMPLEMENTED by PortraitRenderer).
##
## Cashes in the PORTRAIT INVARIANT frozen in Phase 0: a head-and-shoulders portrait is reconstructible from
## `face` (a face.* MorphSet) + `skin` ALONE — no body, no equipment, no skeletal scale
## (CharacterDefinition.portrait_inputs()). This interface is the consumer of that pair.
##
## The concrete implementor is PortraitRenderer (a Node owning a SubViewport): it builds a face_v1 head in a
## fixed neutral pose in its own World3D, applies the face morphs + skin, frames a portrait camera, and
## returns a ViewportTexture for the card / inventory / dialogue UI — unaffected by overworld animation
## because it renders a separate, static instance. PortraitRenderer can't `extend` this RefCounted interface
## (it must extend Node to host the viewport), so it matches the API by convention; this file documents the
## contract and gives a default no-op for any non-viewport implementor.
class_name IFacePortrait
extends RefCounted


## Render a portrait from a definition's `portrait_inputs()` ({ "face": MorphSet, "skin": Dictionary }).
## Default: returns null. PortraitRenderer.render_portrait() is the real implementation.
func render_portrait(_portrait_inputs: Dictionary, _size: Vector2i = Vector2i(256, 256)) -> Texture2D:
	push_warning("IFacePortrait.render_portrait: use PortraitRenderer (a Node) for the real portrait.")
	return null
