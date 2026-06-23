## IAGameMode — the virtual base for an Icon Arena game mode (Deathmatch / CTF / Control).
##
## A mode is a thin rules object the IAWorld owns: it is told when the match starts (setup), when a kill
## happens (on_kill), ticked each frame (tick), and asked whether it is over (is_over) and what the
## result was (result). The bootstrap deliberately implements NO win logic — modes count events and
## expose a HUD line, but is_over() returns false so a match never auto-ends. Subclasses override the
## hooks; this base is a no-op default.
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


## True once the mode's win condition is met. The bootstrap always returns false (no auto-end yet).
func is_over() -> bool:
	return false


## True if the human player won (only meaningful once is_over() is true). Bootstrap default: false.
func result() -> bool:
	return false


## Human-readable mode name for the HUD.
func display_name() -> String:
	return "Mode"


## A short HUD status line (score / capture state). Default empty; subclasses override.
func hud_line() -> String:
	return ""
