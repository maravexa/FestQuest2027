## IAModeCTF — Capture the Flag mode (bootstrap stub: reads the map's flag markers, no capture logic).
##
## Stores the flag marker positions from the map so a HUD line can report them; the actual carry /
## capture / score loop lands after the bootstrap. is_over() returns false.
class_name IAModeCTF
extends IAGameMode

var _flags: Array[Vector3] = []


func setup(world_ref, map: IAMapDef) -> void:
	super.setup(world_ref, map)
	_flags = map.flags.duplicate() if map != null else []


func display_name() -> String:
	return "Capture the Flag"


func hud_line() -> String:
	return "Flags: %d (capture pending)" % _flags.size()
