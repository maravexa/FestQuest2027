## ITattooPainter — PHASE 4 INTERFACE STUB (tattoo painting + bake). NOT IMPLEMENTED in Phase 0.
##
## Frozen seam for the tattoo system's runtime side. Declared now because the CANONICAL FORM is frozen in
## Phase 0: a tattoo is a TattooDesign STROKE LIST in UV space (resolution-independent, portable), authored
## against the body_v1 paint-grade UV (see CharacterStandard.BODY_V1_UV_ASSUMPTION). BAKING that stroke list
## down to a texture overlaid on the skin is the Phase-4 job. Do NOT add logic here in Phase 0.
##
## Two responsibilities, when built:
##   • paint — interactive authoring: append strokes to a TattooDesign as the player draws on the model's
##     UV (raycast hit → UV → stroke). Pure data, so it stays undoable and portable.
##   • bake  — resolve the ordered stroke list into a skin-overlay texture on the body_v1 UV, then composite
##     it onto the skin material. Bake is deferred (a stroke list re-bakes at any resolution); the canonical
##     design never stores pixels.
##
## TODO(phase4): implement TattooPainter (UV raycast authoring) + TattooBaker (stroke-list → SubViewport/
## ImageTexture bake onto the paint-grade UV). Gate both on TattooDesign.fits_current_body().
class_name ITattooPainter
extends RefCounted


## Bake `design`'s strokes into a skin-overlay texture at `resolution`. STUB: returns null and warns.
func bake(_design: TattooDesign, _resolution: Vector2i = Vector2i(2048, 2048)) -> Texture2D:
	push_warning("ITattooPainter.bake: Phase-4 stub — tattoo baking is not implemented yet.")
	return null


## Begin an interactive paint session on `model_root`, appending strokes to `design`. STUB: no-op.
func begin_paint(_design: TattooDesign, _model_root: Node3D) -> void:
	push_warning("ITattooPainter.begin_paint: Phase-4 stub — tattoo painting is not implemented yet.")
