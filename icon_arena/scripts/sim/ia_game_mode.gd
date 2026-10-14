## IAGameMode — the virtual base for an Icon Arena game mode (Deathmatch / CTF / Control).
##
## A mode is a thin rules object the IAWorld owns: it is told when the match starts (setup), when a kill
## happens (on_kill), ticked each frame (tick), and asked whether it is over (is_over) and what the
## result was (result). Deathmatch implements bounded terminal scoring; prototype modes retain no-op win hooks.
class_name IAGameMode
extends RefCounted

## The world this mode runs inside (untyped to avoid a cyclic class_name dependency on IAWorld).
var world = null


## Called once when the match begins. `map` is the IAMapDef (so a mode can read command-post / flag
## marker positions). Subclasses override to initialise their counters.
func setup(world_ref, map: IAMapDef) -> void:
	world = world_ref


## Called when a unit kills another. Subclasses tally scores here. Both args are pawns (untyped).
func on_kill(killer, victim) -> void:
	pass


## Per-frame update. Subclasses advance capture timers / respawn logic here.
func tick(delta: float) -> void:
	pass


## True once the mode's win condition is met; unimplemented modes retain the no-op default.
func is_over() -> bool:
	return false


## True if the human player won (only meaningful once is_over() is true). Base default: false.
func result() -> bool:
	return false


## Human-readable mode name for the HUD.
func display_name() -> String:
	return "Mode"


## A short HUD status line (score / capture state). Default empty; subclasses override.
func hud_line() -> String:
	return ""
