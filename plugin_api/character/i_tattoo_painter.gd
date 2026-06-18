## ITattooPainter — the tattoo CONTRACT (character Phase 4: IMPLEMENTED). The canonical form is the
## TattooDesign STROKE LIST in UV space (resolution-independent, portable, authored against the body_v1
## paint-grade UV); the baked texture is always derived, never the source of truth.
##
## Two responsibilities, both now real:
##   • paint — TattooPainter (a Node): raycast camera → skin mesh, resolve the UV at the nearest hit
##     (occlusion handled), and append a brush stroke to a TattooDesign. Supports symmetry + undo. Painted in
##     the neutral pose so the rest-mesh UVs match the screen; the UV strokes then ride every morph/pose.
##   • bake  — TattooBaker: render the ordered stroke list → an RGBA texture (CPU stamp + blend modes + seam
##     dilation), cached by (design, resolution) and re-baked per RenderProfile (high native / low retro).
##     HumanoidSkin composites it via skin_tattoo.gdshader, so the tattoo lives in UV space on the skin and
##     follows morphs + animation for free (the reason texture-space beats Decal nodes here).
##
## TattooPainter extends Node (to host the paint session) so it can't `extend` this RefCounted interface; it
## matches the API by convention. This file documents the contract + a default no-op for any non-Node baker.
class_name ITattooPainter
extends RefCounted


## Bake `design`'s strokes into a skin-overlay texture at `resolution`. Default delegates to TattooBaker.
func bake(design: TattooDesign, resolution: int = TattooBaker.NATIVE_RESOLUTION) -> Texture2D:
	return TattooBaker.bake(design, resolution)


## Begin an interactive paint session on `model_root`, appending strokes to `design`. Default: no-op (use
## TattooPainter, a Node, for the real session).
func begin_paint(_design: TattooDesign, _model_root: Node3D) -> void:
	push_warning("ITattooPainter.begin_paint: use TattooPainter (a Node) for the real paint session.")
