## IAModeControl — Control / command-post mode (bootstrap stub: reads command-post markers, no capture).
##
## Stores the command-post marker positions from the map so a HUD line can report them; the actual
## hold / contest / score loop lands after the bootstrap. is_over() returns false.
class_name IAModeControl
extends IAGameMode

var _posts: Array[Vector3] = []


func setup(world_ref, map: IAMapDef) -> void:
	super.setup(world_ref, map)
	_posts = map.command_posts.duplicate() if map != null else []


func display_name() -> String:
	return "Control"


func hud_line() -> String:
	return "Command posts: %d (capture pending)" % _posts.size()
