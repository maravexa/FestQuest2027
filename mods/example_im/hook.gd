# Example mod hook — a no-op IModHook shipped to exercise the hook stage of the mod pipeline.
# A real hook would transform the payload dict for the named hooks it subscribes to; this stub
# subscribes to "card_loaded" and returns the payload unchanged.
extends IModHook


func get_mod_id() -> StringName:
	return &"example_im"


func get_hook_names() -> Array[StringName]:
	return [&"card_loaded"]


func on_hook(_hook_name: StringName, payload: Dictionary) -> Dictionary:
	return payload
