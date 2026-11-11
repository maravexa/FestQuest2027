extends "res://mods/iconic_elements/scripts/sandbox_controller.gd"
## Sealed S25 never enters the Original numeric/sandbox editing path.
func handles_ctrl_click()->bool:return false
func toggle_sandbox_mode()->void:
 view._notice("S25 uses sealed rules. Inspect cards in its library; live rule editing is unavailable.","warning")
