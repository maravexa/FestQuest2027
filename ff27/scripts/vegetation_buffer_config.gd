## VegetationBufferConfig — the per-layer cutover flag for the dormant-MultiMesh vegetation path
## (Phase 4d). DEFAULTS EMPTY → every vegetation layer uses the legacy node-spawn path, so the running
## game is byte-identical to today. This is the SINGLE gate every buffer behaviour is conditioned on:
## spawn routing (WorldBuilder._spawn_vegetation), the promotion manager's creation, the throttled player
## hook, and the save-diff. While this dictionary is empty none of them ever run.
##
## Flip a layer to true ONLY in an editor session that can confirm render / cull / save round-trip — see
## the enable checklist in docs/VEGETATION_PHASE4D_NOTES.md (aquatic layer 9 is the intended first flip).
## To flip aquatic first:  const USE_DORMANT_BUFFER := { 9: true }
class_name VegetationBufferConfig
extends RefCounted

## ZoneProfiles.LAYER_* int -> true. EMPTY = all layers legacy (the shipped default). Only layers
## present-and-true route through the dormant buffer; everything else stays on the node path. Written as
## a const so a flip is a one-line edit and the gate is a compile-time constant.
const USE_DORMANT_BUFFER: Dictionary = {}


## True when `layer` should spawn into the dormant MultiMesh buffer instead of the legacy node path.
static func is_layer_buffered(layer: int) -> bool:
	return bool(USE_DORMANT_BUFFER.get(layer, false))


## True when ANY layer is buffered — the gate WorldBuilder uses to decide whether to create the pool /
## promotion manager at all (empty ⇒ never created ⇒ zero overhead, the shipped default).
static func any_buffered() -> bool:
	return not USE_DORMANT_BUFFER.is_empty()
